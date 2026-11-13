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

#include "ir/base/property.h"
#include "ir/astNode.h"
#include "ir/typed.h"
#include <mutex>
#include <public/public.h>
#include <utility>

#include "checker.h"

#include "es2panda.h"
#include "ir/base/classDefinition.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/statements/blockStatement.h"
#include "types/type.h"
#include "varbinder/binder.h"
#include "parser/program/program.h"
#include "checker/ets/aliveAnalyzer.h"
#include "checker/ets/assignAnalyzer.h"
#include "checker/ets/warningAnalyzer.h"
#include "checker/types/globalTypesHolder.h"
#include "ir/base/scriptFunction.h"
#include "util/helpers.h"
#include "checker/types/ets/tupleType.h"

namespace ark::es2panda::checker {

void Checker::ReputCheckerDataProgram(Checker *eChecker)
{
    if (!Analyzer().HasStatus(CheckerStatus::BUILTINS_INITIALIZED)) {
        SetGlobalTypesHolder(eChecker->GetGlobalTypesHolder());
        Analyzer().AddStatus(CheckerStatus::BUILTINS_INITIALIZED);
    }

    if (auto it = readdedChecker_.find(eChecker); it != readdedChecker_.end()) {
        return;
    }
    readdedChecker_.insert(eChecker->readdedChecker_.begin(), eChecker->readdedChecker_.end());
    auto &computedAbstractMapToCopy = eChecker->GetCachedComputedAbstracts();
    for (auto &[key, value] : computedAbstractMapToCopy) {
        if (Queries().cachedComputedAbstracts_.find(key) != Queries().cachedComputedAbstracts_.end()) {
            return;
        }
        auto &[v1, v2] = value;
        std::vector<FunctionType *> newV1;
        std::unordered_set<ObjectType *> newV2;
        newV1.assign(v1.cbegin(), v1.cend());
        newV2.insert(v2.cbegin(), v2.cend());
        Queries().cachedComputedAbstracts_.try_emplace(key, newV1, newV2);
    }

    auto &globalArraySigs = eChecker->Queries().globalArraySignatures_;
    Queries().globalArraySignatures_.insert(globalArraySigs.cbegin(), globalArraySigs.cend());

    auto &apparentTypes = eChecker->Queries().apparentTypes_;
    Queries().apparentTypes_.insert(apparentTypes.cbegin(), apparentTypes.cend());

    auto &objectInstantiationMap = eChecker->Queries().objectInstantiationMap_;
    for (auto &[key, value] : objectInstantiationMap) {
        if (Queries().objectInstantiationMap_.find(key) == Queries().objectInstantiationMap_.end()) {
            Queries().objectInstantiationMap_.insert(objectInstantiationMap.cbegin(), objectInstantiationMap.cend());
        }
    }

    auto &invokeToArrowSignatures = eChecker->Queries().invokeToArrowSignatures_;
    Queries().invokeToArrowSignatures_.insert(invokeToArrowSignatures.cbegin(), invokeToArrowSignatures.cend());
    auto &arrowToFuncInterfaces = eChecker->Queries().arrowToFuncInterfaces_;
    Queries().arrowToFuncInterfaces_.insert(arrowToFuncInterfaces.cbegin(), arrowToFuncInterfaces.cend());
    auto unionAssemblerTypes = eChecker->Queries().unionAssemblerTypes_;
    Queries().unionAssemblerTypes_.insert(unionAssemblerTypes.cbegin(), unionAssemblerTypes.cend());
}

void Checker::ReputCheckerData()
{
    readdedChecker_.insert(this);

    Program()->GetExternalDecls()->Visit([this](auto *extProg) {
        if (!extProg->IsProgramModified() && !extProg->template Is<util::ModuleKind::METADATA_DECL>()) {
            ReputCheckerDataProgram(extProg->Checker());
        }
    });
}

static util::StringView InitBuiltin(Checker *checker, std::string_view signature)
{
    const auto &varMap = checker->Binder()->TopScope()->Bindings();
    const auto iterator = varMap.find(signature);
    ES2PANDA_ASSERT(iterator != varMap.end());
    auto *var = iterator->second;
    Type *type {nullptr};
    if (var->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE)) {
        if (var->Declaration()->Node()->IsClassDefinition()) {
            type = checker->BuildBasicClassProperties(var->Declaration()->Node()->AsClassDefinition());
        } else {
            ES2PANDA_ASSERT(var->Declaration()->Node()->IsTSInterfaceDeclaration());
            type = checker->BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
        }
        checker->GetGlobalTypesHolder()->InitializeBuiltin(iterator->first, type);
    }
    return iterator->first;
}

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

static void SetupBuiltinMember(varbinder::Variable *var)
{
    auto *type = var->TsType();
    if (type == nullptr || !type->IsObjectType()) {
        return;
    }
}

// clang-format off
// NOLINTNEXTLINE(modernize-avoid-c-arrays)
static constexpr std::string_view BUILTINS_TO_INIT[] = {
    compiler::Signatures::BUILTIN_OBJECT_CLASS,
    compiler::Signatures::BUILTIN_STRING_CLASS,
    compiler::Signatures::BUILTIN_BIGINT_CLASS,
    compiler::Signatures::BUILTIN_ERROR_CLASS,
    compiler::Signatures::BUILTIN_TYPE_CLASS,
    compiler::Signatures::BUILTIN_PROMISE_CLASS,
    compiler::Signatures::BUILTIN_BOOLEAN_CLASS,
    compiler::Signatures::BUILTIN_BYTE_CLASS,
    compiler::Signatures::BUILTIN_CHAR_CLASS,
    compiler::Signatures::BUILTIN_SHORT_CLASS,
    compiler::Signatures::BUILTIN_INT_CLASS,
    compiler::Signatures::BUILTIN_LONG_CLASS,
    compiler::Signatures::BUILTIN_FLOAT_CLASS,
    compiler::Signatures::BUILTIN_DOUBLE_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION0_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION1_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION2_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION3_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION4_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION5_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION6_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION7_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION8_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION9_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION10_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION11_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION12_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION13_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION14_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION15_CLASS,
    compiler::Signatures::BUILTIN_FUNCTION16_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA0_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA1_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA2_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA3_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA4_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA5_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA6_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA7_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA8_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA9_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA10_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA11_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA12_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA13_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA14_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA15_CLASS,
    compiler::Signatures::BUILTIN_LAMBDA16_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR0_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR1_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR2_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR3_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR4_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR5_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR6_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR7_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR8_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR9_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR10_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR11_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR12_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR13_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR14_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR15_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONR16_CLASS,
    compiler::Signatures::BUILTIN_FUNCTIONN_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR0_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR1_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR2_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR3_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR4_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR5_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR6_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR7_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR8_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR9_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR10_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR11_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR12_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR13_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR14_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR15_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAR16_CLASS,
    compiler::Signatures::BUILTIN_LAMBDAN_CLASS,
    compiler::Signatures::BUILTIN_TUPLE0_CLASS,
    compiler::Signatures::BUILTIN_TUPLE1_CLASS,
    compiler::Signatures::BUILTIN_TUPLE2_CLASS,
    compiler::Signatures::BUILTIN_TUPLE3_CLASS,
    compiler::Signatures::BUILTIN_TUPLE4_CLASS,
    compiler::Signatures::BUILTIN_TUPLE5_CLASS,
    compiler::Signatures::BUILTIN_TUPLE6_CLASS,
    compiler::Signatures::BUILTIN_TUPLE7_CLASS,
    compiler::Signatures::BUILTIN_TUPLE8_CLASS,
    compiler::Signatures::BUILTIN_TUPLE9_CLASS,
    compiler::Signatures::BUILTIN_TUPLE10_CLASS,
    compiler::Signatures::BUILTIN_TUPLE11_CLASS,
    compiler::Signatures::BUILTIN_TUPLE12_CLASS,
    compiler::Signatures::BUILTIN_TUPLE13_CLASS,
    compiler::Signatures::BUILTIN_TUPLE14_CLASS,
    compiler::Signatures::BUILTIN_TUPLE15_CLASS,
    compiler::Signatures::BUILTIN_TUPLE16_CLASS,
    compiler::Signatures::BUILTIN_TUPLEN_CLASS,
};
// clang-format on

static void IntializeFunctionInterfaces(GlobalTypesHolder *typeHolder)
{
    auto const getItf = [typeHolder](size_t arity, bool hasRest) {
        return typeHolder->GlobalFunctionBuiltinType(arity, hasRest)->AsObjectType();
    };

    for (size_t arity = 0; arity <= typeHolder->VariadicFunctionTypeThreshold(); arity++) {
        getItf(arity, false)->AddObjectFlag(ObjectFlags::FUNCTIONAL);
        getItf(arity, true)->AddObjectFlag(ObjectFlags::FUNCTIONAL);
    }
}

void Checker::InitializeBuiltins(varbinder::Binder *varbinder)
{
    if (Analyzer().HasStatus(CheckerStatus::BUILTINS_INITIALIZED)) {
        return;
    }

    const auto varMap = varbinder->TopScope()->Bindings();
    if (varMap.find(compiler::Signatures::BUILTIN_OBJECT_CLASS) == varMap.end()) {
        return;
    }

    auto const objectName = InitBuiltin(this, compiler::Signatures::BUILTIN_OBJECT_CLASS);

    for (auto sig : BUILTINS_TO_INIT) {
        InitBuiltin(this, sig);
    }

    IntializeFunctionInterfaces(GetGlobalTypesHolder());

    for (const auto &[name, var] : varMap) {
        (void)name;
        SetupBuiltinMember(var);
    }

    for (const auto &[name, var] : varMap) {
        if (name == objectName) {
            continue;
        }

        if (var->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE)) {
            if (var->TsType() == nullptr) {
                InitializeBuiltin(var, name);
            } else {
                GetGlobalTypesHolder()->InitializeBuiltin(name, var->TsType());
            }
        }
    }

    Analyzer().AddStatus(CheckerStatus::BUILTINS_INITIALIZED);
}

void Checker::InitializeBuiltin(varbinder::Variable *var, const util::StringView &name)
{
    Type *type {nullptr};
    if (var->Declaration()->Node()->IsClassDefinition()) {
        type = BuildBasicClassProperties(var->Declaration()->Node()->AsClassDefinition());
    } else {
        ES2PANDA_ASSERT(var->Declaration()->Node()->IsTSInterfaceDeclaration());
        type = BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
    }
    GetGlobalTypesHolder()->InitializeBuiltin(name, type);
}

bool Checker::StartChecker(varbinder::Binder *varbinder, const util::Options &options)
{
    if (options.IsParseOnly()) {
        return false;
    }

    auto *binder = varbinder;
    InitializeBuiltins(binder);

    CheckProgram(Program(), true);

#ifndef NDEBUG
    for (auto *func : varbinder->FunctionScopes()) {
        ES2PANDA_ASSERT(!func->Node()->AsScriptFunction()->Scope()->Name().Empty());
    }
#endif

    CheckWarnings(Program(), options);

    return !IsAnyError();
}

void Checker::CheckProgram(parser::Program *program, bool runAnalysis)
{
    auto *savedProgram = Program();
    SetProgram(program);

    program->GetExternalDecls()->Visit([this](auto *extProg) {
        if (extProg->IsASTLowered() || !extProg->IsProgramModified()) {
            return;
        }
        extProg->PushChecker(this);
        auto *savedProgram2 = Binder()->Program();
        varbinder::RecordTableContext recordTableCtx(Binder(), extProg);
        Binder()->SetProgram(extProg);
        Binder()->ResetTopScope(extProg->GlobalScope());
        checker::SavedCheckerContext savedContext(this, Analyzer().State().Status(), Analyzer().State().ContainingClass());
        Analyzer().AddStatus(checker::CheckerStatus::IN_EXTERNAL);

        CheckProgram(extProg, Binder()->IsGenStdLib() || extProg->IsBuiltSimultaneously() ||
                                  extProg->template Is<util::ModuleKind::METADATA_DECL>());
        Binder()->SetProgram(savedProgram2);
        Binder()->ResetTopScope(savedProgram2->GlobalScope());
        extProg->SetProgramModified(false);
    });

    ES2PANDA_ASSERT(Program()->Ast()->IsProgram());

    if (runAnalysis) {
        Analyzer().CheckNode(Program()->Ast());
        if (!IsAnyError()) {
            AliveAnalyzer aliveAnalyzer(Program()->Ast(), this);
            AssignAnalyzer(this).Analyze(Program()->Ast());
        }
    } else if (!Binder()->GetContext()->lazyCheck) {
        Analyzer().CheckNode(Program()->Ast());
    }

    ES2PANDA_ASSERT(Binder()->CheckRecordTablesConsistency(program));

    SetProgram(savedProgram);
}

void Checker::CheckWarnings(parser::Program *program, const util::Options &options)
{
    const auto &etsWarningCollection = options.GetEtsWarningCollection();
    for (const auto warning : etsWarningCollection) {
        WarningAnalyzer(Program()->Ast(), program, warning, DiagnosticEngine());
    }
}

Type *Checker::CheckTypeCached(ir::Expression *expr)
{
    if (expr->TsType() == nullptr) {
        expr->SetTsType(Analyzer().CheckNode(expr));
    }

    return expr->TsType();
}

bool Checker::IsClassStaticMethod(checker::ObjectType *objType, checker::Signature *signature)
{
    return objType->HasObjectFlag(checker::ObjectFlags::CLASS) &&
           signature->HasSignatureFlag(checker::SignatureFlags::STATIC);
}

[[nodiscard]] TypeFlag Checker::TypeKind(const Type *const type) noexcept
{
    // These types were not present in the _TYPE list. Some of them are omitted intentionally, other are just bugs
    static constexpr auto TO_CLEAR = TypeFlag::CONSTANT | TypeFlag::GENERIC | TypeFlag::NUMERIC_ENUM |
                                     TypeFlag::STRING_ENUM | TypeFlag::READONLY | TypeFlag::TYPE_ALIAS |
                                     TypeFlag::TYPE_ERROR;

    CHECK_NOT_NULL(type);
    auto res = static_cast<checker::TypeFlag>(type->TypeFlags() & ~(TO_CLEAR));
    ES2PANDA_ASSERT_POS(res == TypeFlag::NONE || helpers::math::IsPowerOfTwo(res & ~(TypeFlag::NONE)),
                        ark::es2panda::GetPositionForDiagnostic());
    return res;
}

template <typename... Args>
ObjectType *Checker::AsObjectType(Type *(GlobalTypesHolder::*typeFunctor)(Args...), Args... args) const
{
    auto *ret = (GetGlobalTypesHolder()->*typeFunctor)(args...);
    return ret != nullptr ? ret->AsObjectType() : nullptr;
}

template <typename... Args>
ObjectType *Checker::AsObjectType(Type *(GlobalTypesHolder::*typeFunctor)(Args...) const, Args... args) const
{
    auto *ret = (GetGlobalTypesHolder()->*typeFunctor)(args...);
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

Type *Checker::GlobalStringLiteralType() const
{
    return GetGlobalTypesHolder()->GlobalStringLiteralType();
}

Type *Checker::GlobalBigIntType() const
{
    return GetGlobalTypesHolder()->GlobalBigIntBuiltinType();
}

ObjectType *Checker::GlobalObjectType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalObjectType);
}

UnionType *Checker::GlobalUnionUndefinedNull() const
{
    auto *ret = (GetGlobalTypesHolder()->*&GlobalTypesHolder::GlobalUnionUndefinedNull)();
    return ret != nullptr ? ret->AsUnionType() : nullptr;
}

UnionType *Checker::GlobalUnionUndefinedNullObject() const
{
    auto *ret = (GetGlobalTypesHolder()->*&GlobalTypesHolder::GlobalUnionUndefinedNullObject)();
    return ret != nullptr ? ret->AsUnionType() : nullptr;
}

ObjectType *Checker::GlobalBuiltinClassType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalClassBuiltinType);
}

ObjectType *Checker::GlobalBuiltinResizableArrayType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalArrayBuiltinType);
}

ObjectType *Checker::GlobalBuiltinStringType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalStringBuiltinType);
}

ObjectType *Checker::GlobalBuiltinBigIntType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalBigIntBuiltinType);
}

ObjectType *Checker::GlobalBuiltinTypeType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalTypeBuiltinType);
}

ObjectType *Checker::GlobalBuiltinErrorType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalErrorBuiltinType);
}

ObjectType *Checker::GlobalStringBuilderBuiltinType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalStringBuilderBuiltinType);
}

ObjectType *Checker::GlobalBuiltinPromiseType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalPromiseBuiltinType);
}

ObjectType *Checker::GlobalBuiltinFunctionType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalFunctionBuiltinType);
}

ObjectType *Checker::GlobalBuiltinIterableType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalIterableBuiltinType);
}

ObjectType *Checker::GlobalBuiltinIteratorType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalIteratorBuiltinType);
}

ObjectType *Checker::GlobalBuiltinIteratorResultType() const
{
    return AsObjectType(&GlobalTypesHolder::GlobalIteratorResultBuiltinType);
}

ObjectType *Checker::GlobalBuiltinFunctionType(size_t nargs, bool hasRest) const
{
    return AsObjectType(&GlobalTypesHolder::GlobalFunctionBuiltinType, nargs, hasRest);
}

ObjectType *Checker::GlobalBuiltinLambdaType(size_t nargs, bool hasRest) const
{
    return AsObjectType(&GlobalTypesHolder::GlobalLambdaBuiltinType, nargs, hasRest);
}

ObjectType *Checker::GlobalBuiltinTupleType(size_t const nargs) const
{
    return AsObjectType(&GlobalTypesHolder::GlobalTupleBuiltinType, nargs);
}

size_t Checker::GlobalBuiltinFunctionTypeVariadicThreshold() const
{
    return GetGlobalTypesHolder()->VariadicFunctionTypeThreshold();
}

ObjectType *Checker::GlobalBuiltinBoxType(Type *contents)
{
    ES2PANDA_ASSERT(contents->IsReferenceType());
    if (!contents->IsUnboxableObject()) {
        auto *base = AsObjectType(&GlobalTypesHolder::GlobalBoxBuiltinType);
        auto substitution = Substitution {};
        ES2PANDA_ASSERT(base != nullptr);
        substitution.emplace(base->TypeArguments()[0]->AsTypeParameter(), contents);
        return base->Substitute(Relation(), &substitution);
    }

    switch (contents->AsObjectType()->UnboxableKind()) {
        case ObjectFlags::BUILTIN_BOOLEAN:
            return AsObjectType(&GlobalTypesHolder::GlobalBooleanBoxBuiltinType);
        case ObjectFlags::BUILTIN_BYTE:
            return AsObjectType(&GlobalTypesHolder::GlobalByteBoxBuiltinType);
        case ObjectFlags::BUILTIN_SHORT:
            return AsObjectType(&GlobalTypesHolder::GlobalShortBoxBuiltinType);
        case ObjectFlags::BUILTIN_CHAR:
            return AsObjectType(&GlobalTypesHolder::GlobalCharBoxBuiltinType);
        case ObjectFlags::BUILTIN_INT:
            return AsObjectType(&GlobalTypesHolder::GlobalIntBoxBuiltinType);
        case ObjectFlags::BUILTIN_LONG:
            return AsObjectType(&GlobalTypesHolder::GlobalLongBoxBuiltinType);
        case ObjectFlags::BUILTIN_FLOAT:
            return AsObjectType(&GlobalTypesHolder::GlobalFloatBoxBuiltinType);
        case ObjectFlags::BUILTIN_DOUBLE:
            return AsObjectType(&GlobalTypesHolder::GlobalDoubleBoxBuiltinType);
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

GlobalArraySignatureMap &Checker::GlobalArrayTypes()
{
    return Queries().globalArraySignatures_;
}

const GlobalArraySignatureMap &Checker::GlobalArrayTypes() const
{
    return Queries().globalArraySignatures_;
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

Type *Checker::TypeError(varbinder::Variable *var, const diagnostic::DiagnosticKind &diagKind,
                         const lexer::SourcePosition &at)
{
    return TypeError(var, diagKind, {}, at);
}

Type *Checker::TypeError(varbinder::Variable *var, const diagnostic::DiagnosticKind &diagKind,
                         const util::DiagnosticMessageParams &list, const lexer::SourcePosition &at)
{
    LogError(diagKind, list, at);
    var->SetTsType(GlobalTypeError());
    return var->TsType();
}

void Checker::HandleUpdatedCallExpressionNode(ir::CallExpression *callExpr)
{
    Binder()->HandleCustomNodes(callExpr);
}

Type *Checker::SelectGlobalIntegerTypeForNumeric(Type *type) const
{
    if (type->IsObjectType()) {
        auto const *objectType = type->AsObjectType();

        if (objectType->HasObjectFlag(ObjectFlags::BUILTIN_FLOAT)) {
            return GlobalIntBuiltinType();
        }

        if (objectType->HasObjectFlag(ObjectFlags::BUILTIN_DOUBLE)) {
            return GlobalLongBuiltinType();
        }
    }
    return type;
}

Signature *Checker::FindExtensionSetterInMap(util::StringView name, ObjectType *type)
{
    return GetGlobalTypesHolder()->FindExtensionSetterInMap(name, type);
}

Signature *Checker::FindExtensionGetterInMap(util::StringView name, ObjectType *type)
{
    return GetGlobalTypesHolder()->FindExtensionGetterInMap(name, type);
}

void Checker::InsertExtensionSetterToMap(util::StringView name, ObjectType *type, Signature *sig)
{
    GetGlobalTypesHolder()->InsertExtensionSetterToMap(name, type, sig);
}

bool Checker::HasParameterlessConstructor(checker::Type *type)
{
    if (!type->IsObjectType()) {
        return false;
    }

    auto *objType = type->AsObjectType();
    for (auto *ctorSig : objType->ConstructSignatures(this)) {
        if (ctorSig != nullptr && ctorSig->Params().empty() && !ctorSig->HasRestParameter()) {
            return true;
        }
    }

    return false;
}

void Checker::InsertExtensionGetterToMap(util::StringView name, ObjectType *type, Signature *sig)
{
    GetGlobalTypesHolder()->InsertExtensionGetterToMap(name, type, sig);
}

/* Invoke method name in functional interfaces */
std::string Checker::FunctionalInterfaceInvokeName(size_t arity, bool hasRest)
{
    if (arity < GlobalBuiltinFunctionTypeVariadicThreshold()) {
        return (hasRest ? "invokeR" : "invoke") + std::to_string(arity);
    }
    return "unsafeCall";
}

bool Checker::IsInGeneratedSetterForReadonlyProperty()
{
    auto *sig = Analyzer().State().ContainingSignature();
    if (sig == nullptr || !sig->HasFunction()) {
        return false;
    }

    if (!sig->HasSignatureFlag(SignatureFlags::SETTER)) {
        return false;
    }

    const ir::ScriptFunction *func = sig->Function();
    return (func->OriginalNode() != nullptr) && func->OriginalNode()->IsClassProperty() &&
           func->OriginalNode()->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::READONLY);
}

}  // namespace ark::es2panda::checker
