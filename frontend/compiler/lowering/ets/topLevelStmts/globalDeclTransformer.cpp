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

#include "compiler/lowering/ets/topLevelStmts/globalDeclTransformer.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/module.h"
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
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "util/helpers.h"

namespace ark::es2panda::compiler {

GlobalDeclTransformer::Result GlobalDeclTransformer::Transform()
{
    auto &body = currentModule_->StatementsForUpdates();
    size_t kept = 0;
    for (auto *stmt : body) {
        switch (stmt->Type()) {
            case ir::AstNodeType::MODULE:
                result_.namespaces.push_back(stmt->AsModule());
                break;
            case ir::AstNodeType::FUNCTION_DECLARATION:
                VisitFunctionDeclaration(stmt->AsFunctionDeclaration());
                break;
            case ir::AstNodeType::VARIABLE_DECLARATION:
                VisitVariableDeclaration(stmt->AsVariableDeclaration());
                break;
            case ir::AstNodeType::CLASS_STATIC_BLOCK:
                VisitClassStaticBlock(stmt->AsClassStaticBlock());
                break;
            case ir::AstNodeType::CLASS_DECLARATION:
            case ir::AstNodeType::STRUCT_DECLARATION:
            case ir::AstNodeType::TS_ENUM_DECLARATION:
            case ir::AstNodeType::TS_INTERFACE_DECLARATION:
            case ir::AstNodeType::RESOLVED_IMPORT_DECLARATION:
            case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            case ir::AstNodeType::REEXPORT_STATEMENT:
            case ir::AstNodeType::EXPORT_ALL_DECLARATION:
            case ir::AstNodeType::ANNOTATION_DECLARATION:
            case ir::AstNodeType::EMPTY_STATEMENT:
                body[kept++] = stmt;
                break;
            case ir::AstNodeType::EXPORT_NAMED_DECLARATION:
                if (parser_->DiagnosticEngine().IsAnyError()) {
                    auto *empty = util::NodeAllocator::ForceSetParent<ir::EmptyStatement>(allocator_, true);
                    empty->SetRange(stmt->Range());
                    empty->SetParent(stmt->Parent());
                    body[kept++] = empty;
                }
                break;
            default:
                result_.initializers.emplace_back(stmt);
                break;
        }
    }
    body.resize(kept);
    // Namespace static blocks run after all immediate initializers. Keep
    // each original block intact so its locals retain their lexical scope.
    for (auto *initializer : blocks_) {
        auto *block = initializer->Function()->Body()->AsBlockStatement();
        if (!block->Statements().empty()) {
            result_.initializers.emplace_back(block);
        }
    }
    return std::move(result_);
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

    result_.members.emplace_back(method);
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
        } else if ((modifiers & ir::ModifierFlags::CONST) != 0 && !currentModule_->IsNamespace()) {
            field->SetNeedInitInStaticBlock();
        }
        field->SetRange(declarator->Range());

        if (varDecl->HasAnnotations()) {
            field->SetAnnotations(varDecl->Annotations());
        }

        result_.members.emplace_back(field);
        if (auto stmt = InitTopLevelProperty(field); stmt != nullptr) {
            result_.initializers.emplace_back(stmt);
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
    if (currentModule_->IsNamespace() && blocks_.size() == 1) {
        parser_->LogError(diagnostic::MULTIPLE_STATIC_BLOCK, {}, blocks_.front()->Start());
    }
    blocks_.emplace_back(classStaticBlock);
}

ir::ExpressionStatement *GlobalDeclTransformer::CreateAssignmentStatement(ir::ClassProperty *classProperty,
                                                                          ir::Expression *initializer)
{
    auto *ident = util::NodeAllocator::Alloc<ir::Identifier>(allocator_, classProperty->Id()->Name(), allocator_);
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
    // The fields need independent types, but the initializer belongs to the
    // declaration. Evaluate it once in the static block, even for empty patterns.
    auto *source = Gensym(parser_->Context());
    source->SetRange(destructuring->Range());
    if (init != nullptr) {
        auto *temporary = util::NodeAllocator::ForceSetParent<ir::VariableDeclarator>(
            allocator_, ir::VariableDeclaratorFlag::CONST, source, init);
        temporary->SetRange(destructDecl->Range());
        ArenaVector<ir::VariableDeclarator *> declarators(allocator_->Adapter());
        declarators.push_back(temporary);
        auto *statement = util::NodeAllocator::Alloc<ir::VariableDeclaration>(
            allocator_, ir::VariableDeclaration::VariableDeclarationKind::CONST, allocator_, std::move(declarators));
        statement->SetRange(destructDecl->Range());
        result_.initializers.emplace_back(statement);
    }

    uint32_t index = 0;
    for (auto *elem : destructuring->Elements()) {
        auto position = index++;
        if (!elem->IsIdentifier()) {
            continue;
        }
        auto *id = elem->AsIdentifier();
        auto read = [&](ir::Expression *array) {
            auto *number = allocator_->New<ir::NumberLiteral>(lexer::Number(position));
            number->SetRange(id->Range());
            auto *access = util::NodeAllocator::Alloc<ir::MemberExpression>(
                allocator_, array, number, ir::MemberExpressionKind::ELEMENT_ACCESS, true, false);
            access->SetRange(id->Range());
            return access;
        };
        auto *elemInit = init == nullptr ? nullptr : read(init->Clone(allocator_, nullptr)->AsExpression());
        auto typeAnn = id->TypeAnnotation();
        id->SetTsTypeAnnotation(nullptr);
        auto modifiers = varDecl->Modifiers() | destructDecl->Modifiers() | id->Modifiers();
        auto *field = util::NodeAllocator::ForceSetParent<ir::ClassProperty>(
            allocator_, id->Clone(allocator_, nullptr), elemInit, typeAnn, modifiers, allocator_, false);
        field->SetRange(destructDecl->Range());
        field->SetIsTopLevelLexicalDecl();
        if (varDecl->HasAnnotations()) {
            field->SetAnnotations(varDecl->Annotations());
        }

        result_.members.emplace_back(field);
        if (elemInit != nullptr) {
            field->SetIsImmediateInit();
            auto *value = read(source->Clone(allocator_, nullptr));
            result_.initializers.emplace_back(CreateAssignmentStatement(field, value));
        }
    }
}

}  // namespace ark::es2panda::compiler
