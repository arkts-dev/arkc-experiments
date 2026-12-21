/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"
#include "ir/base/classDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <utility>

namespace ark::es2panda::compiler {

static tir::Value const *BuildValue(public_lib::Context *context, varbinder::FunctionScope *scope,
                                    ir::Expression const *expr, checker::Type const *expected);

static tir::Value const *ReadThis(public_lib::Context *context, varbinder::FunctionScope *scope, ir::AstNode const *origin)
{
    auto const &parameters = scope->ParamScope()->Params();
    if (parameters.empty() || parameters.front()->Name() != varbinder::Binder::MANDATORY_PARAM_THIS) {
        return nullptr;
    }
    return context->Allocator()->New<tir::Value>(tir::Value {origin, parameters.front()});
}

static tir::Value const *BuildLiteral(public_lib::Context *context, ir::Expression const *expr)
{
    auto *type = expr->TsType();
    auto make = [&](tir::Constant constant) {
        return context->Allocator()->New<tir::Value>(tir::Value {expr, constant});
    };
    if (expr->IsNumberLiteral()) {
        return make(tir::Constant::Number(type, expr->AsNumberLiteral()->Number()));
    }
    if (expr->IsBooleanLiteral()) {
        return make({type, expr->AsBooleanLiteral()->Value()});
    }
    if (expr->IsCharLiteral()) {
        return make({type, expr->AsCharLiteral()->Char()});
    }
    if (expr->IsStringLiteral()) {
        return make({type, expr->AsStringLiteral()->Str()});
    }
    if (expr->IsNullLiteral() || expr->IsUndefinedLiteral()) {
        return make({type, std::monostate {}});
    }
    return nullptr;
}

static tir::Value const *BuildCall(public_lib::Context *context, varbinder::FunctionScope *scope,
                                   ir::CallExpression const *call)
{
    auto *target = call->Signature();
    auto *callee = call->Callee();
    auto const supplied = call->Arguments().size();
    if (target == nullptr || !target->HasFunction() || callee->TsType() == nullptr ||
        !callee->TsType()->IsMethodType() || target->HasRestParameter() ||
        supplied < target->MinArgCount() || supplied > target->ArgCount() ||
        !context->GetChecker()->Relation()->IsIdenticalTo(call->TsType(), target->ReturnType())) {
        return nullptr;
    }
    if (!callee->IsIdentifier()) {
        // A union member can have several selected targets. It still needs
        // dispatch lowering, even if they happen to have identical signatures.
        if (!callee->IsMemberExpression() || callee->AsMemberExpression()->IsComputed() ||
            !callee->AsMemberExpression()->GetComponentTypeMemberAccessors().empty() ||
            target->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
            return nullptr;
        }
    }
    auto source = tir::SourceCall::From(call);
    auto *allocator = context->Allocator();
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    if (source.site.HasReceiver()) {
        auto *object = source.receiver;
        auto *receiver = object == nullptr || object->IsSuperExpression()
                             ? ReadThis(context, scope, callee)
                             : BuildValue(context, scope, object, source.receiverType);
        if (receiver == nullptr) {
            return nullptr;
        }
        inputs.push_back(receiver);
        if (auto *entry = tir::PrimitiveEntry(context->GetChecker(), call)) {
            source.site = {tir::CallSite::Kind::STATIC, call, call->TsType(), entry};
        }
    }
    for (size_t i = 0; i < supplied; ++i) {
        auto *input = BuildValue(context, scope, call->Arguments()[i], source.site.ParameterAt(i).type);
        if (input == nullptr) {
            return nullptr;
        }
        inputs.push_back(input);
    }
    return allocator->New<tir::Value>(tir::Value {call, tir::Call {source.site, std::move(inputs)}});
}

static tir::Value const *BuildValue(public_lib::Context *context, varbinder::FunctionScope *scope,
                                    ir::Expression const *expr, checker::Type const *expected)
{
    if (expr == nullptr || expr->TsType() == nullptr ||
        (!expr->IsIdentifier() && !expr->IsCallExpression() && !expr->IsThisExpression() && !expr->IsLiteral())) {
        return nullptr;
    }
    auto *relation = context->GetChecker()->Relation();
    if (!relation->IsSubtypeOf(expr->TsType(), expected)) {
        // Numeric promotions and enum conversions still require their source lowering.
        return nullptr;
    }
    if (expr->IsLiteral()) {
        return BuildLiteral(context, expr);
    }
    if (expr->IsCallExpression()) {
        return BuildCall(context, scope, expr->AsCallExpression());
    }
    if (expr->IsThisExpression()) {
        return ReadThis(context, scope, expr);
    }
    auto *variable = expr->Variable();
    // Fields and imported constants can also be represented by LocalVariable.
    if (variable == nullptr || !variable->IsLocalVariable() || variable->LexicalBound() ||
        (variable->GetScope() != scope && variable->GetScope() != scope->ParamScope()) ||
        !relation->IsIdenticalTo(variable->TsType(), expr->TsType())) {
        return nullptr;
    }
    return context->Allocator()->New<tir::Value>(tir::Value {expr, variable->AsLocalVariable()});
}

// Convert only complete bodies before any lowering can rewrite their operands.
// A body with unsupported operations stays with the AST pipeline as a whole.
static void BuildBody(public_lib::Context *context, ir::ScriptFunction *function)
{
    auto *block = function->Body();
    if (block == nullptr || !block->IsBlockStatement() || function->IsConstructor() || function->IsStaticBlock() ||
        function->IsArrow() || function->IsDeclaredAsync() || function->Signature() == nullptr ||
        !context->ShouldEmit(function)) {
        return;
    }
    auto *owner = function->Signature()->Owner()->GetDeclNode();
    if (!owner->IsClassDefinition() || owner->AsClassDefinition()->IsLocal()) {
        return;
    }
    auto const &source = block->AsBlockStatement()->Statements();
    auto *resultType = function->Signature()->ReturnType();
    tir::Value const *result = nullptr;
    ArenaVector<tir::Statement> statements(context->Allocator()->Adapter());
    for (auto *statement : source) {
        if (statement->IsReturnStatement() && statement == source.back()) {
            if (auto *argument = statement->AsReturnStatement()->Argument()) {
                result = BuildValue(context, function->Scope(), argument, resultType);
                if (result == nullptr) {
                    return;
                }
            }
            break;
        }
        if (statement->IsExpressionStatement()) {
            auto *expr = statement->AsExpressionStatement()->GetExpression();
            auto *value = BuildValue(context, function->Scope(), expr, expr->TsType());
            if (value == nullptr) {
                return;
            }
            statements.push_back({value});
            continue;
        }
        if (!statement->IsVariableDeclaration()) {
            return;
        }
        for (auto *decl : statement->AsVariableDeclaration()->Declarators()) {
            if (!decl->Id()->IsIdentifier() || decl->Id()->Variable()->GetScope() != function->Scope()) {
                return;
            }
            auto *value = BuildValue(context, function->Scope(), decl->Init(), decl->Id()->Variable()->TsType());
            if (value == nullptr) {
                return;
            }
            statements.push_back({value, decl});
        }
    }
    if (result != nullptr || resultType->IsVoidType() || resultType->IsUndefinedType()) {
        tir::InstallBody(context, function, std::move(statements), result);
    }
}

bool BuildTypedBodies::Perform()
{
    auto *context = Context();
    for (auto *scope : context->parserProgram->Binder()->FunctionScopes()) {
        BuildBody(context, scope->Node()->AsScriptFunction());
    }
    return true;
}

}  // namespace ark::es2panda::compiler
