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
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "es2panda.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/typed.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <array>
#include <utility>

namespace ark::es2panda::checker {

static void CheckWarnings(Checker *checker, parser::Program *program, const util::Options &options);

void Checker::CheckObjectLiteralKeys(const ArenaVector<ir::Expression *> &properties)
{
    std::set<util::StringView> fieldNames {};
    std::set<util::StringView> methodNames {};

    for (auto property : properties) {
        if (!property->IsProperty()) {
            continue;
        }
        auto propertyDecl = property->AsProperty();
        auto propKey = propertyDecl->Key();
        if (!propKey->IsIdentifier() && !propKey->IsStringLiteral()) {
            continue;
        }

        // number kind only used here
        auto propName = propKey->IsIdentifier() ? propKey->AsIdentifier()->Name() : propKey->AsStringLiteral()->Str();
        if (fieldNames.find(propName) != fieldNames.end()) {
            LogError(diagnostic::OBJ_LIT_PROPERTY_REDECLARATION, {}, property->Start());
        }

        // Method names can duplicate because of possible overloading
        if (!propertyDecl->Value()->IsArrowFunctionExpression()) {
            if (methodNames.find(propName) != methodNames.end()) {
                LogError(diagnostic::OBJ_LIT_PROPERTY_REDECLARATION, {}, property->Start());
            }
            fieldNames.insert(propName);
        } else {
            methodNames.insert(propName);
        }
    }
}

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
        if (!var->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE)) {
            continue;
        }
        auto *decl = var->Declaration()->Node();
        auto internalName = decl->IsClassDefinition() ? decl->AsClassDefinition()->InternalName()
                                                      : decl->AsTSInterfaceDeclaration()->InternalName();
        if (auto id = globals->NameToId(internalName)) {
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

bool Checker::StartChecker(varbinder::Binder *varbinder, const util::Options &options)
{
    if (options.IsParseOnly()) {
        return false;
    }

    struct SourceCheckScope {
        bool &active;
        bool previous;
        ~SourceCheckScope()
        {
            active = previous;
        }
    } scope {root_.checkingSource_, std::exchange(root_.checkingSource_, true)};

    auto *binder = varbinder;
    InitializeBuiltins(binder);

    CheckProgram(Program(), true);

#ifndef NDEBUG
    for (auto *func : varbinder->FunctionScopes()) {
        ES2PANDA_ASSERT(!func->Node()->AsScriptFunction()->Scope()->Name().Empty());
    }
#endif

    CheckWarnings(this, Program(), options);

    return !IsAnyError();
}

// A client can request a signature without ever checking its body. Validate
// written export contracts once per declaring program, before such requests.
static void CheckExportedMethod(Checker *checker, ir::MethodDefinition *method)
{
    auto *function = method->Function();
    if (function->ReturnTypeAnnotation() == nullptr && !method->IsConstructor() && !function->IsSetter() &&
        !method->HasAnyModifier(ir::ModifierFlags::PRIVATE) && util::Helpers::IsExported(method)) {
        checker->LogError(diagnostic::EXPORTED_ENTITIES_DOESNOT_HAS_TYPEANNO, {"function", method->Id()->Name()},
                          method->Start());
    }
}

static void CheckExportAnnotations(Checker *checker, ArenaVector<ir::AstNode *> const &members)
{
    for (auto *member : members) {
        if (member->IsMethodDefinition()) {
            auto *method = member->AsMethodDefinition();
            CheckExportedMethod(checker, method);
            for (auto *overload : method->Overloads()) {
                CheckExportedMethod(checker, overload);
            }
        } else if (member->IsClassProperty()) {
            auto *field = member->AsClassProperty();
            if (field->TypeAnnotation() == nullptr && !field->HasAnyModifier(ir::ModifierFlags::PRIVATE) &&
                field->Id()->Name() != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY &&
                util::Helpers::IsExported(field)) {
                auto *kind = field->Parent()->IsClassDefinition() && field->Parent()->AsClassDefinition()->IsGlobal()
                                 ? "variable"
                                 : "class property";
                checker->LogError(diagnostic::EXPORTED_ENTITIES_DOESNOT_HAS_TYPEANNO, {kind, field->Id()->Name()},
                                  field->Start());
            }
        }
    }
}

void Checker::CheckProgram(parser::Program *program, bool runAnalysis)
{
    auto *savedProgram = Program();
    SetProgram(program);

    program->GetExternalDecls()->Visit([this](auto *extProg) {
        if (extProg->IsASTLowered() || !extProg->IsProgramModified()) {
            return;
        }
        auto *savedProgram2 = Binder()->Program();
        varbinder::RecordTableContext recordTableCtx(Binder(), extProg);
        Binder()->SetProgram(extProg);
        Binder()->ResetTopScope(extProg->GlobalScope());
        FlowScope flow(Analyzer());

        CheckProgram(extProg, Binder()->IsGenStdLib() || extProg->IsBuiltSimultaneously() ||
                                  extProg->template Is<util::ModuleKind::METADATA_DECL>());
        Binder()->SetProgram(savedProgram2);
        Binder()->ResetTopScope(savedProgram2->GlobalScope());
        extProg->SetProgramModified(false);
    });

    ES2PANDA_ASSERT(Program()->Ast()->IsProgram());

    auto *records = Binder()->GetRecordTable();
    for (auto *definition : records->ClassDefinitions()) {
        CheckExportAnnotations(this, definition->Body());
    }
    for (auto *interface : records->InterfaceDeclarations()) {
        CheckExportAnnotations(this, interface->Body()->Body());
    }

    DiagnosticChecks diagnostics(this);
    if (runAnalysis) {
        ControlFlowGraphs graphs(this);
        Analyzer().CheckNode(Program()->Ast());
        ES2PANDA_ASSERT(root_.bodyCheck_ == nullptr);
        diagnostics.Drain();
        if (!IsAnyError()) {
            CheckReachability(this, &graphs, Program()->Ast());
            CheckDefiniteAssignment(this, &graphs, Program()->Ast());
        }
    } else if (!Binder()->GetContext()->lazyCheck) {
        Analyzer().CheckNode(Program()->Ast());
        ES2PANDA_ASSERT(root_.bodyCheck_ == nullptr);
        diagnostics.Drain();
    }

    ES2PANDA_ASSERT(Binder()->CheckRecordTablesConsistency(program));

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
