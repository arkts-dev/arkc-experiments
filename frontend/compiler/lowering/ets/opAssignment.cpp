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
#include "checker/types/ets/objectType.h"
#include "compiler/lowering/ets/opAssignment.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/value.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsNonNullExpression.h"

#include <string>
#include <utility>

namespace ark::es2panda::compiler {

// LEGACY: object literal method bodies still go through generated syntax.
// Computed updates can also reach this path when the checked getter and
// setter have different argument types. Rechecking may choose a different
// operation width in that case. Keep the original receiver and index for
// both accesses until those contracts can be carried into typed IR.
static ir::Expression *PrepareTarget(public_lib::Context *ctx, ir::Expression *target,
                                     ArenaVector<ir::Statement *> &statements, CheckedInitializers &inputs)
{
    if (target->IsTSNonNullExpression()) {
        target = target->AsTSNonNullExpression()->Expr();
    }
    if (target->IsIdentifier()) {
        return target->Clone(ctx->Allocator(), nullptr)->AsExpression();
    }
    auto *member = target->AsMemberExpression();
    auto *receiver = member->Object();
    auto *key = member->Property();
    bool const isStatic = member->PropVar() != nullptr && checker::Checker::IsVariableStatic(member->PropVar());
    if (!isStatic && !receiver->IsThisExpression() && !receiver->IsSuperExpression()) {
        receiver = CaptureLoweredInput(ctx, receiver, statements, inputs);
    }
    if (member->IsComputed() && !key->IsLiteral()) {
        key = CaptureLoweredInput(ctx, key, statements, inputs);
    }
    return ctx->AllocNode<ir::MemberExpression>(receiver->Clone(ctx->Allocator(), nullptr)->AsExpression(),
                                                key->Clone(ctx->Allocator(), nullptr)->AsExpression(), member->Kind(),
                                                member->IsComputed(), false);
}

static ir::Expression *ConvertResult(public_lib::Context *ctx, ir::Expression *value, checker::Type *type)
{
    auto *allocator = ctx->Allocator();
    if (type->IsObjectType() && type->AsObjectType()->IsBoxedPrimitive()) {
        util::UString name("to" + std::string(type->AsObjectType()->Name().Utf8()), allocator);
        auto *method = ctx->AllocNode<ir::Identifier>(name.View(), allocator);
        auto *callee = ctx->AllocNode<ir::MemberExpression>(value, method, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                            false, false);
        return ctx->AllocNode<ir::CallExpression>(callee, ArenaVector<ir::Expression *> {allocator->Adapter()}, nullptr,
                                                  false);
    }
    return ctx->AllocNode<ir::TSAsExpression>(value, ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator), false);
}

static ir::Identifier *SaveResult(public_lib::Context *ctx, ir::Expression *value,
                                  ArenaVector<ir::Statement *> &statements)
{
    auto *id = Gensym(ctx);
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::VariableDeclarator *> decls(allocator->Adapter());
    decls.push_back(ctx->AllocNode<ir::VariableDeclarator>(ir::VariableDeclaratorFlag::CONST, id, value));
    statements.push_back(ctx->AllocNode<ir::VariableDeclaration>(
        ir::VariableDeclaration::VariableDeclarationKind::CONST, allocator, std::move(decls)));
    return id;
}

static ir::Expression *LowerUpdate(public_lib::Context *ctx, ir::Expression *expr)
{
    auto *scope = NearestScope(expr);
    auto *parent = expr->Parent();
    bool const discarded =
        parent->IsExpressionStatement() && parent->Parent() != nullptr && parent->Parent()->IsBlockStatement();
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    CheckedInitializers inputs;
    auto *update = expr->IsUpdateExpression() ? expr->AsUpdateExpression() : nullptr;
    auto *lhs = update != nullptr ? update->Argument() : expr->AsAssignmentExpression()->Left();
    auto op = tir::Arithmetic::UpdateOperator(update != nullptr ? update->OperatorType()
                                                                : expr->AsAssignmentExpression()->OperatorType());
    auto *target = PrepareTarget(ctx, lhs, statements, inputs);
    auto *read = target->Clone(allocator, nullptr)->AsExpression();
    if (lhs->IsTSNonNullExpression()) {
        read = ctx->AllocNode<ir::TSNonNullExpression>(read);
    }
    auto *type = lhs->TsType();
    ir::Expression *right = nullptr;
    ir::Identifier *result = nullptr;
    if (update == nullptr) {
        right = expr->AsAssignmentExpression()->Right();
    } else {
        if (type->IsBigIntType()) {
            right = ctx->AllocNode<ir::BigIntLiteral>("1");
        } else {
            right = ctx->AllocNode<ir::NumberLiteral>(lexer::Number(int32_t {1}));
        }
        if (!update->IsPrefix() && !discarded) {
            result = SaveResult(ctx, read, statements);
            read = ctx->AllocNode<ir::Identifier>(result->Name(), allocator);
        }
    }

    auto *binary = ctx->AllocNode<ir::BinaryExpression>(read, right, op);
    auto *value = ConvertResult(ctx, binary, type);
    if (update != nullptr && update->IsPrefix() && !discarded) {
        result = SaveResult(ctx, value, statements);
        value = ctx->AllocNode<ir::Identifier>(result->Name(), allocator);
    }
    ir::Expression *out =
        ctx->AllocNode<ir::AssignmentExpression>(target, value, lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    if (!statements.empty()) {
        statements.push_back(ctx->AllocNode<ir::ExpressionStatement>(out));
        if (result != nullptr) {
            auto *ref = ctx->AllocNode<ir::Identifier>(result->Name(), allocator);
            statements.push_back(ctx->AllocNode<ir::ExpressionStatement>(ref));
        }
        out = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    }
    out->SetRange(expr->Range());
    out->SetParent(parent);
    auto *checker = ctx->GetChecker();
    auto lexicalScope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);
    CheckLoweredNode(checker->Binder(), checker, out, inputs);
    return out;
}

bool OpAssignmentLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *ast) -> ir::AstNode * {
        if (ast->IsAssignmentExpression() &&
            ast->AsAssignmentExpression()->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
            return LowerUpdate(ctx, ast->AsAssignmentExpression());
        }

        if (ast->IsUpdateExpression()) {
            return LowerUpdate(ctx, ast->AsUpdateExpression());
        }

        return ast;
    });

    return true;
}

bool OpAssignmentLowering::PostconditionForProgram(const parser::Program *program)
{
    return !program->Ast()->IsAnyChild([](const ir::AstNode *ast) {
        return (ast->IsAssignmentExpression() && ast->AsAssignmentExpression()->TsType() != nullptr &&
                ast->AsAssignmentExpression()->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION) ||
               ast->IsUpdateExpression();
    });
}

}  // namespace ark::es2panda::compiler
