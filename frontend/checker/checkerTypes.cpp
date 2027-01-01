/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "checker/checker.h"
#include "checker/controlFlow.h"
#include "checker/diagnosticChecks.h"
#include "checker/ets/definiteAssignment.h"
#include "checker/ets/reachability.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/unionDispatch.h"
#include "es2panda.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expression.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typed.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "util/importPathManager.h"
#include "util/options.h"
#include "varbinder/binder.h"

#include <unordered_set>

namespace ark::es2panda::checker {

void Checker::InitializeBuiltins(varbinder::Binder *binder)
{
    if (BuiltinsInitialized() || binder->TopScope()->Prelude() == nullptr) {
        return;
    }
    // A built-in is identified by its defining module, even when a local
    // declaration shadows its name or the source uses a qualified reference.
    auto const &prelude = binder->GetContext()->parser->GetImportPathManager()->Prelude();
    for (auto const &[qualified, id] : GetGlobalTypesHolder()->BuiltinNames()) {
        auto const full = qualified.Utf8();
        auto const dot = full.rfind('.');
        for (auto *program : prelude) {
            if (program->ModuleName() == full.substr(0, dot)) {
                builtins_.sources[static_cast<size_t>(id)] = {program, util::StringView(full.substr(dot + 1U))};
                break;
            }
        }
    }
    // Every nominal header needs Object. Other headers can request each
    // other, including tuple wrappers used in generic supertypes.
    Builtin(GlobalTypeId::OBJECT_BUILTIN);
    root_.builtinsInitialized_ = true;
}

std::optional<GlobalTypeId> Checker::BuiltinId(ir::AstNode const *declaration, util::StringView qualifiedName) const
{
    auto id = GetGlobalTypesHolder()->NameToId(qualifiedName);
    if (!id || declaration->Scope() == nullptr ||
        builtins_.sources[static_cast<size_t>(*id)].program != declaration->Scope()->DeclaringProgram()) {
        return std::nullopt;
    }
    return id;
}

ObjectType *Checker::Builtin(GlobalTypeId id) const
{
    auto *type = GetGlobalTypesHolder()->Get(id);
    return type != nullptr ? type->AsObjectType() : builtins_.Resolve(id);
}

ObjectType *Checker::BuiltinResolver::Resolve(GlobalTypeId id) const
{
    ES2PANDA_ASSERT_POS(!EHeap::IsReadOnly(), checker->GetPositionForDiagnostic());
    auto const &[program, name] = sources.at(static_cast<size_t>(id));
    if (program == nullptr) {
        return nullptr;
    }
    auto *variable = program->GlobalScope()->FindExplicit(name, varbinder::ResolveBindingOptions::ALL);
    if (variable == nullptr) {
        checker->LogError(diagnostic::IMPORTED_NAME_NOT_FOUND, {name}, program->Ast()->Start());
        return nullptr;
    }
    auto *decl = variable->Declaration()->Node();
    auto *type = decl->IsClassDefinition() ? checker->BuildBasicClassProperties(decl->AsClassDefinition())
                                           : checker->BuildBasicInterfaceProperties(decl->AsTSInterfaceDeclaration());
    ES2PANDA_ASSERT_POS(type->IsTypeError() || checker->GetGlobalTypesHolder()->Get(id) == type,
                       checker->GetPositionForDiagnostic());
    return type->IsObjectType() ? type->AsObjectType() : nullptr;
}

Type *Checker::ExpectedType(const ir::AstNode *node) const
{
    auto found = expectedTypes_.find(node);
    return found == expectedTypes_.end() ? nullptr : found->second;
}

void Checker::Expect(const ir::AstNode *node, Type *type)
{
    if (type == nullptr) {
        expectedTypes_.erase(node);
    } else {
        expectedTypes_.insert_or_assign(node, type);
    }
}

bool Checker::StartChecker(varbinder::Binder *varbinder, const util::Options &options)
{
    if (options.IsParseOnly()) {
        return false;
    }

    struct SourceCheckScope {
        Checker &checker;
        ~SourceCheckScope()
        {
            checker.root_.checkingSource_ = false;
            decltype(expectedTypes_) {}.swap(checker.expectedTypes_);
        }
    } scope {*this};
    ES2PANDA_ASSERT(!root_.checkingSource_);
    root_.checkingSource_ = true;

    InitializeBuiltins(varbinder);

    CheckProgram(Program(), true);
    implementations_.FinishSourceChecks();

#ifndef NDEBUG
    for (auto *func : varbinder->FunctionScopes()) {
        ES2PANDA_ASSERT(!func->Node()->AsScriptFunction()->Scope()->Name().Empty());
    }
#endif

    return !IsAnyError();
}

namespace {

// An exported alias gives its own declaration a public name. It does not
// export the declarations mentioned on the right hand side.
class ExportCheck final {
public:
    ExportCheck(Checker *checker, parser::Program *program) : checker_(checker), program_(program) {}

    void Run()
    {
        for (auto [name, variable] : checker_->Binder()->GetNamedExports(program_)) {
            AddExport(variable);
        }
        auto *defaultExport = varbinder::Binder::FindDefaultExport(program_);
        AddExport(defaultExport);
        for (auto *declaration : exported_) {
            CheckDeclaration(declaration);
        }
        if (defaultExport != nullptr && defaultExport->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY &&
            defaultExport->Declaration()->Node()->IsClassProperty()) {
            CheckDefaultExpression(defaultExport);
        }
    }

private:
    static const ir::AstNode *Declaration(const ir::AstNode *node)
    {
        if (node->IsStructDeclaration()) {
            return node->AsStructDeclaration()->Definition();
        }
        return node->IsClassDeclaration() ? node->AsClassDeclaration()->Definition() : node;
    }

    void AddExport(const varbinder::Variable *variable)
    {
        if (variable == nullptr) {
            return;
        }
        auto *node = Declaration(variable->Declaration()->Node());
        // A re-export is checked in its defining module.
        if (ir::IsInSubtree(node, program_->Ast())) {
            exported_.insert(node);
        }
    }

    bool IsPublic(const ir::AstNode *node) const
    {
        while (exported_.count(node) == 0) {
            auto *owner = ir::ExportOwner(node)->Parent();
            if (owner == nullptr || !owner->IsClassDefinition() || !owner->AsClassDefinition()->IsNamespaceTransformed() ||
                !ir::IsExported(node)) {
                return false;
            }
            node = owner;
        }
        return true;
    }

    template <class DeclarationNode>
    void CheckAnnotations(const DeclarationNode *node)
    {
        for (auto *annotation : node->Annotations()) {
            CheckType(annotation);
        }
    }

    void CheckVisibility(const ir::AstNode *decl, const lexer::SourcePosition &use)
    {
        if (!ir::IsInSubtree(decl, program_->Ast())) {
            return;
        }
        decl = Declaration(decl);
        const ir::Identifier *name = nullptr;
        if (decl->IsClassDefinition()) {
            name = decl->AsClassDefinition()->Ident();
        } else if (decl->IsTSInterfaceDeclaration()) {
            name = decl->AsTSInterfaceDeclaration()->Id();
        } else if (decl->IsTSTypeAliasDeclaration()) {
            name = decl->AsTSTypeAliasDeclaration()->Id();
        } else if (decl->IsAnnotationDeclaration()) {
            name = decl->AsAnnotationDeclaration()->GetBaseName();
        }
        if (name == nullptr || IsPublic(decl)) {
            return;
        }
        auto pos = ir::DiagnosticPosition(name);
        auto location = pos.ToLocation();
        auto file = util::BaseName(pos.Program()->SourceFilePath().Utf8());
        checker_->LogError(diagnostic::UNEXPORTED_TYPE_IN_PUBLIC_API, {name->Name(), file, location.line, location.col},
                           use);
    }

    void CheckReference(const ir::Identifier *id)
    {
        if (id->Variable() != nullptr) {
            CheckVisibility(id->Variable()->Declaration()->Node(), id->Start());
        }
    }

    // Only an anonymous default expression has no slot for a written annotation.
    void CheckDefaultExpression(varbinder::Variable *variable)
    {
        auto *type = checker_->GetTypeOfVariable(variable);
        if (type == nullptr || type->IsTypeError()) {
            return;
        }
        auto pos = variable->Declaration()->Node()->AsClassProperty()->Id()->Start();
        type->IterateRecursively([this, &pos](const Type *part) {
            if (part->IsObjectType()) {
                CheckVisibility(part->AsObjectType()->GetDeclNode(), pos);
            } else if (part->IsTypeAliasType()) {
                CheckVisibility(part->AsTypeAliasType()->GetDeclNode(), pos);
            }
        });
    }

    void CheckType(const ir::AstNode *node)
    {
        if (node == nullptr) {
            return;
        }
        if (node->IsAnnotationUsage()) {
            auto *name = node->AsAnnotationUsage()->GetBaseName();
            if (name->Variable() != nullptr) {
                CheckReference(name);
                return;
            }
            // In an imported signature only the namespace may be bound.
        }
        if (node->IsTypeReference()) {
            CheckReference(node->AsTypeReference()->BaseName());
        }
        node->Iterate([this](auto *child) { CheckType(child); });
    }

    void CheckMethod(const ir::MethodDefinition *method)
    {
        if (method->HasAnyModifier(ir::ModifierFlags::PRIVATE) || method->Function()->IsStaticBlock()) {
            return;
        }
        auto *function = method->Function();
        if (function->ReturnTypeAnnotation() == nullptr && !method->IsConstructor() && !function->IsSetter()) {
            checker_->LogError(diagnostic::EXPORTED_TYPE_ANNOTATION_REQUIRED, {"function", method->Id()->Name()},
                               method->Start());
        }
        CheckAnnotations(function);
        CheckType(function->TypeParams());
        for (auto *parameter : function->Params()) {
            if (parameter->IsParameterExpression()) {
                CheckAnnotations(parameter->AsParameterExpression());
                CheckType(parameter->AsParameterExpression()->TypeAnnotation());
            }
        }
        CheckType(function->ReturnTypeAnnotation());
    }

    void CheckClass(const ir::ClassDefinition *definition)
    {
        CheckAnnotations(definition);
        if (definition->IsEnumTransformed()) {
            return;
        }
        CheckType(definition->TypeParams());
        CheckType(definition->Super());
        CheckType(definition->SuperTypeParams());
        for (auto *base : definition->Implements()) {
            CheckType(base);
        }
        for (auto *member : definition->Body()) {
            if (!definition->IsNamespaceTransformed() || ir::IsExported(member)) {
                CheckDeclaration(Declaration(member));
            }
        }
    }

    void CheckField(const ir::ClassProperty *field)
    {
        if (field->HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
            return;
        }
        if (field->TypeAnnotation() == nullptr &&
            field->Id()->Name() != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
            auto *kind = field->Parent()->IsClassDefinition() && field->Parent()->AsClassDefinition()->IsGlobal()
                             ? "variable"
                             : "class property";
            checker_->LogError(diagnostic::EXPORTED_TYPE_ANNOTATION_REQUIRED, {kind, field->Id()->Name()},
                               field->Start());
        }
        CheckAnnotations(field);
        CheckType(field->TypeAnnotation());
    }

    void CheckDeclaration(const ir::AstNode *node)
    {
        if (node->IsMethodDefinition()) {
            auto *method = node->AsMethodDefinition();
            CheckMethod(method);
            for (auto *overload : method->Overloads()) {
                CheckMethod(overload);
            }
        } else if (node->IsClassProperty()) {
            CheckField(node->AsClassProperty());
        } else if (node->IsClassDefinition()) {
            CheckClass(node->AsClassDefinition());
        } else if (node->IsTSInterfaceDeclaration()) {
            auto *iface = node->AsTSInterfaceDeclaration();
            CheckAnnotations(iface);
            CheckType(iface->TypeParams());
            for (auto *base : iface->Extends()) {
                CheckType(base);
            }
            for (auto *member : iface->Body()->Body()) {
                CheckDeclaration(member);
            }
        } else if (node->IsTSTypeAliasDeclaration()) {
            auto *alias = node->AsTSTypeAliasDeclaration();
            CheckAnnotations(alias);
            CheckType(alias->TypeParams());
            CheckType(alias->TypeAnnotation());
        } else if (node->IsAnnotationDeclaration()) {
            for (auto *field : node->AsAnnotationDeclaration()->Properties()) {
                CheckType(field->AsClassProperty()->TypeAnnotation());
            }
        }
    }

    Checker *checker_;
    parser::Program *program_;
    std::unordered_set<const ir::AstNode *> exported_;
};

}  // namespace

void Checker::CheckProgram(parser::Program *program, bool runAnalysis)
{
    auto *savedProgram = Program();
    SetProgram(program);

    program->GetExternalDecls()->Visit([this](auto *extProg) {
        if (extProg->IsASTLowered()) {
            return;
        }
        varbinder::GlobalScopeContext global(Binder(), extProg);
        FlowScope flow(Analyzer());

        CheckProgram(extProg, Binder()->GetContext()->IsCompilationInput(extProg));
    });

    ES2PANDA_ASSERT(Program()->Ast()->IsProgram());

    DiagnosticChecks diagnostics(this);
    if (runAnalysis) {
        ControlFlowGraphs graphs(this);
        Analyzer().CheckNode(Program()->Ast());
        ES2PANDA_ASSERT(root_.bodyCheck_ == nullptr);
        diagnostics.Drain();
        if (!IsAnyError()) {
            CheckAccessRestrictions(program);
            program->Ast()->IterateRecursively([this](ir::AstNode *node) {
                if ((node->IsClassDefinition() || node->IsTSInterfaceDeclaration()) &&
                    !node->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
                    implementations_.Check(node->AsTyped()->TsType()->AsObjectType());
                } else if (node->IsMemberExpression()) {
                    CheckUnionDispatch(this, node->AsMemberExpression());
                }
            });
            CheckReachability(this, &graphs, Program()->Ast());
            CheckDefiniteAssignment(this, &graphs, Program()->Ast());
        }
    } else {
        ValidateDependencyConstants(program);
    }

    // Source imports still need signature checks when their bodies are skipped.
    // Compiled interfaces were checked by their producers.
    if (!Binder()->CanDeferMembers(program->GlobalScope())) {
        ExportCheck(this, program).Run();
    }
    ES2PANDA_ASSERT(Program() == program);

    SetProgram(savedProgram);
}

bool Checker::IsClassStaticMethod(checker::ObjectType *objType, checker::Signature const *signature)
{
    return objType->HasObjectFlag(checker::ObjectFlags::CLASS) &&
           signature->HasSignatureFlag(checker::SignatureFlags::STATIC);
}

[[nodiscard]] TypeFlag Checker::TypeKind(const Type *const type) noexcept
{
    // These types were not present in the _TYPE list. Some of them are omitted intentionally, other are just bugs
    static constexpr auto TO_CLEAR = TypeFlag::NUMERIC_ENUM | TypeFlag::STRING_ENUM |
                                     TypeFlag::READONLY | TypeFlag::TYPE_ALIAS | TypeFlag::TYPE_ERROR;

    CHECK_NOT_NULL(type);
    auto res = static_cast<checker::TypeFlag>(type->TypeFlags() & ~(TO_CLEAR));
    ES2PANDA_ASSERT_POS(res == TypeFlag::NONE || helpers::math::IsPowerOfTwo(res & ~(TypeFlag::NONE)),
                        ark::es2panda::GetPositionForDiagnostic());
    return res;
}

Type *Checker::GlobalByteType() const
{
    return GetGlobalTypesHolder()->GlobalByteType();
}

Type *Checker::GlobalByteBuiltinType() const
{
    return Builtin(GlobalTypeId::BYTE_BUILTIN);
}

Type *Checker::GlobalShortType() const
{
    return GetGlobalTypesHolder()->GlobalShortType();
}

Type *Checker::GlobalShortBuiltinType() const
{
    return Builtin(GlobalTypeId::SHORT_BUILTIN);
}

Type *Checker::GlobalIntType() const
{
    return GetGlobalTypesHolder()->GlobalIntType();
}

Type *Checker::GlobalIntBuiltinType() const
{
    return Builtin(GlobalTypeId::INT_BUILTIN);
}

Type *Checker::GlobalLongType() const
{
    return GetGlobalTypesHolder()->GlobalLongType();
}

Type *Checker::GlobalLongBuiltinType() const
{
    return Builtin(GlobalTypeId::LONG_BUILTIN);
}

Type *Checker::GlobalFloatType() const
{
    return GetGlobalTypesHolder()->GlobalFloatType();
}

Type *Checker::GlobalFloatBuiltinType() const
{
    return Builtin(GlobalTypeId::FLOAT_BUILTIN);
}

Type *Checker::GlobalDoubleType() const
{
    return GetGlobalTypesHolder()->GlobalDoubleType();
}

Type *Checker::GlobalDoubleBuiltinType() const
{
    return Builtin(GlobalTypeId::DOUBLE_BUILTIN);
}

Type *Checker::GlobalCharType() const
{
    return GetGlobalTypesHolder()->GlobalCharType();
}
Type *Checker::GlobalCharBuiltinType() const
{
    return Builtin(GlobalTypeId::CHAR_BUILTIN);
}

Type *Checker::GlobalBooleanType() const
{
    return GetGlobalTypesHolder()->GlobalBooleanType();
}

Type *Checker::GlobalBooleanBuiltinType() const
{
    return Builtin(GlobalTypeId::BOOLEAN_BUILTIN);
}

Type *Checker::GlobalVoidType() const
{
    return GetGlobalTypesHolder()->GlobalVoidType();
}

Type *Checker::GlobalNullType() const
{
    return GetGlobalTypesHolder()->GlobalNullType();
}

Type *Checker::GlobalUndefinedType() const
{
    return GetGlobalTypesHolder()->GlobalUndefinedType();
}

Type *Checker::GlobalAnyType() const
{
    return GetGlobalTypesHolder()->GlobalAnyType();
}

Type *Checker::GlobalNeverType() const
{
    return GetGlobalTypesHolder()->GlobalNeverType();
}

Type *Checker::GlobalBigIntType() const
{
    return GlobalBuiltinBigIntType();
}

ObjectType *Checker::GlobalObjectType() const
{
    auto *type = GetGlobalTypesHolder()->GlobalObjectType();
    return type == nullptr ? nullptr : type->AsObjectType();
}

UnionType *Checker::GlobalUnionUndefinedNull() const
{
    auto *ret = GetGlobalTypesHolder()->GlobalUnionUndefinedNull();
    return ret != nullptr ? ret->AsUnionType() : nullptr;
}

ObjectType *Checker::GlobalBuiltinClassType() const
{
    return Builtin(GlobalTypeId::CLASS_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinResizableArrayType() const
{
    return Builtin(GlobalTypeId::ARRAY_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinStringType() const
{
    return Builtin(GlobalTypeId::STRING_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinBigIntType() const
{
    return Builtin(GlobalTypeId::BIG_INT_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinThrowableType() const
{
    return Builtin(GlobalTypeId::THROWABLE_BUILTIN);
}

ObjectType *Checker::GlobalStringBuilderBuiltinType() const
{
    return Builtin(GlobalTypeId::STRING_BUILDER_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinPromiseType() const
{
    return Builtin(GlobalTypeId::PROMISE_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinFunctionType() const
{
    return Builtin(GlobalTypeId::FUNCTION_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinIterableType() const
{
    return Builtin(GlobalTypeId::ITERABLE_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinIteratorType() const
{
    return Builtin(GlobalTypeId::ITERATOR_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinIteratorResultType() const
{
    return Builtin(GlobalTypeId::ITERATOR_RESULT_BUILTIN);
}

ObjectType *Checker::GlobalBuiltinBoxType(Type *contents)
{
    ES2PANDA_ASSERT(contents->IsReferenceType());
    if (!contents->IsObjectType() || !contents->IsUnboxableObject()) {
        auto *base = Builtin(GlobalTypeId::BOX_BUILTIN);
        auto substitution = Substitution {};
        ES2PANDA_ASSERT(base != nullptr);
        substitution.emplace(base->TypeArguments()[0]->AsTypeParameter(), contents);
        return base->Substitute(Relation(), &substitution);
    }

    switch (contents->AsObjectType()->UnboxableKind()) {
        case ObjectFlags::BUILTIN_BOOLEAN:
            return Builtin(GlobalTypeId::BOOLEAN_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_BYTE:
            return Builtin(GlobalTypeId::BYTE_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_SHORT:
            return Builtin(GlobalTypeId::SHORT_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_CHAR:
            return Builtin(GlobalTypeId::CHAR_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_INT:
            return Builtin(GlobalTypeId::INT_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_LONG:
            return Builtin(GlobalTypeId::LONG_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_FLOAT:
            return Builtin(GlobalTypeId::FLOAT_BOX_BUILTIN);
        case ObjectFlags::BUILTIN_DOUBLE:
            return Builtin(GlobalTypeId::DOUBLE_BOX_BUILTIN);
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

Type *Checker::GlobalTypeError() const
{
    return GetGlobalTypesHolder()->GlobalTypeError();
}

Type *Checker::InvalidateType(ir::Typed<ir::AstNode> *node)
{
    return node->SetTsType(GlobalTypeError());
}

Type *Checker::TypeError(ir::Typed<ir::AstNode> *node, const diagnostic::DiagnosticKind &diagKind,
                         const lexer::SourcePosition &at)
{
    return TypeError(node, diagKind, util::DiagnosticMessageParams {}, at);
}

Type *Checker::TypeError(ir::Typed<ir::AstNode> *node, const diagnostic::DiagnosticKind &diagKind,
                         const util::DiagnosticMessageParams &list, const lexer::SourcePosition &at)
{
    LogError(diagKind, list, at);
    return InvalidateType(node);
}

Type *Checker::GetBitwiseOperandType(Type *type) const
{
    // Floating-point bitwise operands retain their legacy conversion width.
    const auto *unboxed = MaybeUnboxType(type);
    if (unboxed->IsFloatType()) {
        return type->IsPrimitiveType() ? GlobalIntType() : GlobalIntBuiltinType();
    }
    if (unboxed->IsDoubleType()) {
        return type->IsPrimitiveType() ? GlobalLongType() : GlobalLongBuiltinType();
    }
    return type;
}

}  // namespace ark::es2panda::checker
