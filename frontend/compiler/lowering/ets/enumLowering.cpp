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

#include <optional>

#include "checker/checker.h"
#include "checker/constantOperations.h"
#include "checker/types/ets/enumType.h"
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
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/token/number.h"
#include "util/es2pandaMacros.h"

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

static ir::TypeReference *EnumReference(public_lib::Context *ctx, const ir::ClassDefinition *owner)
{
    auto *ident = ctx->AllocNode<ir::Identifier>(owner->Ident()->Name(), ctx->Allocator());
    return ctx->AllocNode<ir::TypeReference>(ident, nullptr, ctx->Allocator());
}

static ir::TypeReference *EnumArrayType(public_lib::Context *ctx, const ir::ClassDefinition *owner)
{
    // Both the private lookup table and the public values() signature use FixedArray<E>.
    ir::TypeNode *element = EnumReference(ctx, owner);
    auto *args = ctx->AllocNode<ir::TSTypeParameterInstantiation>(ir::TypeArgumentView(&element, 1U));
    auto *name = ctx->AllocNode<ir::Identifier>(Signatures::FIXED_ARRAY_TYPE_NAME, ctx->Allocator());
    return ctx->AllocNode<ir::TypeReference>(name, args, ctx->Allocator());
}

static ir::TypeReference *PreludeType(public_lib::Context *ctx, util::StringView name)
{
    auto *ident = ctx->AllocNode<ir::Identifier>(name, ctx->Allocator(), ir::Identifier::Lookup::PRELUDE);
    return ctx->AllocNode<ir::TypeReference>(ident, nullptr, ctx->Allocator());
}

static ir::MethodDefinition *MakeMethodDef(public_lib::Context *ctx, ir::ClassDefinition *enumClass,
                                           ir::Identifier *const ident, ir::ScriptFunction *const function)
{
    auto *const functionExpr = ctx->AllocNode<ir::FunctionExpression>(function);
    auto *const identClone = ident->Clone(ctx->Allocator(), nullptr);

    auto *const methodDef = ctx->AllocNode<ir::MethodDefinition>(
        ir::MethodDefinitionKind::METHOD, identClone, functionExpr, function->Modifiers(), ctx->Allocator(), false);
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

template <EnumLoweringPhase::EnumType TYPE_NODE>
bool EnumLoweringPhase::CheckEnumMemberType(const ir::TSEnumDeclaration *decl, bool &hasLoggedError,
                                            bool *hasLongLiteral)
{
    constexpr bool requireExplicit = TYPE_NODE == STRING || TYPE_NODE == FLOAT || TYPE_NODE == DOUBLE;
    for (auto *node : decl->Members()) {
        auto *member = node->AsTSEnumMember();
        auto *init = member->Init();
        if (member->IsGenerated() && (requireExplicit || init == nullptr)) {
            LogError(requireExplicit ? diagnostic::MISSING_NON_INTEGER_ENUM_INITIALIZER
                                     : diagnostic::ENUM_MEMBER_TYPE_MISMATCH,
                     {}, member->Key()->End());
            hasLoggedError = true;
            continue;
        }
        auto value = init == nullptr ? std::nullopt : context_->GetChecker()->ConstantValue(init);
        if (!value) {
            continue;  // Binary metadata has no initializer. The constructor checks runtime values.
        }

        auto require = [&](bool typeCondition) {
            if (!typeCondition) {
                LogError(diagnostic::ENUM_MEMBER_TYPE_MISMATCH, {}, init->Start());
                hasLoggedError = true;
            }
            return typeCondition;
        };

        if constexpr (TYPE_NODE == STRING) {
            require(std::holds_alternative<util::StringView>(*value));
            continue;
        }

        if (!require(std::holds_alternative<lexer::Number>(*value))) {
            continue;
        }

        auto const &number = std::get<lexer::Number>(*value);
        if constexpr (TYPE_NODE == INT) {
            if (decl->TypeAnnotation() != nullptr) {
                require(number.CanGetValue<int32_t>());
            } else if (require(number.IsInteger()) && number.IsLong()) {
                ES2PANDA_ASSERT(hasLongLiteral != nullptr);
                *hasLongLiteral = true;
                if (member->IsGenerated() && number.GetLong() == std::numeric_limits<int64_t>::min()) {
                    LogError(diagnostic::UNREPRESENTABLE_NUMERIC_CONSTANT, {}, member->Start());
                    hasLoggedError = true;
                }
            }
        } else if constexpr (TYPE_NODE == LONG) {
            require(number.CanGetValue<int64_t>());
        } else if constexpr (TYPE_NODE == FLOAT) {
            require(number.IsFloat() || (number.IsInteger() && number.IntegerFitsFloating<float>()));
        } else if constexpr (TYPE_NODE == BYTE) {
            require(number.CanGetValue<int8_t>());
        } else if constexpr (TYPE_NODE == SHORT) {
            require(number.CanGetValue<int16_t>());
        } else {
            static_assert(TYPE_NODE == STRING || TYPE_NODE == DOUBLE);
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
    const bool ambient = enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
    auto flags = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC | ir::ModifierFlags::READONLY;
    if (ambient) {
        flags |= ir::ModifierFlags::DECLARE;
    }
    int32_t ordinal = 0;
    for (auto *entry : enumDecl->Members()) {
        auto *member = entry->AsTSEnumMember();
        auto *id = AllocNode<ir::Identifier>(member->Name(), Allocator());
        id->SetRange(member->Key()->Range());
        auto *type = EnumReference(context_, enumClass);
        ir::NewClassInstanceExpression *init = nullptr;
        if (!ambient) {
            ArenaVector<ir::Expression *> args(Allocator()->Adapter());
            args.push_back(AllocNode<ir::NumberLiteral>(lexer::Number(ordinal)));
            args.push_back(member->Init()->Clone(Allocator(), nullptr)->AsExpression());
            args.push_back(AllocNode<ir::StringLiteral>(member->Name()));
            init = AllocNode<ir::NewClassInstanceExpression>(type->Clone(Allocator(), nullptr), std::move(args));
            init->SetRange(member->Init()->Range());
        }
        ++ordinal;
        auto *field = AllocNode<ir::ClassProperty>(id, init, type, flags, Allocator(), false);
        field->SetRange(member->Range());
        field->SetOrigEnumMember(member);
        enumClass->EmplaceBody(field);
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
            return PreludeType(context_, STRING_REFERENCE_TYPE);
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

    auto *superClass = PreludeType(context_, BASE_CLASS_NAME);
    auto *classDef = AllocNode<ir::ClassDefinition>(
        Allocator(), ident,
        flags.isLocal ? baseClassDefinitionFlag | ir::ClassDefinitionModifiers::LOCAL : baseClassDefinitionFlag,
        enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE) ? ir::ModifierFlags::FINAL | ir::ModifierFlags::DECLARE
                                                             : ir::ModifierFlags::FINAL);
    if (enumDecl->HasAnnotations()) {
        classDef->SetAnnotations(std::move(enumDecl->AnnotationsForUpdate()));
    }
    classDef->SetSuper(superClass);
    auto *classDecl = AllocNode<ir::ClassDeclaration>(classDef, Allocator());

    if (ir::IsExported(enumDecl)) {
        classDecl->AddModifiers(ir::ModifierFlags::EXPORT);
        classDef->AddModifiers(ir::ModifierFlags::EXPORT);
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

    auto *const stringTypeAnnotation = PreludeType(context_, STRING_REFERENCE_TYPE);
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
                                                         ir::MemberExpressionKind::PROPERTY_ACCESS);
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
    if (!enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        auto *type = EnumArrayType(context_, enumClass);
        auto *directory = AllocNode<ir::ClassProperty>(
            items, CreateEnumItemsArray(enumDecl, enumClass), type,
            ir::ModifierFlags::STATIC | ir::ModifierFlags::PRIVATE | ir::ModifierFlags::READONLY, Allocator(), false);
        enumClass->EmplaceBody(directory);
    }

    CreatePayloadMethod(enumDecl, enumClass, CreateType(TYPE, enumDecl, enumClass));
    // Lookup bodies name their owner. Their private bindings must not shadow it.
    CreateLookupMethod(enumDecl, enumClass, items, checker::EnumType::VALUE_OF_METHOD_NAME,
                       MakeFunctionParam(context_, "#name", PreludeType(context_, STRING_REFERENCE_TYPE)));
    CreateLookupMethod(enumDecl, enumClass, items, checker::EnumType::FROM_VALUE_METHOD_NAME,
                       MakeFunctionParam(context_, "#value", CreateType(TYPE, enumDecl, enumClass)));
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
        CheckEnumMemberType<BYTE>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::BYTE>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::SHORT) &&
        CheckEnumMemberType<SHORT>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::SHORT>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::FLOAT) &&
        CheckEnumMemberType<FLOAT>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::FLOAT>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::LONG) &&
        CheckEnumMemberType<LONG>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::LONG>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::INT) &&
        CheckEnumMemberType<INT>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::INT>(enumDecl, flags);
    }
    if ((primitiveType == ir::PrimitiveKind::DOUBLE) &&
        CheckEnumMemberType<DOUBLE>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::DOUBLE>(enumDecl, flags);
    }
    return nullptr;
}

static std::optional<lexer::Number> ImplicitValue(const checker::Checker *checker, const ir::TSEnumMember *previous)
{
    if (previous == nullptr) {
        return lexer::Number(0);
    }
    auto number = previous->Init() == nullptr ? std::nullopt : checker->ConstantNumber(previous->Init());
    if (!number || number->ConversionError() || !number->IsInteger()) {
        return std::nullopt;
    }
    return checker::constant::Arithmetic(lexer::TokenType::PUNCTUATOR_PLUS, *number, lexer::Number(1));
}

ir::AstNode *EnumLoweringPhase::LowerEnum(ir::TSEnumDeclaration *decl)
{
    // Replacing a rejected declaration would erase the earlier binding.
    if (DE()->IsAnyError()) {
        auto *binding = decl->Key()->Variable();
        if (binding == nullptr || binding->Declaration()->Node() != decl) {
            return decl;
        }
    }
    auto *checker = context_->GetChecker();
    bool runtimeInitializer = false;
    bool invalid = false;
    const ir::TSEnumMember *previous = nullptr;
    for (auto *node : decl->Members()) {
        auto *member = node->AsTSEnumMember();
        if (member->IsGenerated()) {
            if (invalid) {
                continue;
            }
            if (runtimeInitializer) {
                LogError(diagnostic::IMPLICIT_ENUM_VALUE_AFTER_NON_CONSTANT, {}, member->Start());
                // Keep the constructor calls for checking the explicit initializers.
                // Never repeat a runtime expression to recover from this error.
                member->SetImplicitValue(AllocNode<ir::NumberLiteral>(lexer::Number(0)));
            } else if (auto value = ImplicitValue(checker, previous)) {
                member->SetImplicitValue(AllocNode<ir::NumberLiteral>(*value));
            }
        }
        if (auto *init = member->Init()) {
            invalid |= !checker->PrepareEnumValue(init, decl->TypeAnnotation());
            runtimeInitializer |= !checker->ConstantValue(init).has_value();
        }
        previous = member;
    }
    auto const flags = GetDeclFlags(decl);
    if (invalid || !flags.IsValid()) {
        return decl;
    }
    return decl->TypeAnnotation() != nullptr ? LowerAnnotatedEnum(decl, flags) : LowerInferredEnum(decl, flags);
}

ir::AstNode *EnumLoweringPhase::LowerAnnotatedEnum(ir::TSEnumDeclaration *enumDecl, const DeclarationFlags &flags)
{
    bool hasLoggedError = false;
    auto *const typeAnnotation = enumDecl->TypeAnnotation();

    auto isStringEnum = typeAnnotation->IsTypeReference() &&
                        (typeAnnotation->AsTypeReference()->BaseName()->Name() == STRING_REFERENCE_TYPE ||
                         typeAnnotation->AsTypeReference()->BaseName()->Name() == STRING_TYPE);

    auto isNumberEnum =
        typeAnnotation->IsTypeReference() && typeAnnotation->AsTypeReference()->BaseName()->Name() == NUMBER_TYPE;
    if (!typeAnnotation->IsPrimitiveType() && !isStringEnum && !isNumberEnum) {
        // # 5524 This will be removed when type aliases are supported.
        LogError(diagnostic::UNSUPPORTED_ENUM_TYPE, {}, typeAnnotation->Start());
        return enumDecl;
    }

    if (isStringEnum) {
        if (!CheckEnumMemberType<STRING>(enumDecl, hasLoggedError)) {
            return enumDecl;
        }
        return CreateEnumClass<EnumType::STRING>(enumDecl, flags);
    }

    if (isNumberEnum) {
        if (!CheckEnumMemberType<DOUBLE>(enumDecl, hasLoggedError)) {
            return enumDecl;
        }
        return CreateEnumClass<EnumType::DOUBLE>(enumDecl, flags);
    }

    auto *const enumClassDecl = CreateEnumClassByPrimitiveType(enumDecl, flags, hasLoggedError, typeAnnotation);
    if (enumClassDecl != nullptr) {
        return enumClassDecl;
    }

    if (!hasLoggedError) {
        LogError(diagnostic::UNSUPPORTED_ENUM_TYPE, {}, typeAnnotation->Start());
    }

    return enumDecl;
}

ir::AstNode *EnumLoweringPhase::LowerInferredEnum(ir::TSEnumDeclaration *enumDecl, const DeclarationFlags &flags)
{
    if (enumDecl->Members().empty()) {
        return CreateEnumClass<EnumType::INT>(enumDecl, flags);
    }

    bool hasLoggedError = false;
    bool hasLongLiteral = false;
    auto const &members = enumDecl->Members();
    auto *checker = context_->GetChecker();
    auto witness = std::find_if(members.begin(), members.end(), [checker, first = members.front()](auto *member) {
        if (member != first && member->AsTSEnumMember()->IsGenerated()) {
            return false;  // A recovery value after a runtime initializer cannot select the base.
        }
        auto *init = member->AsTSEnumMember()->Init();
        auto value = init == nullptr ? std::nullopt : checker->ConstantValue(init);
        return value && (std::holds_alternative<lexer::Number>(*value) ||
                         std::holds_alternative<util::StringView>(*value));
    });
    if (witness == members.end()) {
        auto *first = members.front()->AsTSEnumMember()->Init();
        LogError(diagnostic::ENUM_TYPE_INFERENCE_FAILED, {}, first != nullptr ? first->Start() : enumDecl->Start());
        return enumDecl;
    }
    auto *const itemInit = (*witness)->AsTSEnumMember()->Init();
    if (auto number = checker->ConstantNumber(itemInit)) {
        if (number->IsInteger() && CheckEnumMemberType<INT>(enumDecl, hasLoggedError, &hasLongLiteral)) {
            return hasLongLiteral ? CreateEnumClass<EnumType::LONG>(enumDecl, flags)
                                  : CreateEnumClass<EnumType::INT>(enumDecl, flags);
        }
    } else if (CheckEnumMemberType<STRING>(enumDecl, hasLoggedError)) {
        return CreateEnumClass<EnumType::STRING>(enumDecl, flags);
    }

    if (!hasLoggedError) {
        LogError(diagnostic::ENUM_MEMBER_TYPE_MISMATCH, {}, itemInit->Start());
    }

    return enumDecl;
}

void EnumLoweringPhase::LowerDeclarations(ir::AstNode *owner)
{
    owner->RewriteChildren([this](ir::AstNode *member) -> ir::AstNode * {
        if (member->IsTSEnumDeclaration()) {
            return LowerEnum(member->AsTSEnumDeclaration());
        }
        if (member->IsClassDeclaration()) {
            auto *definition = member->AsClassDeclaration()->Definition();
            if (definition->IsNamespaceTransformed()) {
                LowerDeclarations(definition);
            }
        }
        return member;
    });
}

bool EnumLoweringPhase::PerformForProgram(parser::Program *program)
{
    program_ = program;
    if (DE()->IsAnyError()) {
        // Recovery can retain an illegal local 'const enum' in a block.
        program->Ast()->TransformChildrenRecursivelyPostorder([this](ir::AstNode *node) {
            return node->IsTSEnumDeclaration() ? LowerEnum(node->AsTSEnumDeclaration()) : node;
        });
    } else {
        LowerDeclarations(program->Ast());
    }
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
        elements.push_back(AllocNode<ir::MemberExpression>(owner, key, ir::MemberExpressionKind::PROPERTY_ACCESS));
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
                                                ir::MemberExpressionKind::PROPERTY_ACCESS);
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

    auto *const exceptionReference = PreludeType(ctx, errorType);
    auto *const newExpr = ctx->AllocNode<ir::NewClassInstanceExpression>(exceptionReference, std::move(newExprArgs));
    return ctx->AllocNode<ir::ThrowStatement>(newExpr);
}

static ir::CallExpression *CreateCallInstanceMethod(public_lib::Context *ctx, std::string_view methodName,
                                                    ir::Expression *thisArg)
{
    auto methodId = ctx->AllocNode<ir::Identifier>(methodName, ctx->Allocator());
    auto callee = ctx->AllocNode<ir::MemberExpression>(thisArg, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS);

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
        propertyAccessExpr, lengthIdent, ir::MemberExpressionKind::PROPERTY_ACCESS);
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
    auto *const forLoopIIdent = ctx->AllocNode<ir::Identifier>("#index", ctx->Allocator());
    auto *const forLoopInitVarDecl =
        CreateForLoopInitVariableDeclaration(ctx, enumClass->Ident(), itemsArrayIdent, forLoopIIdent);
    auto *const forLoopTest = CreateForLoopTest(ctx, forLoopIIdent);
    auto *const forLoopUpdate = CreateForLoopUpdate(ctx, forLoopIIdent);
    auto *const forLoopIdentCloneForCond = forLoopIIdent->Clone(ctx->Allocator(), nullptr);
    auto *const itemsArrayStaticAccessForCond =
        CreateStaticAccessMemberExpression(ctx, enumClass->Ident(), itemsArrayIdent);
    auto *const itemsArrayElementForCond = ctx->AllocNode<ir::MemberExpression>(
        itemsArrayStaticAccessForCond, forLoopIdentCloneForCond, ir::MemberExpressionKind::ELEMENT_ACCESS);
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
                                             ir::MemberExpressionKind::ELEMENT_ACCESS);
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
    if (!enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        body.push_back(CreateForLoop(context_, enumClass, items, method, input));
        body.push_back(CreateThrowStatement(context_, input, message, byName ? "IllegalArgumentError" : "Error"));
    }
    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    params.push_back(input);
    auto *function =
        MakeFunction({std::move(params), std::move(body), EnumReference(context_, enumClass),
                      enumDecl, ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC});
    auto *id = AllocNode<ir::Identifier>(method, Allocator());
    function->SetIdent(id);
    MakeMethodDef(context_, enumClass, id, function);
}

void EnumLoweringPhase::CreateEnumValuesMethod(const ir::TSEnumDeclaration *enumDecl, ir::ClassDefinition *enumClass)
{
    ArenaVector<ir::Statement *> body(Allocator()->Adapter());
    if (!enumDecl->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        body.push_back(AllocNode<ir::ReturnStatement>(CreateEnumItemsArray(enumDecl, enumClass)));
    }

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    auto *const enumArrayTypeAnnotation = EnumArrayType(context_, enumClass);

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
                                                  ir::MemberExpressionKind::PROPERTY_ACCESS);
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
    auto *const inputTypeAnnotation = EnumReference(context_, enumClass);
    auto *const inputNameIdent = MakeFunctionParam(context_, "e", inputTypeAnnotation);
    auto *const paramRefIdent = MakeParamRefIdent(context_, inputNameIdent);
    auto *const callExpr = CreateCallInstanceMethod(context_, checker::EnumType::GET_NAME_METHOD_NAME, paramRefIdent);
    auto *const returnStmt = AllocNode<ir::ReturnStatement>(callExpr);
    ArenaVector<ir::Statement *> body(Allocator()->Adapter());
    body.push_back(returnStmt);

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    params.push_back(inputNameIdent);
    auto *const stringTypeAnnotation = PreludeType(context_, STRING_REFERENCE_TYPE);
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
