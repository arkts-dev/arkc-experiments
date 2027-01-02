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

#include "binder.h"
#include "ir/astNode.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forInStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include "public/public.h"
#include "util/helpers.h"

namespace ark::es2panda::varbinder {

Binder::Binder(public_lib::Context *context)
    : context_(context),
      allocator_(context->Allocator()),
      functionScopes_(allocator_->Adapter())
{
    InitImplicitThisParam();
}

void Binder::InitTopScope()
{
    topScope_ = Allocator()->New<GlobalScope>(Allocator());
    scope_ = topScope_;
    varScope_ = topScope_;
}

Variable *Binder::AddParamDecl(ir::Expression *param)
{
    ES2PANDA_ASSERT(scope_->IsFunctionParamScope() || scope_->IsCatchParamScope());
    auto [variable, inserted] = static_cast<ParamScope *>(scope_)->TryAddParameter(this, param);
    if (!inserted && scope_->IsFunctionParamScope()) {
        ThrowRedeclaration(param->Start(), variable->Name(), variable->Declaration()->Type());
    }
    return variable;
}

void Binder::ThrowRedeclaration(const lexer::SourcePosition &pos, const util::StringView &name, DeclType declType) const
{
    bool const type = declType == DeclType::CLASS || declType == DeclType::INTERFACE ||
                      declType == DeclType::ENUM_LITERAL;
    ThrowError(pos, type ? diagnostic::IDENTIFIER_REDECLARED : diagnostic::DUPLICATE_BINDING, {name});
}

void Binder::ThrowLocalRedeclaration(const lexer::SourcePosition &pos, const util::StringView &className) const
{
    ThrowError(pos, diagnostic::IDENTIFIER_REDECLARED, {className});
}

void Binder::ThrowUnresolvableType(const lexer::SourcePosition &pos, const util::StringView &name) const
{
    ThrowError(pos, diagnostic::TYPE_NOT_FOUND, {name});
}

void Binder::ThrowTDZ(const lexer::SourcePosition &pos, const util::StringView &name) const
{
    ThrowError(pos, diagnostic::VARIABLE_ACCESS_BEFORE_INITIALIZATION, {name});
}

void Binder::ThrowInvalidCapture(const lexer::SourcePosition &pos, const util::StringView &name) const
{
    ThrowError(pos, diagnostic::INVALID_CAPTURE, {name});
}

void Binder::BuildVarDeclarator(ir::VariableDeclarator *varDecl)
{
    if (varDecl->Parent()->AsVariableDeclaration()->Kind() == ir::VariableDeclaration::VariableDeclarationKind::VAR) {
        ResolveReferences(varDecl);
        return;
    }

    if (varDecl->Init() != nullptr) {
        ResolveReference(varDecl->Init());
    }

    if (auto *type = varDecl->TypeAnnotation()) {
        ResolveReference(type);
    }
    varDecl->ForEachBinding([this](ir::Identifier *ident) {
        if (ident->Name().Is(ERROR_LITERAL)) {
            return;
        }
        auto *variable = scope_->FindLocal(ident->Name(), varbinder::ResolveBindingOptions::BINDINGS);
        ES2PANDA_ASSERT(variable);
        ident->SetVariable(variable);
        variable->AddFlag(VariableFlags::INITIALIZED);
    });
}

void Binder::BuildForUpdateLoop(ir::ForUpdateStatement *forUpdateStmt)
{
    auto *loopScope = forUpdateStmt->Scope();

    auto declScopeCtx = LexicalScope<LoopDeclarationScope>::Enter(this, loopScope->DeclScope());

    if (forUpdateStmt->Init() != nullptr) {
        ResolveReference(forUpdateStmt->Init());
    }

    if (forUpdateStmt->Update() != nullptr) {
        ResolveReference(forUpdateStmt->Update());
    }

    auto loopCtx = LexicalScope<LoopScope>::Enter(this, loopScope);

    if (forUpdateStmt->Test() != nullptr) {
        ResolveReference(forUpdateStmt->Test());
    }

    ResolveReference(forUpdateStmt->Body());
}

void Binder::BuildForInOfLoop(varbinder::LoopScope *loopScope, ir::AstNode *left, ir::Expression *right,
                              ir::Statement *body)
{
    auto declScopeCtx = LexicalScope<LoopDeclarationScope>::Enter(this, loopScope->DeclScope());

    ResolveReference(right);
    ResolveReference(left);

    auto loopCtx = LexicalScope<LoopScope>::Enter(this, loopScope);

    ResolveReference(body);
}

void Binder::BuildCatchClause(ir::CatchClause *catchClauseStmt)
{
    if (catchClauseStmt->Param() != nullptr) {
        auto paramScopeCtx = LexicalScope<CatchParamScope>::Enter(this, catchClauseStmt->Scope()->ParamScope());
        ResolveReference(catchClauseStmt->Param());
    }

    auto scopeCtx = LexicalScope<CatchScope>::Enter(this, catchClauseStmt->Scope());
    ResolveReference(catchClauseStmt->Body());
}

void Binder::BuildTypeAliasDeclaration(ir::TSTypeAliasDeclaration *const typeAliasDecl)
{
    if (typeAliasDecl->TypeParams() != nullptr) {
        const auto typeAliasScope = LexicalScope<LocalScope>::Enter(this, typeAliasDecl->TypeParams()->Scope());
        ResolveReferences(typeAliasDecl);
        return;
    }

    ResolveReferences(typeAliasDecl);
}

void Binder::VisitScriptFunction(ir::ScriptFunction *func)
{
    auto *funcScope = func->Scope();
    if (funcScope == nullptr) {
        ES2PANDA_ASSERT(GetContext()->diagnosticEngine->IsAnyError());
        return;
    }

    // Parameter types and the return type share the enclosing type parameters.
    // The function's own value parameters are visible only to defaults and the body.
    bool const imported = !GetContext()->IsCompilationInput(funcScope->DeclaringProgram());
    for (auto *param : func->Params()) {
        ResolveReference(param);
        // Imported source still owns its defaults on the parameters. Its
        // body may never be bound, so finish each binding after that visit.
        if (imported && param->IsParameterExpression()) {
            param->AsParameterExpression()->Variable()->AddFlag(VariableFlags::INITIALIZED);
        }
    }

    if (func->ReturnTypeAnnotation() != nullptr) {
        ResolveReference(func->ReturnTypeAnnotation());
    }

    // Local type declarations are syntax errors. An external function's
    // signature is complete without looking inside its body.
    if (!RegisterFunction(func) || func->Body() == nullptr) {
        return;
    }

    if (func->Body()->IsBlockStatement() && func->Body()->AsBlockStatement()->Scope() == nullptr) {
        return;
    }

    ResolveFunctionBody(func);
}

void Binder::ResolveFunctionBody(ir::ScriptFunction *function)
{
    auto scope = LexicalScope<FunctionScope>::Enter(this, function->Scope());
    auto *body = function->Body();
    size_t defaults = 0;
    // All names are already bound. Each incoming argument becomes available
    // at its turn, then its default initializes the name visible to the body.
    for (auto *param : function->Params()) {
        if (!param->IsParameterExpression()) {
            continue;  // Invalid arrow parameter.
        }
        auto *parameter = param->AsParameterExpression();
        parameter->Variable()->AddFlag(VariableFlags::INITIALIZED);
        if (auto *declaration = parameter->DefaultDeclaration()) {
            ES2PANDA_ASSERT(body->AsBlockStatement()->Statements().at(defaults) == declaration);
            auto parameters = LexicalScope<FunctionParamScope>::Enter(this, function->Scope()->ParamScope());
            ResolveReferences(declaration);
            ++defaults;
        }
    }
    if (defaults == 0) {
        return ResolveReference(body);
    }
    auto const &statements = body->AsBlockStatement()->Statements();
    for (size_t i = defaults; i < statements.size(); ++i) {
        ResolveReference(statements[i]);
    }
}

void Binder::VisitScriptFunctionWithPotentialTypeParams(ir::ScriptFunction *func)
{
    if (func->TypeParams() != nullptr) {
        auto typeParamScopeCtx = LexicalScope<Scope>::Enter(this, func->TypeParams()->Scope());
        VisitScriptFunction(func);
        return;
    }

    VisitScriptFunction(func);
}

void Binder::ResolveReferenceDoWhileHelper(ir::AstNode *childNode)
{
    auto *doWhileStatement = childNode->AsDoWhileStatement();

    {
        auto loopScopeCtx = LexicalScope<LoopScope>::Enter(this, doWhileStatement->Scope());
        ResolveReference(doWhileStatement->Body());
    }
    return ResolveReference(doWhileStatement->Test());
}

void Binder::ResolveReferenceWhileHelper(ir::AstNode *childNode)
{
    auto *whileStatement = childNode->AsWhileStatement();
    ResolveReference(whileStatement->Test());

    auto loopScopeCtx = LexicalScope<LoopScope>::Enter(this, whileStatement->Scope());
    return ResolveReference(whileStatement->Body());
}

// CC-OFFNXT(huge_method,huge_cyclomatic_complexity,G.FUN.01-CPP) big switch-case, solid logic
void Binder::ResolveReference(ir::AstNode *childNode)
{
    switch (childNode->Type()) {
        case ir::AstNodeType::IDENTIFIER:
            LookupIdentReference(childNode->AsIdentifier());
            return ResolveReferences(childNode);
        case ir::AstNodeType::SCRIPT_FUNCTION: {
            return VisitScriptFunctionWithPotentialTypeParams(childNode->AsScriptFunction());
        }
        case ir::AstNodeType::VARIABLE_DECLARATION:
            return ResolveReferences(childNode);
        case ir::AstNodeType::VARIABLE_DECLARATOR:
            return BuildVarDeclarator(childNode->AsVariableDeclarator());
        case ir::AstNodeType::CLASS_DEFINITION:
            RegisterRecord(childNode->AsClassDefinition());
            return ResolveObjectDeclaration(childNode);
        case ir::AstNodeType::CLASS_PROPERTY:
            return BuildClassProperty(childNode->AsClassProperty());
        case ir::AstNodeType::BLOCK_STATEMENT: {
            auto scopeCtx = LexicalScope<Scope>::Enter(this, childNode->AsBlockStatement()->Scope());
            return ResolveReferences(childNode);
        }
        case ir::AstNodeType::BLOCK_EXPRESSION: {
            auto scopeCtx = LexicalScope<Scope>::Enter(this, childNode->AsBlockExpression()->Scope());
            return ResolveReferences(childNode);
        }
        case ir::AstNodeType::SWITCH_STATEMENT: {
            auto scopeCtx = LexicalScope<LocalScope>::Enter(this, childNode->AsSwitchStatement()->Scope());
            return ResolveReferences(childNode);
        }
        case ir::AstNodeType::DO_WHILE_STATEMENT:
            return ResolveReferenceDoWhileHelper(childNode);
        case ir::AstNodeType::WHILE_STATEMENT:
            return ResolveReferenceWhileHelper(childNode);
        case ir::AstNodeType::FOR_UPDATE_STATEMENT:
            return BuildForUpdateLoop(childNode->AsForUpdateStatement());
        case ir::AstNodeType::FOR_IN_STATEMENT: {
            auto *forInStmt = childNode->AsForInStatement();
            return BuildForInOfLoop(forInStmt->Scope(), forInStmt->Left(), forInStmt->Right(), forInStmt->Body());
        }
        case ir::AstNodeType::FOR_OF_STATEMENT: {
            auto *forOfStmt = childNode->AsForOfStatement();
            return BuildForInOfLoop(forOfStmt->Scope(), forOfStmt->Left(), forOfStmt->Right(), forOfStmt->Body());
        }
        case ir::AstNodeType::CATCH_CLAUSE:
            return BuildCatchClause(childNode->AsCatchClause());
        case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            return BuildTypeAliasDeclaration(childNode->AsTSTypeAliasDeclaration());
        default:
            return HandleCustomNodes(childNode);
    }
}

void Binder::ResolveReferences(const ir::AstNode *parent)
{
    parent->Iterate([this](auto *childNode) { ResolveReference(childNode); });
}

}  // namespace ark::es2panda::varbinder
