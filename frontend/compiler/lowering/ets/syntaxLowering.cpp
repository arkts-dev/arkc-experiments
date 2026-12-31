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

#include "compiler/lowering/ets/syntaxLowering.h"

#include "checker/checker.h"
#include "compiler/lowering/ets/interfacePropertyDeclarations.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/nullLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/indexSignature.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "util/diagnosticEngine.h"

#include <algorithm>

namespace ark::es2panda::compiler {

static ir::Expression *LowerArrayCreation(public_lib::Context *ctx, ir::NewArrayInstanceExpression *node)
{
    auto *allocator = ctx->Allocator();
    auto *element = node->TypeReference();
    auto *name = ctx->AllocNode<ir::Identifier>(Signatures::ARRAY, allocator, ir::Identifier::Lookup::PRELUDE);
    auto *types = ctx->AllocNode<ir::TSTypeParameterInstantiation>(ir::TypeArgumentView(&element, 1U));
    name->SetRange(element->Range());
    types->SetRange(element->Range());
    ArenaVector<ir::Expression *> args({node->Dimension(), node->Initializer()}, allocator->Adapter());

    // A callable supplied as a value fills each element. Only a written arrow runs per index.
    ir::Expression *result = nullptr;
    if (node->Initializer()->IsArrowFunctionExpression()) {
        auto *array = ctx->AllocNode<ir::TypeReference>(name, types, allocator);
        array->SetRange(element->Range());
        result = ctx->AllocNode<ir::NewClassInstanceExpression>(array, std::move(args));
    } else {
        auto *create = ctx->AllocNode<ir::Identifier>("create", allocator);
        auto *callee = ctx->AllocNode<ir::MemberExpression>(name, create, ir::MemberExpressionKind::PROPERTY_ACCESS);
        create->SetRange(element->Range());
        callee->SetRange(element->Range());
        result = ctx->AllocNode<ir::CallExpression>(callee, std::move(args), types, false);
    }
    result->SetRange(node->Range());
    return result;
}

static void LowerArrowBody(public_lib::Context *ctx, ir::ScriptFunction *function)
{
    if (!function->HasBody() || !function->Body()->IsExpression()) {
        return;
    }
    auto *value = function->Body()->AsExpression();
    // Whether the result is discarded depends on the binding of the return type.
    ArenaVector<ir::Statement *> statements(ctx->Allocator()->Adapter());
    statements.push_back(ctx->AllocNode<ir::ReturnStatement>(value));
    function->AddFlag(ir::ScriptFunctionFlags::HAS_RETURN);
    statements.front()->SetRange(value->Range());
    auto *body = ctx->AllocNode<ir::BlockStatement>(ctx->Allocator(), std::move(statements));
    ES2PANDA_ASSERT(body != nullptr);
    body->SetRange(value->Range());
    function->SetBody(body);
}

// Keep the chain in the non-null branch. Flow analysis uses it to relate
// a successful selector to the original receiver.
static ir::Expression *TakeReceiver(ir::Expression *expr, ir::Identifier *temporary)
{
    if (expr->IsMemberExpression()) {
        auto *member = expr->AsMemberExpression();
        if (!member->IsOptional()) {
            return TakeReceiver(member->Object(), temporary);
        }
        ES2PANDA_ASSERT(member->IsOptional());
        member->ClearOptional();
        auto *receiver = member->Object();
        member->SetObject(temporary);
        return receiver;
    }
    if (expr->IsCallExpression()) {
        auto *call = expr->AsCallExpression();
        if (!call->IsOptional()) {
            return TakeReceiver(call->Callee(), temporary);
        }
        ES2PANDA_ASSERT(call->IsOptional());
        call->ClearOptional();
        auto *callee = call->Callee();
        call->SetCallee(temporary);
        return callee;
    }
    ES2PANDA_ASSERT(expr->IsTSNonNullExpression());
    return TakeReceiver(expr->AsTSNonNullExpression()->Expr(), temporary);
}

static ir::AstNode *LowerChain(public_lib::Context *ctx, ir::ChainExpression *chain)
{
    auto *allocator = ctx->Allocator();
    auto *name = Gensym(ctx);
    auto *source = TakeReceiver(chain->GetExpression(), name->Clone(allocator, nullptr));
    ArenaVector<ir::VariableDeclarator *> declarators(allocator->Adapter());
    declarators.push_back(ctx->AllocNode<ir::VariableDeclarator>(name, source));
    auto *test = ctx->AllocNode<ir::BinaryExpression>(
        name->Clone(allocator, nullptr), ctx->AllocNode<ir::NullLiteral>(), lexer::TokenType::PUNCTUATOR_EQUAL);
    auto *result = ctx->AllocNode<ir::ConditionalExpression>(test, ctx->AllocNode<ir::UndefinedLiteral>(), chain);
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    statements.push_back(ctx->AllocNode<ir::VariableDeclaration>(ir::VariableDeclaration::VariableDeclarationKind::LET,
                                                                 allocator, std::move(declarators)));
    statements.push_back(ctx->AllocNode<ir::ExpressionStatement>(result));
    auto *block = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    block->SetRange(chain->Range());
    return RefineSourceRanges(block);
}

static ir::MethodDefinition *IndexMethod(public_lib::Context *ctx, ir::IndexSignature *index, bool setter)
{
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    auto parameter = [&](util::StringView name, ir::TypeNode *type) {
        auto *id = ctx->AllocNode<ir::Identifier>(name, allocator);
        parameters.push_back(
            ctx->AllocNode<ir::ParameterExpression>(id, type, ir::ParameterExpression::Kind::REQUIRED, allocator));
    };

    // The setter takes the original annotations. The getter needs its own children.
    auto key = index->Name() == ERROR_LITERAL ? util::StringView("_") : index->Name();
    parameter(key, setter ? index->KeyType() : index->KeyType()->Clone(allocator, nullptr));
    ir::TypeNode *result;
    if (setter) {
        parameter(key.Is("value") ? "item" : "value", index->ValueType());
        auto *name = ctx->AllocNode<ir::Identifier>("void", allocator, ir::Identifier::Lookup::PRELUDE);
        result = ctx->AllocNode<ir::TypeReference>(name, nullptr, allocator);
    } else {
        result = index->ValueType()->Clone(allocator, nullptr);
    }

    auto name = setter ? Signatures::SET_INDEX_METHOD : Signatures::GET_INDEX_METHOD;
    auto flags = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::DECLARE;
    auto *function = ctx->AllocNode<ir::ScriptFunction>(
        allocator,
        ir::ScriptFunction::ScriptFunctionData {nullptr, ir::FunctionSignature(nullptr, std::move(parameters), result),
                                                ir::ScriptFunctionFlags::METHOD, flags});
    function->SetIdent(ctx->AllocNode<ir::Identifier>(name, allocator));
    auto *method = ctx->AllocNode<ir::MethodDefinition>(
        ir::MethodDefinitionKind::METHOD, ctx->AllocNode<ir::Identifier>(name, allocator),
        ctx->AllocNode<ir::FunctionExpression>(function), flags, allocator, false);
    method->SetRange(index->Range());
    RefineSourceRanges(method);
    return method;
}

static void LowerIndexSignature(public_lib::Context *ctx, ir::AstNode *owner, ArenaVector<ir::AstNode *> &body)
{
    auto isIndex = [](const ir::AstNode *member) { return member->IsIndexSignature(); };
    auto it = std::find_if(body.begin(), body.end(), isIndex);
    if (it == body.end()) {
        return;
    }
    auto *index = (*it)->AsIndexSignature();
    if (auto duplicate = std::find_if(it + 1, body.end(), isIndex); duplicate != body.end()) {
        ctx->diagnosticEngine->LogDiagnostic(diagnostic::DUPLICATE_INDEX_SIGNATURE, {}, (*duplicate)->Start());
        auto detach = [](ir::AstNode *member) {
            if (!member->IsIndexSignature()) {
                return false;
            }
            member->SetParent(nullptr);
            return true;
        };
        body.erase(std::remove_if(it, body.end(), detach), body.end());
        return;
    }
    body.erase(it);
    index->SetParent(nullptr);
    for (auto *method : {IndexMethod(ctx, index, false), IndexMethod(ctx, index, true)}) {
        method->SetParent(owner);
        body.push_back(method);
    }
}

static void LowerPatternAnnotation(public_lib::Context *ctx, ir::VariableDeclarator *declarator)
{
    if (declarator->TypeAnnotation() == nullptr || declarator->Init() == nullptr) {
        return;
    }
    // let [a, b]: T = expr reads from a single binding initialized as T.
    // Using a normal initializer preserves contextual typing and assignment checks.
    auto *allocator = ctx->Allocator();
    auto *name = Gensym(ctx);
    auto *type = declarator->TakeTypeAnnotation();
    auto *init = declarator->Init();
    name->SetRange(declarator->Id()->Range());
    ArenaVector<ir::VariableDeclarator *> temps(allocator->Adapter());
    temps.push_back(ctx->AllocNode<ir::VariableDeclarator>(name, init, type));
    ArenaVector<ir::Statement *> body(allocator->Adapter());
    body.push_back(ctx->AllocNode<ir::VariableDeclaration>(ir::VariableDeclaration::VariableDeclarationKind::CONST,
                                                           allocator, std::move(temps)));
    body.push_back(ctx->AllocNode<ir::ExpressionStatement>(name->Clone(allocator, nullptr)));
    auto *value = ctx->AllocNode<ir::BlockExpression>(std::move(body));
    value->SetRange(declarator->Range());
    declarator->SetInit(value);
    RefineSourceRanges(value);
}

bool SyntaxLowering::PrepareImportedMembers(ir::AstNode *declaration, parser::Program *program)
{
    auto *ctx = program->Binder()->GetContext();
    if (!ctx->parser->ParseTypeMembers(program, declaration)) {
        return false;
    }
    if (declaration->IsTSInterfaceDeclaration()) {
        LowerInterfaceProperties(ctx, declaration->AsTSInterfaceDeclaration()->Body());
    }
    return true;
}

bool SyntaxLowering::PerformForProgram(parser::Program *program)
{
    const bool module = program->Is<util::ModuleKind::MODULE>();
    const bool source = module || program->Is<util::ModuleKind::SOURCE_DECL>();
    auto *checks =
        source && !Context()->IsCompilationInput(program) ? &Context()->GetChecker()->ConstantChecks(program) : nullptr;
    auto lower = [ctx = Context(), module, source, checks](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsTSInterfaceBody()) {
            auto *body = node->AsTSInterfaceBody();
            if (source) {
                LowerIndexSignature(ctx, body, body->Body());
            }
            LowerInterfaceProperties(ctx, body);
        }
        if (!source) {
            return node;
        }
        if (checks != nullptr) {
            checks->ObserveDependency(node);
        }
        if (node->IsNewArrayInstanceExpression()) {
            return LowerArrayCreation(ctx, node->AsNewArrayInstanceExpression());
        }
        if (node->IsArrowFunctionExpression()) {
            LowerArrowBody(ctx, node->AsArrowFunctionExpression()->Function());
        } else if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsDestructuring()) {
            LowerPatternAnnotation(ctx, node->AsVariableDeclarator());
        } else if (node->IsChainExpression() && module) {
            return LowerChain(ctx, node->AsChainExpression());
        } else if (node->IsClassDefinition()) {
            LowerIndexSignature(ctx, node, node->AsClassDefinition()->BodyForUpdate());
        }
        return node;
    };
    program->Ast()->TransformChildrenRecursivelyPostorder(lower);
    return true;
}

bool SyntaxLowering::PostconditionForProgram(const parser::Program *program)
{
    const bool module = program->Is<util::ModuleKind::MODULE>();
    if (!module && !program->Is<util::ModuleKind::SOURCE_DECL>()) {
        return true;
    }
    return !program->Ast()->IsAnyChild([module](const ir::AstNode *node) {
        if (node->IsArrowFunctionExpression()) {
            const auto *function = node->AsArrowFunctionExpression()->Function();
            return function->HasBody() && function->Body()->IsExpression();
        }
        if (node->IsIndexSignature() || node->IsNewArrayInstanceExpression()) {
            return true;
        }
        if (node->IsClassProperty() && node->Parent()->IsTSInterfaceBody()) {
            return true;
        }
        return module && ((node->IsMemberExpression() && node->AsMemberExpression()->IsOptional()) ||
                          (node->IsCallExpression() && node->AsCallExpression()->IsOptional()));
    });
}

}  // namespace ark::es2panda::compiler
