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
#include "checker/ets/warningAnalyzer.h"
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
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "util/options.h"
#include "varbinder/binder.h"

#include <array>
#include <unordered_set>
#include <utility>

namespace ark::es2panda::checker {

static void CheckWarnings(Checker *checker, parser::Program *program, const util::Options &options);

void Checker::InitializeBuiltins(varbinder::Binder *varbinder)
{
    if (BuiltinsInitialized()) {
        return;
    }

    // Imported names are local aliases. Collect the declarations by their
    // qualified identities before resolving any supertypes.
    auto *globals = GetGlobalTypesHolder();
    std::array<ir::AstNode *, static_cast<size_t>(GlobalTypeId::COUNT)> declarations {};
    auto *prelude = varbinder->TopScope()->Prelude();
    if (prelude == nullptr) {
        return;
    }
    for (const auto &[name, var] : prelude->Bindings()) {
        auto *decl = var->Declaration()->Node();
        if (!(decl->IsClassDefinition() && decl->AsClassDefinition()->IsFromExternal()) &&
            !(decl->IsTSInterfaceDeclaration() && decl->AsTSInterfaceDeclaration()->IsFromExternal())) {
            continue;
        }
        auto internalName = decl->IsClassDefinition() ? decl->AsClassDefinition()->InternalName()
                                                      : decl->AsTSInterfaceDeclaration()->InternalName();
        if (auto id = globals->NameToId(internalName)) {
            var->AddFlag(varbinder::VariableFlags::BUILTIN_TYPE);
            declarations[static_cast<size_t>(*id)] = decl;
        }
    }
    if (declarations[static_cast<size_t>(GlobalTypeId::OBJECT_BUILTIN)] == nullptr) {
        return;
    }

    auto initialize = [&](GlobalTypeId id) {
        auto *decl = std::exchange(declarations[static_cast<size_t>(id)], nullptr);
        if (decl == nullptr) {
            return;
        }
        auto *type = decl->IsClassDefinition() ? BuildBasicClassProperties(decl->AsClassDefinition())
                                               : BuildBasicInterfaceProperties(decl->AsTSInterfaceDeclaration());
        globals->SetIfAbsent(id, type);
    };
    // Generic constraints can reference any boxed primitive.
    for (auto id : {GlobalTypeId::OBJECT_BUILTIN, GlobalTypeId::STRING_BUILTIN, GlobalTypeId::BIG_INT_BUILTIN,
                    GlobalTypeId::BOOLEAN_BUILTIN, GlobalTypeId::BYTE_BUILTIN, GlobalTypeId::CHAR_BUILTIN,
                    GlobalTypeId::SHORT_BUILTIN, GlobalTypeId::INT_BUILTIN, GlobalTypeId::LONG_BUILTIN,
                    GlobalTypeId::FLOAT_BUILTIN, GlobalTypeId::DOUBLE_BUILTIN}) {
        initialize(id);
    }
    // Resolving ReadonlyMap<K, V> already constructs [K, V] for its Iterable
    // supertype. Tuple parameters must be bound before collection headers.
    for (size_t i = 0; i <= GlobalTypesHolder::MAX_TUPLE_SIZE; ++i) {
        initialize(static_cast<GlobalTypeId>(static_cast<size_t>(GlobalTypeId::TUPLE0_CLASS) + i));
    }
    for (size_t i = 0; i < declarations.size(); ++i) {
        initialize(static_cast<GlobalTypeId>(i));
    }
    root_.builtinsInitialized_ = true;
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

    auto *binder = varbinder;
    InitializeBuiltins(binder);

    CheckProgram(Program(), true);
    implementations_.FinishSourceChecks();

#ifndef NDEBUG
    for (auto *func : varbinder->FunctionScopes()) {
        ES2PANDA_ASSERT(!func->Node()->AsScriptFunction()->Scope()->Name().Empty());
    }
#endif

    CheckWarnings(this, Program(), options);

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
        if (decl == nullptr || decl->Program() == nullptr || !ir::IsInSubtree(decl, program_->Ast())) {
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
        auto location = name->Start().ToLocation();
        auto file = util::BaseName(name->Program()->SourceFilePath().Utf8());
        checker_->LogError(diagnostic::USED_TYPE_IS_NOT_EXPORTED, {name->Name(), file, location.line, location.col}, use);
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

        CheckProgram(extProg, Binder()->GetContext()->IsCompilationInput(extProg) ||
                                  extProg->template Is<util::ModuleKind::METADATA_DECL>());
    });

    ES2PANDA_ASSERT(Program()->Ast()->IsProgram());

    DiagnosticChecks diagnostics(this);
    if (runAnalysis) {
        ControlFlowGraphs graphs(this);
        Analyzer().CheckNode(Program()->Ast());
        ES2PANDA_ASSERT(root_.bodyCheck_ == nullptr);
        diagnostics.Drain();
        ValidateConstants(program, true);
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
        ValidateConstants(program, false);
    }

    // Source imports still need signature checks when their bodies are skipped.
    // The selected ABC already contains producer-checked declarations.
    if (!Binder()->CanDeferMembers(program->GlobalScope())) {
        ExportCheck(this, program).Run();
    }
    ES2PANDA_ASSERT(Program() == program);

    SetProgram(savedProgram);
}

static void CheckWarnings(Checker *checker, parser::Program *program, const util::Options &options)
{
    const auto &etsWarningCollection = options.GetEtsWarningCollection();
    for (const auto warning : etsWarningCollection) {
        WarningAnalyzer(program->Ast(), program, warning, checker->DiagnosticEngine());
    }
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

template <typename... Args>
static ObjectType *GetGlobalObjectType(GlobalTypesHolder *globals, Type *(GlobalTypesHolder::*typeFunctor)(Args...),
                                       Args... args)
{
    auto *ret = (globals->*typeFunctor)(args...);
    return ret != nullptr ? ret->AsObjectType() : nullptr;
}

template <typename... Args>
static ObjectType *GetGlobalObjectType(GlobalTypesHolder *globals,
                                       Type *(GlobalTypesHolder::*typeFunctor)(Args...) const, Args... args)
{
    auto *ret = (globals->*typeFunctor)(args...);
    return ret != nullptr ? ret->AsObjectType() : nullptr;
}

Type *Checker::GlobalByteType() const
{
    return GetGlobalTypesHolder()->GlobalByteType();
}

Type *Checker::GlobalByteBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalByteBuiltinType();
}

Type *Checker::GlobalShortType() const
{
    return GetGlobalTypesHolder()->GlobalShortType();
}

Type *Checker::GlobalShortBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalShortBuiltinType();
}

Type *Checker::GlobalIntType() const
{
    return GetGlobalTypesHolder()->GlobalIntType();
}

Type *Checker::GlobalIntBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalIntegerBuiltinType();
}

Type *Checker::GlobalLongType() const
{
    return GetGlobalTypesHolder()->GlobalLongType();
}

Type *Checker::GlobalLongBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalLongBuiltinType();
}

Type *Checker::GlobalFloatType() const
{
    return GetGlobalTypesHolder()->GlobalFloatType();
}

Type *Checker::GlobalFloatBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalFloatBuiltinType();
}

Type *Checker::GlobalDoubleType() const
{
    return GetGlobalTypesHolder()->GlobalDoubleType();
}

Type *Checker::GlobalDoubleBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalDoubleBuiltinType();
}

Type *Checker::GlobalCharType() const
{
    return GetGlobalTypesHolder()->GlobalCharType();
}
Type *Checker::GlobalCharBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalCharBuiltinType();
}

Type *Checker::GlobalBooleanType() const
{
    return GetGlobalTypesHolder()->GlobalBooleanType();
}

Type *Checker::GlobalBooleanBuiltinType() const
{
    return GetGlobalTypesHolder()->GlobalBooleanBuiltinType();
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
    return GetGlobalTypesHolder()->GlobalBigIntBuiltinType();
}

ObjectType *Checker::GlobalObjectType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalObjectType);
}

UnionType *Checker::GlobalUnionUndefinedNull() const
{
    auto *ret = (GetGlobalTypesHolder()->*&GlobalTypesHolder::GlobalUnionUndefinedNull)();
    return ret != nullptr ? ret->AsUnionType() : nullptr;
}

ObjectType *Checker::GlobalBuiltinClassType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalClassBuiltinType);
}

ObjectType *Checker::GlobalBuiltinResizableArrayType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalArrayBuiltinType);
}

ObjectType *Checker::GlobalBuiltinStringType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalStringBuiltinType);
}

ObjectType *Checker::GlobalBuiltinBigIntType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalBigIntBuiltinType);
}

ObjectType *Checker::GlobalBuiltinThrowableType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalThrowableBuiltinType);
}

ObjectType *Checker::GlobalStringBuilderBuiltinType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalStringBuilderBuiltinType);
}

ObjectType *Checker::GlobalBuiltinPromiseType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalPromiseBuiltinType);
}

ObjectType *Checker::GlobalBuiltinFunctionType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalFunctionBuiltinType);
}

ObjectType *Checker::GlobalBuiltinIterableType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalIterableBuiltinType);
}

ObjectType *Checker::GlobalBuiltinIteratorType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalIteratorBuiltinType);
}

ObjectType *Checker::GlobalBuiltinIteratorResultType() const
{
    return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalIteratorResultBuiltinType);
}

ObjectType *Checker::GlobalBuiltinBoxType(Type *contents)
{
    ES2PANDA_ASSERT(contents->IsReferenceType());
    if (!contents->IsObjectType() || !contents->IsUnboxableObject()) {
        auto *base = GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalBoxBuiltinType);
        auto substitution = Substitution {};
        ES2PANDA_ASSERT(base != nullptr);
        substitution.emplace(base->TypeArguments()[0]->AsTypeParameter(), contents);
        return base->Substitute(Relation(), &substitution);
    }

    switch (contents->AsObjectType()->UnboxableKind()) {
        case ObjectFlags::BUILTIN_BOOLEAN:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalBooleanBoxBuiltinType);
        case ObjectFlags::BUILTIN_BYTE:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalByteBoxBuiltinType);
        case ObjectFlags::BUILTIN_SHORT:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalShortBoxBuiltinType);
        case ObjectFlags::BUILTIN_CHAR:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalCharBoxBuiltinType);
        case ObjectFlags::BUILTIN_INT:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalIntBoxBuiltinType);
        case ObjectFlags::BUILTIN_LONG:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalLongBoxBuiltinType);
        case ObjectFlags::BUILTIN_FLOAT:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalFloatBoxBuiltinType);
        case ObjectFlags::BUILTIN_DOUBLE:
            return GetGlobalObjectType(GetGlobalTypesHolder(), &GlobalTypesHolder::GlobalDoubleBoxBuiltinType);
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
