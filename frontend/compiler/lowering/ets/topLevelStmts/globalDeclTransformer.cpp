/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#include "util/helpers.h"
#include "ir/ets/destructuring.h"
#include "ir/statements/tryStatement.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statement.h"
#include "ir/statements/emptyStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "compiler/lowering/ets/topLevelStmts/globalDeclTransformer.h"
#include "compiler/lowering/util.h"

namespace ark::es2panda::compiler {

void GlobalDeclTransformer::FilterDeclarations(ArenaVector<ir::Statement *> &stmts)
{
    const auto isDeclCb = [&](const ir::AstNode *node) {
        if (node->IsEmptyStatement()) {
            ES2PANDA_ASSERT(parser_->DiagnosticEngine().IsAnyError());
            return false;
        }
        return typeDecl_.count(node->Type()) == 0U || (node->IsExportNamedDeclaration());
    };

    if (parser_->DiagnosticEngine().IsAnyError()) {
        for (auto &stmt : stmts) {
            if (stmt->IsExportNamedDeclaration()) {
                auto *brokenStmt = util::NodeAllocator::ForceSetParent<ir::EmptyStatement>(allocator_, true);
                brokenStmt->SetRange(stmt->Range());
                brokenStmt->SetParent(stmt->Parent());
                stmt = brokenStmt;
            }
        }
    }
    stmts.erase(std::remove_if(stmts.begin(), stmts.end(), isDeclCb), stmts.end());
}

GlobalDeclTransformer::ResultT GlobalDeclTransformer::TransformStatements(const ArenaVector<ir::Statement *> &stmts)
{
    result_.classProperties.clear();
    result_.immediateInit.clear();
    result_.initializerBlocks.clear();
    for (auto stmt : stmts) {
        stmt->Accept(this);
    }
    return std::move(result_);
}

void GlobalDeclTransformer::VisitOverloadDeclaration(ir::OverloadDeclaration *overloadDeclaration)
{
    result_.classProperties.emplace_back(overloadDeclaration);
}

void GlobalDeclTransformer::VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl)
{
    auto *funcExpr = util::NodeAllocator::ForceSetParent<ir::FunctionExpression>(allocator_, funcDecl->Function());
    ES2PANDA_ASSERT(funcExpr != nullptr);
    funcDecl->Function()->SetStart(funcDecl->Function()->Id()->Start());
    funcExpr->SetRange(funcDecl->Function()->Range());
    ir::MethodDefinitionKind methodKind;
    if (funcDecl->Function()->HasReceiver()) {
        if (funcDecl->Function()->IsGetter()) {
            methodKind = ir::MethodDefinitionKind::EXTENSION_GET;
        } else if (funcDecl->Function()->IsSetter()) {
            methodKind = ir::MethodDefinitionKind::EXTENSION_SET;
        } else {
            methodKind = ir::MethodDefinitionKind::EXTENSION_METHOD;
        }
    } else {
        if (funcDecl->Function()->IsGetter()) {
            methodKind = ir::MethodDefinitionKind::GET;
        } else if (funcDecl->Function()->IsSetter()) {
            methodKind = ir::MethodDefinitionKind::SET;
        } else {
            methodKind = ir::MethodDefinitionKind::METHOD;
        }
    }

    auto *method = util::NodeAllocator::ForceSetParent<ir::MethodDefinition>(
        allocator_, methodKind, funcDecl->Function()->Id()->Clone(allocator_, nullptr), funcExpr,
        funcDecl->Function()->Modifiers(), allocator_, false);
    ES2PANDA_ASSERT(method != nullptr && method->Function() != nullptr);
    method->SetRange(funcDecl->Range());
    if (funcDecl->HasAnnotations()) {
        method->Function()->SetAnnotations(funcDecl->Annotations());
    }

    result_.classProperties.emplace_back(method);
}

void GlobalDeclTransformer::VisitVariableDeclaration(ir::VariableDeclaration *varDecl)
{
    for (auto declarator : varDecl->Declarators()) {
        if (declarator->Id()->IsDestructuring()) {
            ProcessDestructuringDeclarator(declarator, varDecl);
            continue;
        }
        auto id = declarator->Id()->AsIdentifier();
        auto typeAnn = id->TypeAnnotation();
        id->SetTsTypeAnnotation(nullptr);
        auto modifiers = varDecl->Modifiers() | declarator->Modifiers();
        if ((modifiers & ir::ModifierFlags::DECLARE) && declarator->Init() != nullptr) {
            parser_->LogError(diagnostic::INITIALIZERS_IN_AMBIENT_CONTEXTS, {id->Name()}, declarator->Init()->Start());
        }
        auto *field = util::NodeAllocator::ForceSetParent<ir::ClassProperty>(
            allocator_, id->Clone(allocator_, nullptr), declarator->Init(), typeAnn, modifiers, allocator_, false);
        ES2PANDA_ASSERT(field != nullptr);
        field->SetIsTopLevelLexicalDecl();
        if (declarator->Init() != nullptr) {
            field->SetIsImmediateInit();
        } else if ((modifiers & ir::ModifierFlags::CONST) != 0 && isPackageFraction_) {
            field->SetNeedInitInStaticBlock();
        }
        field->SetRange(declarator->Range());

        if (varDecl->HasAnnotations()) {
            field->SetAnnotations(varDecl->Annotations());
        }

        result_.classProperties.emplace_back(field);
        if (auto stmt = InitTopLevelProperty(field); stmt != nullptr) {
            result_.immediateInit.emplace_back(stmt);
        }
    }
}

static bool IsFinalBlockOfTryStatement(ir::AstNode const *node)
{
    if (!node->IsBlockStatement() || node->Parent() == nullptr) {
        return false;
    }

    auto parent = node->Parent();
    return parent->IsTryStatement() && (parent->AsTryStatement()->FinallyBlock() == node);
}

// Note: Extract the expressions from ClassStaticBlock to Initializer block.
void GlobalDeclTransformer::VisitClassStaticBlock(ir::ClassStaticBlock *classStaticBlock)
{
    auto containUnhandledThrow = [&](ir::AstNode *ast) {
        if (!ast->IsThrowStatement()) {
            return;
        }

        auto const *parent = ast->Parent();
        while (parent != nullptr) {
            if (parent->IsTryStatement() && !parent->AsTryStatement()->CatchClauses().empty()) {
                return;
            }

            if (parent->IsCatchClause() || IsFinalBlockOfTryStatement(parent)) {
                break;
            }
            parent = parent->Parent();
        }
        parser_->LogError(diagnostic::UNHANDLED_THROW_IN_INITIALIZER, {}, ast->Start());
    };

    auto *staticBlock = classStaticBlock->Function();
    ES2PANDA_ASSERT((staticBlock->Flags() & ir::ScriptFunctionFlags::STATIC_BLOCK) != 0);
    classStaticBlock->IterateRecursivelyPostorder(containUnhandledThrow);
    auto &initStatements = staticBlock->Body()->AsBlockStatement()->Statements();
    ArenaVector<ir::Statement *> initializerBlock(allocator_->Adapter());
    initializerBlock.insert(initializerBlock.begin(), initStatements.begin(), initStatements.end());
    result_.initializerBlocks.emplace_back(std::move(initializerBlock));
    ++initializerBlockCount_;
}

ir::Identifier *GlobalDeclTransformer::RefIdent(const util::StringView &name)
{
    auto *const callee = util::NodeAllocator::Alloc<ir::Identifier>(allocator_, name, allocator_);
    return callee;
}

ir::ExpressionStatement *GlobalDeclTransformer::CreateAssignmentStatement(ir::ClassProperty *classProperty,
                                                                          ir::Expression *initializer)
{
    auto const ident = RefIdent(classProperty->Id()->Name());
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetRange(classProperty->Id()->Range());

    initializer->SetParent(nullptr);
    auto *assignmentExpression = util::NodeAllocator::Alloc<ir::AssignmentExpression>(
        allocator_, ident, initializer, lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    ES2PANDA_ASSERT(assignmentExpression != nullptr);
    assignmentExpression->SetRange({ident->Start(), initializer->End()});
    assignmentExpression->SetTsType(initializer->TsType());

    auto expressionStatement = util::NodeAllocator::Alloc<ir::ExpressionStatement>(allocator_, assignmentExpression);
    ES2PANDA_ASSERT(expressionStatement != nullptr);
    expressionStatement->SetRange(classProperty->Range());
    if ((classProperty->Modifiers() & ir::ModifierFlags::CONST) != 0) {
        assignmentExpression->SetIgnoreConstAssign();
    }

    return expressionStatement;
}

ir::ExpressionStatement *GlobalDeclTransformer::InitTopLevelProperty(ir::ClassProperty *classProperty)
{
    ES2PANDA_ASSERT(classProperty->Id() != nullptr);
    if (classProperty->Value() == nullptr) {
        classProperty->SetStart(classProperty->Id()->Start());
        return nullptr;
    }

    ir::Expression *initializer = nullptr;
    if (classProperty->TypeAnnotation() != nullptr && !classProperty->HasAnyModifier(ir::ModifierFlags::CONST)) {
        initializer = classProperty->Value();
        classProperty->SetEnd(classProperty->Value()->Start());
        classProperty->SetValue(nullptr);
        return CreateAssignmentStatement(classProperty, initializer);
    }

    // Code will be ignored, but checker is going to deduce the type.
    initializer = classProperty->Value()->Clone(allocator_, classProperty)->AsExpression();
    return CreateAssignmentStatement(classProperty, initializer);
}

void GlobalDeclTransformer::ProcessDestructuringDeclarator(ir::VariableDeclarator *destructDecl,
                                                           ir::VariableDeclaration *varDecl)
{
    auto *destructuring = destructDecl->Id()->AsDestructuring();
    auto *init = destructDecl->Init();
    uint32_t index = 0;
    for (auto *elem : destructuring->Elements()) {
        if (elem->IsOmittedExpression()) {
            index++;
            continue;
        }
        if (elem->IsRestElement() || elem->IsAssignmentPattern() || elem->IsArrayPattern()) {
            index++;
            continue;
        }
        ES2PANDA_ASSERT(elem->IsIdentifier());
        auto *id = elem->AsIdentifier();
        auto *number = allocator_->New<ir::NumberLiteral>(lexer::Number(index++));
        ir::Expression *elemInit = nullptr;
        if (init != nullptr) {
            // Cloning here is only used for type checking and will NOT be invoked.
            auto *clonedInit = init->Clone(allocator_, nullptr)->AsExpression();
            ES2PANDA_ASSERT(clonedInit != nullptr);
            auto *memberExpr = allocator_->New<ir::MemberExpression>(
                nullptr, nullptr, ir::MemberExpressionKind::ELEMENT_ACCESS, true, false);
            memberExpr->SetObject(clonedInit);
            memberExpr->SetProperty(number);
            elemInit = memberExpr;
        }
        auto typeAnn = id->TypeAnnotation();
        id->SetTsTypeAnnotation(nullptr);
        auto modifiers = varDecl->Modifiers() | destructDecl->Modifiers();
        auto *field = util::NodeAllocator::ForceSetParent<ir::ClassProperty>(
            allocator_, id->Clone(allocator_, nullptr), elemInit, typeAnn, modifiers, allocator_, false);
        field->SetRange(destructDecl->Range());
        field->SetIsTopLevelLexicalDecl();
        if (varDecl->HasAnnotations()) {
            field->SetAnnotations(varDecl->Annotations());
        }

        result_.classProperties.emplace_back(field);
        if (elemInit != nullptr) {
            field->SetIsImmediateInit();
            if (auto stmt = InitTopLevelProperty(field); stmt != nullptr) {
                result_.immediateInit.emplace_back(stmt);
            }
        }
    }
}

void GlobalDeclTransformer::HandleNode(ir::AstNode *node)
{
    ES2PANDA_ASSERT(node->IsStatement());
    if (typeDecl_.count(node->Type()) == 0U) {
        ES2PANDA_ASSERT(!propertiesDecl_.count(node->Type()));
        result_.immediateInit.emplace_back(node->AsStatement());
    }
}

}  // namespace ark::es2panda::compiler
