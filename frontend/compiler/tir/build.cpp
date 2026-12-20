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
#include "ir/statements/blockStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <utility>

namespace ark::es2panda::compiler {

static tir::Value const *BuildValue(public_lib::Context *context, varbinder::FunctionScope *scope,
                                    ir::Expression *expr, checker::Type const *expected)
{
    auto *relation = context->GetChecker()->Relation();
    if (expr == nullptr || (!expr->IsIdentifier() && !expr->IsCallExpression()) || expr->TsType() == nullptr ||
        !relation->IsSubtypeOf(expr->TsType(), expected)) {
        // Numeric promotions and enum conversions still require their source lowering.
        return nullptr;
    }
    auto *allocator = context->Allocator();
    if (expr->IsIdentifier()) {
        auto *variable = expr->Variable();
        // Fields and imported constants can also be represented by LocalVariable.
        if (variable == nullptr || !variable->IsLocalVariable() || variable->LexicalBound() ||
            (variable->GetScope() != scope && variable->GetScope() != scope->ParamScope()) ||
            !relation->IsIdenticalTo(variable->TsType(), expr->TsType())) {
            return nullptr;
        }
        return allocator->New<tir::Value>(tir::Value {expr, variable->AsLocalVariable()});
    }

    auto *call = expr->AsCallExpression();
    auto *target = call->Signature();
    if (target == nullptr || !target->HasFunction() || !target->HasSignatureFlag(checker::SignatureFlags::STATIC) ||
        !call->Callee()->IsIdentifier() || call->Callee()->TsType() == nullptr ||
        !call->Callee()->TsType()->IsMethodType() ||
        target->HasRestParameter() || call->Arguments().size() != target->ArgCount() ||
        !relation->IsIdenticalTo(call->TsType(), target->ReturnType())) {
        return nullptr;
    }
    auto site = tir::SourceCall::From(call).site;
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    for (auto *argument : call->Arguments()) {
        auto *input = BuildValue(context, scope, argument, site.ParameterAt(inputs.size()).type);
        if (input == nullptr) {
            return nullptr;
        }
        inputs.push_back(input);
    }
    return allocator->New<tir::Value>(tir::Value {expr, tir::Call {site, std::move(inputs)}});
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
    auto const &statements = block->AsBlockStatement()->Statements();
    if (statements.empty() || !statements.back()->IsReturnStatement()) {
        return;
    }

    ArenaVector<tir::Binding> bindings(context->Allocator()->Adapter());
    for (auto *statement : statements) {
        if (statement == statements.back()) {
            break;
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
            bindings.push_back({decl, value});
        }
    }
    auto *result = BuildValue(context, function->Scope(), statements.back()->AsReturnStatement()->Argument(),
                              function->Signature()->ReturnType());
    if (result != nullptr) {
        tir::InstallBody(context, function, std::move(bindings), result);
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
