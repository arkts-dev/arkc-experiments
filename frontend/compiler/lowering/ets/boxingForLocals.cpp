/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/scopeContext.h"
#include "checker/typeCreation.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/nullLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "util/nodeAllocator.h"

#include <vector>

namespace ark::es2panda::compiler {

static ArenaSet<varbinder::Variable *> FindCaptured(public_lib::Context *ctx, ir::ScriptFunction *func)
{
    auto *allocator = ctx->allocator;
    auto captured = ArenaSet<varbinder::Variable *>(allocator->Adapter());
    bool withinLambda = false;

    auto innermostArrowScopes = ArenaSet<varbinder::Scope *>(allocator->Adapter());
    innermostArrowScopes.insert(func->Scope());
    innermostArrowScopes.insert(func->Scope()->ParamScope());

    std::function<void(ir::AstNode *)> walker = [&](ir::AstNode *ast) {
        if (ast->IsArrowFunctionExpression() || ast->IsClassDeclaration()) {
            auto savedWL = withinLambda;
            auto savedScopes = ArenaSet<varbinder::Scope *>(allocator->Adapter());
            std::swap(innermostArrowScopes, savedScopes);
            withinLambda = true;

            ast->Iterate(walker);

            withinLambda = savedWL;
            std::swap(innermostArrowScopes, savedScopes);

            return;
        }

        if (withinLambda && ast->IsScopeBearer()) {
            innermostArrowScopes.insert(ast->Scope());
            if (ast->Scope()->IsFunctionScope()) {
                innermostArrowScopes.insert(ast->Scope()->AsFunctionScope()->ParamScope());
            }
            if (ast->Scope()->IsCatchScope()) {
                innermostArrowScopes.insert(ast->Scope()->AsCatchScope()->ParamScope());
            }
            if (ast->Scope()->IsLoopScope()) {
                innermostArrowScopes.insert(ast->Scope()->AsLoopScope()->DeclScope());
            }
        } else if (withinLambda && ast->IsIdentifier()) {
            auto *var = ast->AsIdentifier()->Variable();
            if (var == nullptr) {
                return;
            }
            auto *scope = var->GetScope();
            if (scope != nullptr && !scope->IsClassScope() && !scope->IsGlobalScope() &&
                innermostArrowScopes.count(scope) == 0) {
                captured.insert(var);
            }
        }

        ast->Iterate(walker);
    };

    func->Iterate(walker);

    return captured;
}

static ArenaSet<varbinder::Variable *> FindModified(public_lib::Context *ctx, ir::ScriptFunction *func)
{
    auto *allocator = ctx->allocator;
    auto modified = ArenaSet<varbinder::Variable *>(allocator->Adapter());

    std::function<void(ir::AstNode *)> walker = [&](ir::AstNode *ast) -> void {
        if (!ast->IsAssignmentExpression()) {
            return;
        }

        auto expr = ast->AsAssignmentExpression();
        if (expr->Left()->IsIdentifier()) {
            ES2PANDA_ASSERT(expr->Left()->Variable() != nullptr);
            auto *var = expr->Left()->Variable();
            var->AddFlag(varbinder::VariableFlags::INITIALIZED);
            modified.insert(var);
        }
    };

    func->IterateRecursively(walker);
    return modified;
}

static ArenaSet<varbinder::Variable *> FindVariablesToBox(public_lib::Context *ctx, ir::ScriptFunction *func)
{
    auto *allocator = ctx->allocator;
    auto captured = FindCaptured(ctx, func);
    auto modified = FindModified(ctx, func);

    auto varsToBox = ArenaSet<varbinder::Variable *>(allocator->Adapter());
    for (auto *v : captured) {
        if (modified.find(v) == modified.end()) {
            continue;
        }
        if (v->HasFlag(varbinder::VariableFlags::PER_ITERATION)) {
            continue;  // Each iteration already owns a separate binding.
        }
        varsToBox.insert(v);
    }

    return varsToBox;
}

static ir::VariableDeclaration *CreateParameterBox(public_lib::Context *ctx, ir::ParameterExpression *param,
                                                   ArenaMap<varbinder::Variable *, varbinder::Variable *> *varsMap)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    auto *varBinder = checker->Binder();

    auto *id = param->Ident()->AsIdentifier();
    auto *oldVar = id->Variable();
    auto *oldType = oldVar->TsType();
    auto *func = param->Parent()->AsScriptFunction();
    ES2PANDA_ASSERT(func->Body()->IsBlockStatement());  // guaranteed after expressionLambdaLowering
    auto *body = func->Body()->AsBlockStatement();
    auto *scope = body->Scope();

    auto *initId = allocator->New<ir::Identifier>(id->Name(), allocator);
    initId->SetVariable(id->Variable());
    initId->SetTsType(oldType);
    initId->SetRange(id->Range());

    auto *boxedType = checker->GlobalBuiltinBoxType(oldType);
    ArenaVector<ir::Expression *> newInitArgs {allocator->Adapter()};
    newInitArgs.push_back(initId);
    auto *newInit = util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(boxedType, allocator), std::move(newInitArgs));
    newInit->SetRange(param->Range());

    auto const newVarName = GenName(ctx);
    auto *newDeclarator = util::NodeAllocator::ForceSetParent<ir::VariableDeclarator>(
        allocator, ir::VariableDeclaratorFlag::CONST, allocator->New<ir::Identifier>(newVarName.View(), allocator),
        newInit);
    newDeclarator->SetRange(param->Range());
    ArenaVector<ir::VariableDeclarator *> declVec {allocator->Adapter()};
    declVec.emplace_back(newDeclarator);

    auto *newDecl = allocator->New<varbinder::ConstDecl>(newVarName.View(), newDeclarator);
    auto *newVar = allocator->New<varbinder::LocalVariable>(newDecl, oldVar->Flags());
    newVar->SetTsType(boxedType);

    newDeclarator->Id()->AsIdentifier()->SetVariable(newVar);
    newVar->AddFlag(varbinder::VariableFlags::INITIALIZED);
    newVar->SetScope(scope);
    scope->InsertBinding(newVar->Name(), newVar);

    auto *newDeclaration = util::NodeAllocator::ForceSetParent<ir::VariableDeclaration>(
        allocator, ir::VariableDeclaration::VariableDeclarationKind::CONST, allocator, std::move(declVec));
    newDeclaration->SetParent(body);
    newDeclaration->SetRange(param->Range());

    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, scope);
    checker::FlowScope flow(checker->Analyzer());
    auto scopeContext = checker::ScopeContext(checker, scope);

    checker->Analyzer().CheckNode(newDeclaration);

    varsMap->emplace(oldVar, newVar);
    return newDeclaration;
}

static ir::VariableDeclarator *CreateBoxedDeclarator(ArenaAllocator *allocator, ir::VariableDeclarator *declarator,
                                                     checker::Type *boxedType, ArenaVector<ir::Expression *> &&initArgs)
{
    auto *newInit = util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(boxedType, allocator), std::move(initArgs));
    auto *id = declarator->Id()->AsIdentifier();
    auto *newDeclarator = util::NodeAllocator::ForceSetParent<ir::VariableDeclarator>(
        allocator, declarator->Flag(), allocator->New<ir::Identifier>(id->Name(), allocator), newInit);

    newDeclarator->SetParent(declarator->Parent());
    newInit->GetTypeRef()->SetRange(declarator->Range());
    newInit->SetRange(declarator->Range());
    newDeclarator->Id()->SetRange(declarator->Range());
    newDeclarator->SetRange(declarator->Range());

    return newDeclarator;
}

static varbinder::LocalVariable *SetupNewVariable(ArenaAllocator *allocator, ir::VariableDeclarator *newDeclarator,
                                                  varbinder::Variable *oldVar, varbinder::Scope *scope)
{
    auto *newDecl = allocator->New<varbinder::ConstDecl>(oldVar->Name(), newDeclarator);
    auto *newVar = allocator->New<varbinder::LocalVariable>(newDecl, oldVar->Flags());

    newDeclarator->Id()->AsIdentifier()->SetVariable(newVar);
    newVar->AddFlag(varbinder::VariableFlags::INITIALIZED);
    newVar->SetScope(scope);

    scope->EraseBinding(oldVar->Name());
    scope->InsertBinding(newVar->Name(), newVar);

    return newVar;
}

static ir::AstNode *HandleVariableDeclarator(public_lib::Context *ctx, ir::VariableDeclarator *declarator,
                                             ArenaMap<varbinder::Variable *, varbinder::Variable *> *varsMap)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    auto *varBinder = checker->Binder();

    auto *id = declarator->Id()->AsIdentifier();
    auto *oldVar = id->Variable();
    auto *scope = oldVar->GetScope();
    auto *type = oldVar->TsType();
    auto initArgs = ArenaVector<ir::Expression *>(allocator->Adapter());
    if (declarator->Init() != nullptr) {
        initArgs.push_back(declarator->Init());
    } else if (checker->Relation()->IsIdenticalTo(type, checker->GlobalNullType())) {
        initArgs.push_back(ctx->AllocNode<ir::NullLiteral>());
    } else if (!type->IsObjectType() || !type->IsUnboxableObject()) {
        // Definite assignment checks reads against the source declaration. The
        // shared cell exists before the first assignment and can hold undefined.
        type = checker::CreateUnionType(checker, {type, checker->GlobalUndefinedType()});
        initArgs.push_back(ctx->AllocNode<ir::UndefinedLiteral>());
    }
    if (declarator->Init() == nullptr && !initArgs.empty()) {
        initArgs.front()->SetRange(declarator->Range());
    }
    auto *boxedType = checker->GlobalBuiltinBoxType(type);
    auto *newDeclarator = CreateBoxedDeclarator(allocator, declarator, boxedType, std::move(initArgs));
    auto *newVar = SetupNewVariable(allocator, newDeclarator, oldVar, scope);

    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, scope);
    checker::FlowScope flow(checker->Analyzer());
    auto scopeContext = checker::ScopeContext(checker, scope);

    checker->Analyzer().CheckNode(newDeclarator);
    varsMap->emplace(oldVar, newVar);

    return newDeclarator;
}

static bool IsBeingDeclared(ir::AstNode *ast)
{
    ES2PANDA_ASSERT(ast->IsIdentifier());
    return (ast->Parent()->IsVariableDeclarator() && ast == ast->Parent()->AsVariableDeclarator()->Id()) ||
           (ast->Parent()->IsParameterExpression() && ast == ast->Parent()->AsParameterExpression()->Ident());
}

static bool OnLeftSideOfAssignment(ir::AstNode *ast)
{
    return ast->Parent()->IsAssignmentExpression() && ast->Parent()->AsAssignmentExpression()->Left() == ast;
}

// The cell may admit undefined before definite assignment. A source read or
// assignment expression can also have a narrower flow type than the cell.
static ir::Expression *CheckedBoxResult(public_lib::Context *ctx, ir::Expression *call, ir::Expression *source)
{
    auto *checker = ctx->GetChecker();
    checker::Type *actual = checker->Analyzer().CheckNode(call);
    auto *expected = source->TsType();
    if (checker->IsTypeIdenticalTo(actual, expected) || (source->IsAssignmentExpression() && expected->IsNeverType())) {
        return call;
    }
    auto *result = ctx->parser->CreateFormattedExpression("@@E1 as @@T2", call, expected);
    result->SetParent(source->Parent());
    checker->Analyzer().CheckNode(result);
    ES2PANDA_ASSERT(checker->IsTypeIdenticalTo(result->TsType(), expected));
    return result;
}

static ir::AstNode *HandleReference(public_lib::Context *ctx, ir::Identifier *id, varbinder::Variable *var)
{
    auto *receiver = ctx->AllocNode<ir::Identifier>(var->Name(), ctx->allocator);
    receiver->SetVariable(var);
    auto *call = ctx->parser->CreateFormattedExpression("@@I1.get()", receiver);
    call->SetParent(id->Parent());
    return CheckedBoxResult(ctx, call, id);
}

static ir::AstNode *HandleAssignment(public_lib::Context *ctx, ir::AssignmentExpression *ass,
                                     ArenaMap<varbinder::Variable *, varbinder::Variable *> const &varsMap)
{
    ES2PANDA_ASSERT(ass->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION);

    auto *parser = ctx->parser;
    auto *varBinder = ctx->GetChecker()->Binder();
    auto *checker = ctx->GetChecker();

    auto *oldVar = ass->Left()->Variable();
    auto *newVar = varsMap.find(oldVar)->second;
    auto *scope = NearestScope(ass);

    auto *receiver = ctx->AllocNode<ir::Identifier>(newVar->Name(), ctx->allocator);
    receiver->SetVariable(newVar);
    auto *res = parser->CreateFormattedExpression("@@I1.set(@@E2)", receiver, ass->Right());
    res->SetParent(ass->Parent());

    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, scope);
    checker::FlowScope flow(checker->Analyzer());
    auto scopeContext = checker::ScopeContext(checker, scope);

    varBinder->ResolveReferencesForScopeWithContext(res, scope);
    return CheckedBoxResult(ctx, res, ass);
}

static void HandleScriptFunction(public_lib::Context *ctx, ir::ScriptFunction *func)
{
    auto *allocator = ctx->allocator;
    auto varsToBox = FindVariablesToBox(ctx, func);
    if (varsToBox.empty()) {
        return;
    }
    auto varsMap = ArenaMap<varbinder::Variable *, varbinder::Variable *>(allocator->Adapter());

    /*
      The function relies on the following facts:
      - TransformChildrenRecursively handles children in order
      - local variables are never used before declaration.
      This ensures that varsToMap has the appropriate record by the time the variable reference is processed.
    */
    std::vector<ir::VariableDeclaration *> parameterBoxes;
    auto handleNode = [ctx, &varsToBox, &varsMap, &parameterBoxes](ir::AstNode *ast) {
        if (ast->IsParameterExpression() && varsToBox.count(ast->AsParameterExpression()->Variable()) > 0) {
            parameterBoxes.push_back(CreateParameterBox(ctx, ast->AsParameterExpression(), &varsMap));
            return ast;
        }
        if (ast->IsVariableDeclarator() && ast->AsVariableDeclarator()->Id()->IsIdentifier() &&
            varsToBox.count(ast->AsVariableDeclarator()->Id()->AsIdentifier()->Variable()) > 0) {
            return HandleVariableDeclarator(ctx, ast->AsVariableDeclarator(), &varsMap);
        }
        if (ast->IsAssignmentExpression() && ast->AsAssignmentExpression()->Left()->IsIdentifier() &&
            varsToBox.count(ast->AsAssignmentExpression()->Left()->AsIdentifier()->Variable()) > 0) {
            return HandleAssignment(ctx, ast->AsAssignmentExpression(), varsMap);
        }
        if (ast->IsIdentifier() && !IsBeingDeclared(ast) && !OnLeftSideOfAssignment(ast) &&
            varsToBox.count(ast->AsIdentifier()->Variable()) > 0) {
            return HandleReference(ctx, ast->AsIdentifier(), varsMap.find(ast->AsIdentifier()->Variable())->second);
        }

        return ast;
    };

    func->TransformChildrenRecursivelyPostorder(handleNode);
    // Each initializer reads the incoming parameter. Insert it after rewriting source uses
    // so only expressions from the original body read through the capture box.
    for (auto it = parameterBoxes.rbegin(); it != parameterBoxes.rend(); ++it) {
        auto &body = (*it)->Parent()->AsBlockStatement()->StatementsForUpdates();
        body.insert(body.begin(), *it);
    }
}

bool BoxingForLocals::PerformForProgram(parser::Program *program)
{
    parser::SavedFormattingFileName savedFormattingName(Context()->parser, "boxing-for-lambdas");

    auto ctx = Context();
    std::function<void(ir::AstNode *)> searchForFunctions = [&](ir::AstNode *ast) {
        if (ast->IsScriptFunction()) {
            HandleScriptFunction(ctx, ast->AsScriptFunction());  // no recursion
            RefineSourceRanges(ast);
        } else {
            ast->Iterate(searchForFunctions);
        }
    };
    program->Ast()->Iterate(searchForFunctions);
    return true;
}

bool BoxingForLocals::PostconditionForProgram(parser::Program const *program)
{
    return !program->Ast()->IsAnyChild([](const ir::AstNode *node) {
        if (node->IsAssignmentExpression() && node->AsAssignmentExpression()->Left()->IsIdentifier()) {
            auto asExpr = node->AsAssignmentExpression();
            auto var = asExpr->Left()->AsIdentifier()->Variable();
            if (var != nullptr && var->IsLocalVariable() && !var->HasFlag(varbinder::VariableFlags::INITIALIZED)) {
                return true;
            }
        }
        return false;
    });
}

}  // namespace ark::es2panda::compiler
