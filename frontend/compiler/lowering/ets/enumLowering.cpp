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
#include "checker/types/ets/enumType.h"
#include "checker/types/type.h"
#include "compiler/lowering/ets/binaryExpressionLowering.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "enumLowering.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/superExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/typeNode.h"
#include "lexer/token/number.h"
#include "util/es2pandaMacros.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

namespace {

[[nodiscard]] static ir::ParameterExpression *MakeFunctionParam(public_lib::Context *ctx, const util::StringView &name,
                                                                ir::TypeNode *const typeAnnotation)
{
    auto *const paramIdent = ctx->AllocNode<ir::Identifier>(name, typeAnnotation, ctx->Allocator());
    paramIdent->SetRange(typeAnnotation->Range());
    auto *const param = ctx->AllocNode<ir::ParameterExpression>(paramIdent, false, ctx->Allocator());

    return param;
}

[[nodiscard]] static ir::Identifier *MakeParamRefIdent(public_lib::Context *ctx, ir::ParameterExpression *paramExpr)
{
    auto *const refIdent = ctx->AllocNode<ir::Identifier>(paramExpr->Ident()->Name(), ctx->Allocator());
    ES2PANDA_ASSERT(refIdent);
    refIdent->SetRange(paramExpr->Ident()->Range());
    refIdent->SetVariable(paramExpr->Ident()->Variable());
    return refIdent;
}

[[nodiscard]] static ir::TypeReference *MakeTypeReference(public_lib::Context *ctx, const util::StringView &name)
{
    auto *const ident = ctx->AllocNode<ir::Identifier>(name, ctx->Allocator());
    auto *const referencePart = ctx->AllocNode<ir::TypeReferencePart>(ident, ctx->Allocator());
    return ctx->AllocNode<ir::TypeReference>(referencePart, ctx->Allocator());
}

static ir::MethodDefinition *MakeMethodDef(public_lib::Context *ctx, ir::ClassDefinition *enumClass,
                                           ir::Identifier *const ident, ir::ScriptFunction *const function)
{
    auto *const functionExpr = ctx->AllocNode<ir::FunctionExpression>(function);
    auto *const identClone = ident->Clone(ctx->Allocator(), nullptr);

    auto *const methodDef = ctx->AllocNode<ir::MethodDefinition>(
        ir::MethodDefinitionKind::METHOD, identClone, functionExpr, function->Modifiers(), ctx->Allocator(), false);
    methodDef->SetParent(enumClass);
    enumClass->EmplaceBody(methodDef);

    return methodDef;
}

}  // namespace

void EnumLoweringPhase::LogError(const diagnostic::DiagnosticKind &diagnostic,
                                 const util::DiagnosticMessageParams &diagnosticParams,
                                 const lexer::SourcePosition &pos)
{
    context_->diagnosticEngine->LogDiagnostic(diagnostic, diagnosticParams, pos);
}

// This function was created to reduce the size of `CheckEnumMemberType`
template <EnumLoweringPhase::EnumType TYPE_NODE>
void EnumLoweringPhase::HandleIntEnumLongLiteralError(ir::TSEnumMember *member, const lexer::Number &asNumber,
                                                      bool &hasLoggedError, bool *hasLongLiteral)
{
    if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::INT) {
        *hasLongLiteral = true;
        LogError(diagnostic::ERROR_NO_ENUM_MIXED_TYPES, {}, member->Init()->Start());
        if (member->IsGenerated() && asNumber.GetLong() == std::numeric_limits<int64_t>::min()) {
            LogError(diagnostic::ERROR_ARKTS_NO_ENUM_MIXED_TYPES, {}, member->Init()->Start());
            hasLoggedError = true;
        }
    }
}

template <EnumLoweringPhase::EnumType TYPE_NODE>
bool EnumLoweringPhase::CheckEnumMemberType(const ArenaVector<ir::AstNode *> &enumMembers, bool &hasLoggedError,
                                            bool isAnnoted, bool *hasLongLiteral)
{
    for (auto *member : enumMembers) {
        auto *init = member->AsTSEnumMember()->Init();

        auto mixedTypesError = [&](bool typeCondition, bool checkGenerated) -> bool {
            if (checkGenerated && member->AsTSEnumMember()->IsGenerated()) {
                LogError(diagnostic::ENUM_NON_INT_TYPE_ALL_ITEMS_INIT, {}, init->Start());
                hasLoggedError = true;
            } else if (!typeCondition) {
                LogError(diagnostic::ERROR_ARKTS_NO_ENUM_MIXED_TYPES, {}, init->Start());
                hasLoggedError = true;
            }

            return typeCondition;
        };

        if (!init->IsLiteral()) {
            continue;  // The generated constructor checks the value against the enum base.
        }

        if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::STRING) {
            mixedTypesError(init->IsStringLiteral(), true);
            continue;
        }

        if (!mixedTypesError(init->IsNumberLiteral(), false)) {
            continue;
        }

        auto &asNumber = init->AsNumberLiteral()->Number();

        if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::INT) {
            if (isAnnoted) {
                mixedTypesError(asNumber.CanGetValue<int32_t>(), false);
                continue;
            }
            if (!mixedTypesError(asNumber.IsInteger(), false) || !asNumber.IsLong()) {
                continue;
            }
            HandleIntEnumLongLiteralError<TYPE_NODE>(member->AsTSEnumMember(), asNumber, hasLoggedError,
                                                     hasLongLiteral);
        } else if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::LONG) {
            mixedTypesError(asNumber.CanGetValue<int64_t>(), false);
        } else if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::FLOAT) {
            mixedTypesError(asNumber.IsFloat(), true);
        } else if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::DOUBLE) {
            mixedTypesError(init->AsNumberLiteral(), true);
        } else if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::BYTE) {
            mixedTypesError(asNumber.CanGetValue<int8_t>(), false);
        } else if constexpr (TYPE_NODE == EnumLoweringPhase::EnumType::SHORT) {
            mixedTypesError(asNumber.CanGetValue<int16_t>(), false);
        } else {
            ES2PANDA_UNREACHABLE();  // Unsupported TypeNode in CheckEnumMemberType.
        }
    }
    return !hasLoggedError;
}

[[nodiscard]] ir::ScriptFunction *EnumLoweringPhase::MakeFunction(FunctionInfo &&functionInfo)
{
    ir::BlockStatement *bodyBlock = nullptr;

    if (functionInfo.enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        functionInfo.flags |= ir::ModifierFlags::DECLARE;
    } else {
        bodyBlock = AllocNode<ir::BlockStatement>(Allocator(), std::move(functionInfo.body));
    }
    // clang-format off
    auto *const function = AllocNode<ir::ScriptFunction>(
        Allocator(), ir::ScriptFunction::ScriptFunctionData {
            bodyBlock,
            ir::FunctionSignature(nullptr, std::move(functionInfo.params), functionInfo.returnTypeAnnotation),
            ir::ScriptFunctionFlags::METHOD, functionInfo.flags});
    // clang-format on

    return function;
}

void EnumLoweringPhase::CreateEnumItemFields(const ir::TSEnumDeclaration *enumDecl, ir::ClassDefinition *enumClass)
{
    static_assert(ORDINAL_TYPE == ir::PrimitiveKind::INT);
    int32_t ordinal = 0;
    auto createEnumItemField = [this, enumClass, &ordinal](ir::TSEnumMember *const member) {
        auto *const enumMemberIdent =
            AllocNode<ir::Identifier>(member->AsTSEnumMember()->Key()->AsIdentifier()->Name(), Allocator());
        auto *const enumTypeAnnotation = MakeTypeReference(context_, enumClass->Ident()->Name());

        auto *const ordinalLiteral = AllocNode<ir::NumberLiteral>(lexer::Number(ordinal));
        ordinal++;
        ArenaVector<ir::Expression *> newExprArgs(Allocator()->Adapter());
        newExprArgs.push_back(ordinalLiteral);

        newExprArgs.push_back(member->Init()->Clone(Allocator(), nullptr)->AsExpression());

        auto *const nameIdent = member->AsTSEnumMember()->Key()->AsIdentifier();
        auto *const nameLiteral = AllocNode<ir::StringLiteral>(nameIdent->Name());
        newExprArgs.push_back(nameLiteral);

        auto enumTypeAnnotation1 = enumTypeAnnotation->Clone(Allocator(), nullptr);
        auto *const newExpression =
            AllocNode<ir::NewClassInstanceExpression>(enumTypeAnnotation1, std::move(newExprArgs));

        auto *field = AllocNode<ir::ClassProperty>(
            enumMemberIdent, newExpression, enumTypeAnnotation,
            ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC | ir::ModifierFlags::READONLY, Allocator(), false);
        enumMemberIdent->SetRange(member->Key()->Range());
        newExpression->SetRange(member->Init()->Range());
        field->SetRange(member->Range());
        field->SetOrigEnumMember(member->AsTSEnumMember());
        field->SetParent(enumClass);
        return field;
    };
    for (auto *const member : enumDecl->Members()) {
        enumClass->EmplaceBody(createEnumItemField(member->AsTSEnumMember()));
    }
}

ir::TypeNode *EnumLoweringPhase::CreateType(EnumLoweringPhase::EnumType enumType, ir::TSEnumDeclaration *enumDecl,
                                            ir::ClassDefinition *parent)
{
    if (enumDecl->TypeAnnotation() != nullptr) {
        return enumDecl->TypeAnnotation()->Clone(Allocator(), parent);
    }
    // Only integer and string enums can omit the underlying type.
    switch (enumType) {
        case EnumType::INT:
            return AllocNode<ir::PrimitiveType>(ir::PrimitiveKind::INT, Allocator());
        case EnumType::LONG:
            return AllocNode<ir::PrimitiveType>(ir::PrimitiveKind::LONG, Allocator());
        case EnumType::STRING:
            return MakeTypeReference(context_, STRING_REFERENCE_TYPE);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

ir::ClassDeclaration *EnumLoweringPhase::CreateClass(ir::TSEnumDeclaration *const enumDecl,
                                                     const DeclarationFlags flags, EnumType enumType)
{
    auto *ident = Allocator()->New<ir::Identifier>(enumDecl->Key()->Name(), Allocator());
    ident->SetRange(enumDecl->Key()->Range());
    auto enumFlag = !(enumType == EnumType::STRING) ? ir::ClassDefinitionModifiers::NUMERIC_ENUM_TRANSFORMED
                                                    : ir::ClassDefinitionModifiers::STRING_ENUM_TRANSFORMED;
    auto baseClassDefinitionFlag = ir::ClassDefinitionModifiers::CLASS_DECL | enumFlag;

    auto *superClass = MakeTypeReference(context_, BASE_CLASS_NAME);
    auto *classDef = AllocNode<ir::ClassDefinition>(
        Allocator(), ident,
        flags.isLocal ? baseClassDefinitionFlag | ir::ClassDefinitionModifiers::LOCAL : baseClassDefinitionFlag,
        enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE) ? ir::ModifierFlags::FINAL | ir::ModifierFlags::DECLARE
                                                             : ir::ModifierFlags::FINAL);
    classDef->SetAnnotations(std::move(enumDecl->Annotations()));
    classDef->SetSuper(superClass);
    auto *classDecl = AllocNode<ir::ClassDeclaration>(classDef, Allocator());

    if (ir::IsExported(enumDecl)) {
        classDecl->AddModifiers(ir::ModifierFlags::EXPORT);
        classDef->AddModifiers(ir::ModifierFlags::EXPORT);
        program_->GlobalClass()->AddToExportedClasses(classDecl);
    } else if (ir::IsDefaultExported(enumDecl)) {
        classDecl->AddModifiers(ir::ModifierFlags::DEFAULT_EXPORT);
        classDef->AddModifiers(ir::ModifierFlags::DEFAULT_EXPORT);
    } else if (ir::HasExportAlias(enumDecl)) {
        classDecl->AddModifiers(ir::ModifierFlags::EXPORT_WITH_ALIAS);
        classDef->AddModifiers(ir::ModifierFlags::EXPORT_WITH_ALIAS);
    }

    classDef->SetOrigEnumDecl(enumDecl);

    auto *payload = AllocNode<ir::ClassProperty>(
        AllocNode<ir::Identifier>(PARAM_VALUE, Allocator()), nullptr, CreateType(enumType, enumDecl, classDef),
        ir::ModifierFlags::PRIVATE | ir::ModifierFlags::READONLY, Allocator(), false);
    classDef->EmplaceBody(payload);
    payload->SetParent(classDef);
    if (!enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        CreateCCtorForEnumClass(classDef);
    }

    ir::TypeNode *enumTypeAnnotation = CreateType(enumType, enumDecl, classDef);

    CreateCtorForEnumClass(classDef, enumTypeAnnotation);
    classDecl->SetRange(enumDecl->Range());

    return classDecl;
}

void EnumLoweringPhase::CreateCCtorForEnumClass(ir::ClassDefinition *const enumClass)
{
    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    auto *id = AllocNode<ir::Identifier>(compiler::Signatures::CCTOR, Allocator());

    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());

    auto *body = AllocNode<ir::BlockStatement>(Allocator(), std::move(statements));
    auto *func = AllocNode<ir::ScriptFunction>(
        Allocator(),
        ir::ScriptFunction::ScriptFunctionData {body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
                                                ir::ScriptFunctionFlags::STATIC_BLOCK | ir::ScriptFunctionFlags::HIDDEN,
                                                ir::ModifierFlags::STATIC});

    ES2PANDA_ASSERT(func != nullptr);
    func->SetIdent(id);

    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);

    auto *const identClone = id->Clone(Allocator(), nullptr);
    auto *const methodDef =
        AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::METHOD, identClone, funcExpr,
                                        ir::ModifierFlags::PRIVATE | ir::ModifierFlags::STATIC, Allocator(), false);
    ES2PANDA_ASSERT(methodDef != nullptr);
    methodDef->SetParent(enumClass);
    enumClass->EmplaceBody(methodDef);
}

ir::ScriptFunction *EnumLoweringPhase::CreateFunctionForCtorOfEnumClass(ir::ClassDefinition *const enumClass,
                                                                        ir::TypeNode *enumType)
{
    ArenaVector<ir::Expression *> params(Allocator()->Adapter());

    auto *const intTypeAnnotation = AllocNode<ir::PrimitiveType>(ORDINAL_TYPE, Allocator());
    auto *const inputOrdinalParam = MakeFunctionParam(context_, PARAM_ORDINAL, intTypeAnnotation);
    params.push_back(inputOrdinalParam);

    auto *const inputValueParam = MakeFunctionParam(context_, PARAM_VALUE, enumType);
    params.push_back(inputValueParam);

    auto *const stringTypeAnnotation = MakeTypeReference(context_, STRING_REFERENCE_TYPE);
    auto *const inputNameParam = MakeFunctionParam(context_, PARAM_NAME, stringTypeAnnotation);
    params.push_back(inputNameParam);

    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());

    auto *body = AllocNode<ir::BlockStatement>(Allocator(), std::move(statements));

    auto scriptFlags = ir::ScriptFunctionFlags::CONSTRUCTOR;
    scriptFlags |= enumClass->HasAnyModifier(ir::ModifierFlags::DECLARE) ? ir::ScriptFunctionFlags::EXTERNAL
                                                                         : ir::ScriptFunctionFlags::NONE;

    auto *func = AllocNode<ir::ScriptFunction>(
        Allocator(),
        ir::ScriptFunction::ScriptFunctionData {
            body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
            scriptFlags,                                                    // CC-OFF(G.FMT.02) project code style
            ir::ModifierFlags::CONSTRUCTOR | ir::ModifierFlags::PRIVATE});  // CC-OFF(G.FMT.02) project code style

    func->SetIdent(AllocNode<ir::Identifier>("constructor", Allocator()));

    if (enumClass->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        // NOTE: In aliveAnalyzer call to super is processed and leads to error. Need to invetigate it
        return func;
    }

    ArenaVector<ir::Expression *> callArguments(Allocator()->Adapter());
    auto *callee = AllocNode<ir::SuperExpression>();
    callArguments.push_back(MakeParamRefIdent(context_, inputNameParam));
    callArguments.push_back(MakeParamRefIdent(context_, inputOrdinalParam));
    auto *superConstructorCall = AllocNode<ir::CallExpression>(callee, std::move(callArguments), nullptr, false);
    auto *superCallStatement = AllocNode<ir::ExpressionStatement>(superConstructorCall);
    superCallStatement->SetParent(body);
    body->AddStatement(superCallStatement);

    auto *leftHandSide = AllocNode<ir::MemberExpression>(Allocator()->New<ir::ThisExpression>(),
                                                         Allocator()->New<ir::Identifier>(PARAM_VALUE, Allocator()),
                                                         ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    auto *rightHandSide = MakeParamRefIdent(context_, inputValueParam);
    auto *initializer =
        AllocNode<ir::AssignmentExpression>(leftHandSide, rightHandSide, lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    auto initStatement = AllocNode<ir::ExpressionStatement>(initializer);
    initStatement->SetParent(body);
    body->AddStatement(initStatement);

    return func;
}

void EnumLoweringPhase::CreateCtorForEnumClass(ir::ClassDefinition *const enumClass, ir::TypeNode *enumType)
{
    auto *func = CreateFunctionForCtorOfEnumClass(enumClass, enumType);
    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);

    auto *const identClone = func->Id()->Clone(Allocator(), nullptr);
    auto *const methodDef = AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::CONSTRUCTOR, identClone, funcExpr,
                                                            ir::ModifierFlags::PRIVATE, Allocator(), false);
    methodDef->SetParent(enumClass);
    enumClass->EmplaceBody(methodDef);
}

void EnumLoweringPhase::ProcessEnumClassDeclaration(ir::TSEnumDeclaration *const enumDecl,
                                                    const DeclarationFlags &flags, ir::ClassDeclaration *enumClassDecl)
{
    varbinder::Variable *var = nullptr;
    auto *ident = enumClassDecl->Definition()->Ident();
    if (flags.isLocal) {
        auto *scope = NearestScope(enumDecl->Parent());
        ES2PANDA_ASSERT(scope);
        auto localCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, scope);
        ES2PANDA_ASSERT(scope);
        scope->EraseBinding(ident->Name());
        ScopesInitPhase::RunExternalNode(enumClassDecl, varbinder_);
        var = varbinder_->GetScope()->FindLocal(ident->Name(), varbinder::ResolveBindingOptions::ALL);
    } else if (flags.isTopLevel) {
        auto *scope = program_->GlobalClassScope();
        ES2PANDA_ASSERT(scope);
        auto localCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, scope);
        ES2PANDA_ASSERT(scope);
        scope->StaticDeclScope()->EraseBinding(ident->Name());
        ScopesInitPhase::RunExternalNode(enumClassDecl, varbinder_);
        var = varbinder_->GetScope()->FindLocal(ident->Name(), varbinder::ResolveBindingOptions::ALL);
        if (var != nullptr) {
            program_->GlobalScope()->InsertBinding(ident->Name(), var);
        }
    } else if (flags.isNamespace) {
        auto *scope = enumDecl->Parent()->Scope();
        auto localCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, scope);
        scope->AsClassScope()->StaticDeclScope()->EraseBinding(ident->Name());
        ScopesInitPhase::RunExternalNode(enumClassDecl, varbinder_);
        var = varbinder_->GetScope()->FindLocal(ident->Name(), varbinder::ResolveBindingOptions::DECLARATION);
    } else {
        ES2PANDA_UNREACHABLE();
    }
    if (var != nullptr) {
        // Although it enum was transformed to class, it should still be regarded as enum.
        var->RemoveFlag(varbinder::VariableFlags::CLASS);
        var->AddFlag(varbinder::VariableFlags::ENUM_LITERAL);
    }
}

template <EnumLoweringPhase::EnumType TYPE>
ir::ClassDeclaration *EnumLoweringPhase::CreateEnumClass(ir::TSEnumDeclaration *const enumDecl,
                                                         const DeclarationFlags flags)
{
    auto *const enumClassDecl = CreateClass(enumDecl, flags, TYPE);
    auto *const enumClass = enumClassDecl->Definition();

    CreateEnumItemFields(enumDecl, enumClass);
    auto *const items = AllocNode<ir::Identifier>(ITEMS_ARRAY_NAME, Allocator());
    auto *const arrayType =
        AllocNode<ir::TSArrayType>(MakeTypeReference(context_, enumClass->Ident()->Name()), Allocator());
    auto *directory = AllocNode<ir::ClassProperty>(
        items, CreateEnumItemsArray(enumDecl, enumClass), arrayType,
        ir::ModifierFlags::STATIC | ir::ModifierFlags::PRIVATE | ir::ModifierFlags::READONLY, Allocator(), false);
    directory->SetParent(enumClass);
    enumClass->EmplaceBody(directory);

    CreatePayloadMethod(enumDecl, enumClass, CreateType(TYPE, enumDecl, enumClass));
    CreateLookupMethod(enumDecl, enumClass, items, checker::EnumType::VALUE_OF_METHOD_NAME,
                       MakeFunctionParam(context_, PARAM_NAME, MakeTypeReference(context_, STRING_REFERENCE_TYPE)));
    CreateLookupMethod(enumDecl, enumClass, items, checker::EnumType::FROM_VALUE_METHOD_NAME,
                       MakeFunctionParam(context_, PARAM_VALUE, CreateType(TYPE, enumDecl, enumClass)));
    CreateEnumValuesMethod(enumDecl, enumClass);
    CreateEnumDollarGetMethod(enumDecl, enumClass);

    SetDefaultPositionInUnfilledClassNodes(enumClassDecl, enumDecl);

    enumClassDecl->SetParent(enumDecl->Parent());
    ProcessEnumClassDeclaration(enumDecl, flags, enumClassDecl);

    return enumClassDecl;
}

static EnumLoweringPhase::DeclarationFlags GetDeclFlags(ir::TSEnumDeclaration *const enumDecl)
{
    return {enumDecl->Parent() != nullptr && enumDecl->Parent()->IsModule() &&
                enumDecl->Parent()->AsModule()->IsScript(),
            enumDecl->Parent() != nullptr && enumDecl->Parent()->IsBlockStatement(),
            enumDecl->Parent() != nullptr && enumDecl->Parent()->IsClassDefinition() &&
                enumDecl->Parent()->AsClassDefinition()->IsNamespaceTransformed()};
}

ir::ClassDeclaration *EnumLoweringPhase::CreateEnumClassByPrimitiveType(ir::TSEnumDeclaration *const enumDecl,
                                                                        const DeclarationFlags &flags,
                                                                        bool &hasLoggedError,
                                                                        ir::TypeNode *typeAnnotation)
{
    ir::PrimitiveKind primitiveType = typeAnnotation->AsPrimitiveType()->GetPrimitiveType();
    if ((primitiveType == ir::PrimitiveKind::BYTE) &&
        CheckEnumMemberType<EnumType::BYTE>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::BYTE>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::SHORT) &&
        CheckEnumMemberType<EnumType::SHORT>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::SHORT>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::FLOAT) &&
        CheckEnumMemberType<EnumType::FLOAT>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::FLOAT>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::LONG) &&
        CheckEnumMemberType<EnumType::LONG>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::LONG>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::INT) &&
        CheckEnumMemberType<EnumType::INT>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::INT>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::DOUBLE) &&
        CheckEnumMemberType<EnumType::DOUBLE>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::DOUBLE>(enumDecl, flags);
    }
    return nullptr;
}

void EnumLoweringPhase::CheckEnumInitializerConstraints(ir::TSEnumDeclaration *enumDecl)
{
    bool hasNonConstExplicitInitializer = false;

    for (auto *member : enumDecl->Members()) {
        auto *enumMember = member->AsTSEnumMember();
        auto *init = enumMember->Init();

        if (hasNonConstExplicitInitializer && enumMember->IsGenerated()) {
            LogError(diagnostic::ENUM_IMPLICIT_AFTER_NON_CONST_INIT, {}, enumMember->Start());
            continue;
        }

        if (!enumMember->IsGenerated() && init != nullptr && !init->IsLiteral()) {
            hasNonConstExplicitInitializer = true;
        }
    }
}

ir::AstNode *EnumLoweringPhase::TransformAnnotedEnumChildrenRecursively(ir::AstNode *&ast)
{
    auto *enumDecl = ast->AsTSEnumDeclaration();
    // Always validate enum member initialization constraints even if enum is not lowered.
    CheckEnumInitializerConstraints(enumDecl);

    auto const flags = GetDeclFlags(enumDecl);
    if (!flags.IsValid() || enumDecl->Members().empty()) {
        return ast;
    }

    bool hasLoggedError = false;
    auto *const itemInit = enumDecl->Members().front()->AsTSEnumMember()->Init();
    auto *const typeAnnotation = enumDecl->TypeAnnotation();

    auto isStringEnum = typeAnnotation->IsTypeReference() &&
                        (typeAnnotation->AsTypeReference()->BaseName()->Name() == STRING_REFERENCE_TYPE ||
                         typeAnnotation->AsTypeReference()->BaseName()->Name() == STRING_TYPE);

    auto isNumberEnum =
        typeAnnotation->IsTypeReference() && typeAnnotation->AsTypeReference()->BaseName()->Name() == NUMBER_TYPE;
    if (!typeAnnotation->IsPrimitiveType() && !isStringEnum && !isNumberEnum) {
        // # 5524 This will be removed when type aliases are supported.
        LogError(diagnostic::UNSUPPORTED_ENUM_TYPE, {}, itemInit->Start());
        return ast;
    }

    if (isStringEnum) {
        if (!CheckEnumMemberType<EnumLoweringPhase::EnumType::STRING>(enumDecl->Members(), hasLoggedError, true)) {
            return ast;
        }
        return CreateEnumClass<EnumType::STRING>(enumDecl, flags);
    }

    if (isNumberEnum &&
        CheckEnumMemberType<EnumLoweringPhase::EnumType::DOUBLE>(enumDecl->Members(), hasLoggedError, true)) {
        return CreateEnumClass<EnumType::DOUBLE>(enumDecl, flags);
    }

    auto *const enumClassDecl = CreateEnumClassByPrimitiveType(enumDecl, flags, hasLoggedError, typeAnnotation);
    if (enumClassDecl != nullptr) {
        return enumClassDecl;
    }

    if (!hasLoggedError) {
        LogError(diagnostic::UNSUPPORTED_ENUM_TYPE, {}, itemInit->Start());
    }

    return ast;
}

ir::AstNode *EnumLoweringPhase::TransformEnumChildrenRecursively(ir::AstNode *&ast)
{
    auto *enumDecl = ast->AsTSEnumDeclaration();
    // Always validate enum member initialization constraints even if enum is not lowered.
    CheckEnumInitializerConstraints(enumDecl);

    auto const flags = GetDeclFlags(enumDecl);
    if (!flags.IsValid()) {
        return ast;
    }

    if (enumDecl->Members().empty()) {
        return CreateEnumClass<EnumType::INT>(enumDecl, flags);
    }

    bool hasLoggedError = false;
    bool hasLongLiteral = false;
    auto explicitTypeWitness = std::find_if(enumDecl->Members().begin(), enumDecl->Members().end(), [](auto *member) {
        auto *init = member->AsTSEnumMember()->Init();
        return init->IsNumberLiteral() || init->IsStringLiteral();
    });
    auto *const itemInit =
        (explicitTypeWitness == enumDecl->Members().end() ? enumDecl->Members().front() : *explicitTypeWitness)
            ->AsTSEnumMember()
            ->Init();
    if (itemInit->IsNumberLiteral()) {
        if (((itemInit->AsNumberLiteral()->Number().IsInteger() || itemInit->AsNumberLiteral()->Number().IsLong()) &&
             CheckEnumMemberType<EnumType::INT>(enumDecl->Members(), hasLoggedError, false, &hasLongLiteral))) {
            auto res = hasLongLiteral ? CreateEnumClass<EnumType::LONG>(enumDecl, flags)
                                      : CreateEnumClass<EnumType::INT>(enumDecl, flags);
            return res;
        }
    } else if (itemInit->IsStringLiteral() &&
               CheckEnumMemberType<EnumType::STRING>(enumDecl->Members(), hasLoggedError, false)) {
        return CreateEnumClass<EnumType::STRING>(enumDecl, flags);
    }

    if (!hasLoggedError) {
        LogError(diagnostic::ERROR_ARKTS_NO_ENUM_MIXED_TYPES, {}, itemInit->Start());
    }

    return ast;
}

bool EnumLoweringPhase::PerformForProgram(parser::Program *program)
{
    program_ = program;

    program->Ast()->TransformChildrenRecursively([this](ir::AstNode *ast) -> ir::AstNode * {
        if (ast->IsTSEnumDeclaration()) {
            ir::TSEnumDeclaration *enumDecl = ast->AsTSEnumDeclaration();

            if (enumDecl->TypeAnnotation() != nullptr) {
                enumDecl->TypeAnnotation()->SetParent(ast->AsTSEnumDeclaration());
                return TransformAnnotedEnumChildrenRecursively(ast);
            }

            return TransformEnumChildrenRecursively(ast);
        }
        return ast;
    });

    return true;
}

ir::ArrayExpression *EnumLoweringPhase::CreateEnumItemsArray(const ir::TSEnumDeclaration *enumDecl,
                                                             ir::ClassDefinition *enumClass)
{
    ArenaVector<ir::Expression *> elements(Allocator()->Adapter());
    elements.reserve(enumDecl->Members().size());
    for (auto *member : enumDecl->Members()) {
        auto *owner = enumClass->Ident()->Clone(Allocator(), nullptr);
        auto *key = member->AsTSEnumMember()->Key()->AsIdentifier()->Clone(Allocator(), nullptr);
        elements.push_back(
            AllocNode<ir::MemberExpression>(owner, key, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false));
    }
    return AllocNode<ir::ArrayExpression>(std::move(elements), Allocator());
}

namespace {

static ir::MemberExpression *CreateStaticAccessMemberExpression(public_lib::Context *ctx,
                                                                ir::Identifier *const enumClassIdentifier,
                                                                ir::Identifier *const arrayIdentifier)
{
    auto *const enumClassIdentifierClone = enumClassIdentifier->Clone(ctx->Allocator(), nullptr);
    auto *const arrayIdentifierClone = arrayIdentifier->Clone(ctx->Allocator(), nullptr);

    return ctx->AllocNode<ir::MemberExpression>(enumClassIdentifierClone, arrayIdentifierClone,
                                                ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
}

static ir::ThrowStatement *CreateThrowStatement(public_lib::Context *ctx, ir::ParameterExpression *const parameter,
                                                const util::UString &messageString, std::string_view errorType)
{
    auto *const paramRefIdent = MakeParamRefIdent(ctx, parameter);
    auto *const message = ctx->AllocNode<ir::StringLiteral>(messageString.View());
    auto *const newExprArg =
        ctx->AllocNode<ir::BinaryExpression>(message, paramRefIdent, lexer::TokenType::PUNCTUATOR_PLUS);

    paramRefIdent->SetParent(newExprArg);
    ArenaVector<ir::Expression *> newExprArgs(ctx->Allocator()->Adapter());
    newExprArgs.push_back(newExprArg);

    auto *const exceptionReference = MakeTypeReference(ctx, errorType);
    auto *const newExpr = ctx->AllocNode<ir::NewClassInstanceExpression>(exceptionReference, std::move(newExprArgs));
    return ctx->AllocNode<ir::ThrowStatement>(newExpr);
}

static ir::CallExpression *CreateCallInstanceMethod(public_lib::Context *ctx, std::string_view methodName,
                                                    ir::Expression *thisArg)
{
    auto methodId = ctx->AllocNode<ir::Identifier>(methodName, ctx->Allocator());
    auto callee = ctx->AllocNode<ir::MemberExpression>(thisArg, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                       false, false);

    ArenaVector<ir::Expression *> callArguments({}, ctx->Allocator()->Adapter());
    return ctx->AllocNode<ir::CallExpression>(callee, std::move(callArguments), nullptr, false);
}

}  // namespace

namespace {

static ir::VariableDeclaration *CreateForLoopInitVariableDeclaration(public_lib::Context *ctx,
                                                                     ir::Identifier *const enumClassIdentifier,
                                                                     ir::Identifier *const namesArrayIdentifier,
                                                                     ir::Identifier *const loopIdentifier)
{
    static_assert(EnumLoweringPhase::ORDINAL_TYPE == ir::PrimitiveKind::INT);
    auto *const lengthIdent = ctx->AllocNode<ir::Identifier>("length", ctx->Allocator());
    auto *const propertyAccessExpr = CreateStaticAccessMemberExpression(ctx, enumClassIdentifier, namesArrayIdentifier);
    auto *const arrayLengthExpr = ctx->AllocNode<ir::MemberExpression>(
        propertyAccessExpr, lengthIdent, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    auto *const oneLiteral = ctx->AllocNode<ir::NumberLiteral>(lexer::Number((int32_t)1));
    auto *const init =
        ctx->AllocNode<ir::BinaryExpression>(arrayLengthExpr, oneLiteral, lexer::TokenType::PUNCTUATOR_MINUS);
    auto *const decl = ctx->AllocNode<ir::VariableDeclarator>(ir::VariableDeclaratorFlag::LET, loopIdentifier, init);

    ES2PANDA_ASSERT(loopIdentifier);
    loopIdentifier->SetParent(decl);
    ArenaVector<ir::VariableDeclarator *> decls(ctx->Allocator()->Adapter());
    decls.push_back(decl);
    auto *const declaration = ctx->AllocNode<ir::VariableDeclaration>(
        ir::VariableDeclaration::VariableDeclarationKind::LET, ctx->Allocator(), std::move(decls));
    ES2PANDA_ASSERT(decl);
    decl->SetParent(declaration);
    return declaration;
}

static ir::BinaryExpression *CreateForLoopTest(public_lib::Context *ctx, ir::Identifier *const loopIdentifier)
{
    auto *const zeroLiteral = ctx->AllocNode<ir::NumberLiteral>(lexer::Number((int32_t)0));

    auto *const forLoopIdentClone = loopIdentifier->Clone(ctx->Allocator(), nullptr);
    auto *const binaryExpr = ctx->AllocNode<ir::BinaryExpression>(forLoopIdentClone, zeroLiteral,
                                                                  lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL);

    return binaryExpr;
}

static ir::UpdateExpression *CreateForLoopUpdate(public_lib::Context *ctx, ir::Identifier *const loopIdentifier)
{
    auto *const forLoopIdentClone = loopIdentifier->Clone(ctx->Allocator(), nullptr);
    auto *const incrementExpr =
        ctx->AllocNode<ir::UpdateExpression>(forLoopIdentClone, lexer::TokenType::PUNCTUATOR_MINUS_MINUS, true);
    return incrementExpr;
}

static ir::ForUpdateStatement *CreateForLoop(public_lib::Context *ctx, ir::ClassDefinition *const enumClass,
                                             ir::Identifier *const itemsArrayIdent, std::string_view methodName,
                                             ir::ParameterExpression *inputIdent)
{
    auto *const forLoopIIdent = ctx->AllocNode<ir::Identifier>(EnumLoweringPhase::IDENTIFIER_I, ctx->Allocator());
    auto *const forLoopInitVarDecl =
        CreateForLoopInitVariableDeclaration(ctx, enumClass->Ident(), itemsArrayIdent, forLoopIIdent);
    auto *const forLoopTest = CreateForLoopTest(ctx, forLoopIIdent);
    auto *const forLoopUpdate = CreateForLoopUpdate(ctx, forLoopIIdent);
    auto *const forLoopIdentCloneForCond = forLoopIIdent->Clone(ctx->Allocator(), nullptr);
    auto *const itemsArrayStaticAccessForCond =
        CreateStaticAccessMemberExpression(ctx, enumClass->Ident(), itemsArrayIdent);
    auto *const itemsArrayElementForCond = ctx->AllocNode<ir::MemberExpression>(
        itemsArrayStaticAccessForCond, forLoopIdentCloneForCond, ir::MemberExpressionKind::ELEMENT_ACCESS, true, false);
    auto getter = methodName == checker::EnumType::VALUE_OF_METHOD_NAME ? checker::EnumType::GET_NAME_METHOD_NAME
                                                                        : checker::EnumType::VALUE_OF_METHOD_NAME;
    auto *value = CreateCallInstanceMethod(ctx, getter, itemsArrayElementForCond);
    auto *condExpr = ctx->AllocNode<ir::BinaryExpression>(value, MakeParamRefIdent(ctx, inputIdent),
                                                          lexer::TokenType::PUNCTUATOR_EQUAL);
    auto *const forLoopIdentCloneForReturn = forLoopIIdent->Clone(ctx->Allocator(), nullptr);
    auto *const itemsArrayStaticAccessForReturn =
        CreateStaticAccessMemberExpression(ctx, enumClass->Ident(), itemsArrayIdent);
    auto *const itemsArrayElementForReturn =
        ctx->AllocNode<ir::MemberExpression>(itemsArrayStaticAccessForReturn, forLoopIdentCloneForReturn,
                                             ir::MemberExpressionKind::ELEMENT_ACCESS, true, false);
    auto *const returnStmt = ctx->AllocNode<ir::ReturnStatement>(itemsArrayElementForReturn);
    auto *const ifStmt = ctx->AllocNode<ir::IfStatement>(condExpr, returnStmt, nullptr);
    auto *const forLoop =
        ctx->AllocNode<ir::ForUpdateStatement>(forLoopInitVarDecl, forLoopTest, forLoopUpdate, ifStmt);
    return forLoop;
}

}  // namespace

void EnumLoweringPhase::CreateLookupMethod(ir::TSEnumDeclaration *enumDecl, ir::ClassDefinition *enumClass,
                                           ir::Identifier *items, std::string_view method,
                                           ir::ParameterExpression *input)
{
    bool byName = method == checker::EnumType::VALUE_OF_METHOD_NAME;
    util::UString message(util::StringView(byName ? "No enum constant " : "No enum "), Allocator());
    message.Append(enumClass->Ident()->Name());
    message.Append(byName ? "." : " with value ");

    ArenaVector<ir::Statement *> body(Allocator()->Adapter());
    body.push_back(CreateForLoop(context_, enumClass, items, method, input));
    body.push_back(CreateThrowStatement(context_, input, message, byName ? "IllegalArgumentError" : "Error"));
    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    params.push_back(input);
    auto *function =
        MakeFunction({std::move(params), std::move(body), MakeTypeReference(context_, enumClass->Ident()->Name()),
                      enumDecl, ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC});
    auto *id = AllocNode<ir::Identifier>(method, Allocator());
    function->SetIdent(id);
    MakeMethodDef(context_, enumClass, id, function);
}

void EnumLoweringPhase::CreateEnumValuesMethod(const ir::TSEnumDeclaration *enumDecl, ir::ClassDefinition *enumClass)
{
    auto *const returnStmt = AllocNode<ir::ReturnStatement>(CreateEnumItemsArray(enumDecl, enumClass));
    ArenaVector<ir::Statement *> body(Allocator()->Adapter());
    body.push_back(returnStmt);

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    auto *const enumArrayTypeAnnotation =
        AllocNode<ir::TSArrayType>(MakeTypeReference(context_, enumClass->Ident()->Name()), Allocator());

    auto *const function = MakeFunction({std::move(params), std::move(body), enumArrayTypeAnnotation, enumDecl,
                                         ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC});
    auto *const functionIdent = AllocNode<ir::Identifier>(checker::EnumType::VALUES_METHOD_NAME, Allocator());
    function->SetIdent(functionIdent);

    MakeMethodDef(context_, enumClass, functionIdent, function);
}

void EnumLoweringPhase::CreatePayloadMethod(const ir::TSEnumDeclaration *enumDecl, ir::ClassDefinition *enumClass,
                                            ir::TypeNode *type)
{
    auto *value = AllocNode<ir::MemberExpression>(AllocNode<ir::ThisExpression>(),
                                                  AllocNode<ir::Identifier>(PARAM_VALUE, Allocator()),
                                                  ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    ArenaVector<ir::Statement *> body(Allocator()->Adapter());
    body.push_back(AllocNode<ir::ReturnStatement>(value));
    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    auto *function = MakeFunction({std::move(params), std::move(body), type, enumDecl, ir::ModifierFlags::PUBLIC});
    auto *functionIdent = AllocNode<ir::Identifier>(checker::EnumType::VALUE_OF_METHOD_NAME, Allocator());
    function->SetIdent(functionIdent);

    MakeMethodDef(context_, enumClass, functionIdent, function);
}

void EnumLoweringPhase::CreateEnumDollarGetMethod(ir::TSEnumDeclaration const *const enumDecl,
                                                  ir::ClassDefinition *const enumClass)
{
    auto *const inputTypeAnnotation = MakeTypeReference(context_, enumClass->Ident()->Name());
    auto *const inputNameIdent = MakeFunctionParam(context_, "e", inputTypeAnnotation);
    auto *const paramRefIdent = MakeParamRefIdent(context_, inputNameIdent);
    auto *const callExpr = CreateCallInstanceMethod(context_, checker::EnumType::GET_NAME_METHOD_NAME, paramRefIdent);
    auto *const returnStmt = AllocNode<ir::ReturnStatement>(callExpr);
    ArenaVector<ir::Statement *> body(Allocator()->Adapter());
    body.push_back(returnStmt);

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    params.push_back(inputNameIdent);
    auto *const stringTypeAnnotation = MakeTypeReference(context_, STRING_REFERENCE_TYPE);
    auto *const function = MakeFunction({std::move(params), std::move(body), stringTypeAnnotation, enumDecl,
                                         ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC});
    auto *const functionIdent = AllocNode<ir::Identifier>(checker::EnumType::DOLLAR_GET_METHOD_NAME, Allocator());
    function->SetIdent(functionIdent);

    MakeMethodDef(context_, enumClass, functionIdent, function);
}

void EnumLoweringPhase::SetDefaultPositionInUnfilledClassNodes(const ir::ClassDeclaration *enumClassDecl,
                                                               ir::TSEnumDeclaration const *const enumDecl)
{
    // Range of "default" value is one point, because that code is not exist in initial source code
    // but createad by enum at this point
    const auto &defautlRange = lexer::SourceRange(enumDecl->Range().start, enumDecl->Range().start);
    enumClassDecl->IterateRecursively([&defautlRange, enumDecl](ir::AstNode *ast) -> void {
        // Keep enum class definition range aligned with original enum declaration.
        if (ast->IsClassDefinition()) {
            ast->SetRange(enumDecl->Range());
            return;
        }
        // If SourcePostion is not set before, we set "default" which point to start of enum
        if (ast->Range().start.Program() == nullptr) {
            ast->SetRange(defautlRange);
        }
    });
}

ArenaAllocator *EnumLoweringPhase::Allocator()
{
    return context_->Allocator();
}

template <typename T, typename... Args>
T *EnumLoweringPhase::AllocNode(Args &&...args)
{
    return context_->AllocNode<T>(std::forward<Args>(args)...);
}

}  // namespace ark::es2panda::compiler
