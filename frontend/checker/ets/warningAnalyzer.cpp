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
#include "checker/types/ets/objectType.h"
#include "generated/diagnostic.h"
#include "generated/options.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "parser/program/program.h"
#include "util/diagnosticEngine.h"
#include "varbinder/binder.h"
#include "warningAnalyzer.h"

#include <unordered_set>

namespace ark::es2panda::checker {

WarningAnalyzer::WarningAnalyzer(Checker *checker, parser::Program *program, const ir::AstNode *node,
                                 util::gen::warnings::Enum warning)
    : program_(program), diagnosticEngine_(checker->DiagnosticEngine())
{
    if (node == nullptr) {
        return;
    }

    switch (warning) {
        case util::gen::warnings::SUGGEST_FINAL:
            SuggestFinal(checker, node);
            break;
        case util::gen::warnings::PROHIBIT_TOP_LEVEL_STATEMENTS:
            WarningsProhibitTopLevelStatements(node);
            break;
        case util::gen::warnings::BOOST_EQUALITY_STATEMENT:
            WarningBoostEqualityStatement(node);
            break;
        case util::gen::warnings::REMOVE_ASYNC:
            WarningRemoveAsync(node);
            break;
        case util::gen::warnings::REMOVE_LAMBDA:
            WarningRemoveLambda(node);
            break;
        default:
            break;
    }
}

void WarningAnalyzer::SuggestFinal(Checker *checker, const ir::AstNode *node)
{
    if (program_->IsDeclarationModule() || checker->IsAnyError()) {
        return;
    }

    // A subclass can be outside the subtree selected for warnings. Use the checked
    // declarations so that type aliases and unrelated methods with the same name work.
    std::unordered_set<const ir::AstNode *> extended;
    std::unordered_set<const ir::ScriptFunction *> overridden;
    program_->Ast()->IterateRecursively([&](const ir::AstNode *child) {
        if (child->IsClassDefinition()) {
            auto *type = child->AsClassDefinition()->TsType();
            if (type != nullptr && type->IsObjectType()) {
                if (auto *base = type->AsObjectType()->SuperType()) {
                    extended.insert(base->GetDeclNode());
                }
            }
        } else if (child->IsMethodDefinition()) {
            auto bases = checker->OverriddenMethods(child->AsMethodDefinition()->Function());
            overridden.insert(bases.begin(), bases.end());
        }
    });

    auto *defaultExport = varbinder::Binder::FindDefaultExport(program_);
    auto suggest = [&](const ir::AstNode *decl) {
        if (!decl->IsClassDeclaration() || program_->NodeContainsNolint(decl, Warnings::SUGGEST_FINAL)) {
            return;
        }
        auto *cls = decl->AsClassDeclaration()->Definition();
        if (cls->IsGlobal() || (defaultExport != nullptr && defaultExport == cls->Ident()->Variable()) ||
            ir::IsExported(decl) || ir::IsDefaultExported(decl) || ir::HasExportAlias(decl) ||
            cls->HasAnyModifier(ir::ModifierFlags::FINAL | ir::ModifierFlags::STATIC | ir::ModifierFlags::DECLARE)) {
            return;
        }
        if (!cls->HasAnyModifier(ir::ModifierFlags::ABSTRACT) && extended.count(cls) == 0) {
            LogWarning(diagnostic::SUGGEST_FINAL_MODIFIER_FOR_CLASS, cls->Ident()->Start());
        }
        for (auto *member : cls->Body()) {
            if (!member->IsMethodDefinition() ||
                member->HasAnyModifier(ir::ModifierFlags::STATIC | ir::ModifierFlags::PRIVATE |
                                       ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::FINAL) ||
                program_->NodeContainsNolint(member, Warnings::SUGGEST_FINAL)) {
                continue;
            }
            auto *method = member->AsMethodDefinition();
            auto *function = method->Function();
            if (!method->IsConstructor() && !function->IsSynthetic() && overridden.count(function) == 0) {
                LogWarning(diagnostic::SUGGEST_FINAL_MODIFIER_FOR_METHOD, method->Id()->Start());
            }
        }
    };
    suggest(node);
    node->IterateRecursively(suggest);
}

void WarningAnalyzer::CheckTopLevelExpressions(const ir::Expression *expression)
{
    if (expression->IsCallExpression()) {
        const auto exprCallee = expression->AsCallExpression()->Callee();
        lexer::SourcePosition pos = exprCallee->Start();
        if (exprCallee->IsMemberExpression()) {
            pos = exprCallee->AsMemberExpression()->Object()->Start();
            LogWarning(diagnostic::PROHIBIT_TOP_LEVEL_STATEMENTS, pos);
        }
    } else if (expression->IsAssignmentExpression()) {
        const auto assignmentExpr = expression->AsAssignmentExpression();
        LogWarning(diagnostic::PROHIBIT_TOP_LEVEL_STATEMENTS, assignmentExpr->Left()->Start());
    }
}

void WarningAnalyzer::CheckProhibitedTopLevelStatements(const ir::Statement *statement)
{
    switch (statement->Type()) {
        case ir::AstNodeType::ARROW_FUNCTION_EXPRESSION:
        case ir::AstNodeType::FUNCTION_DECLARATION:
        case ir::AstNodeType::SCRIPT_FUNCTION:
        case ir::AstNodeType::FUNCTION_TYPE:
        case ir::AstNodeType::IMPORT_NAMESPACE_SPECIFIER:
        case ir::AstNodeType::CLASS_DECLARATION:
        case ir::AstNodeType::CLASS_EXPRESSION:
        case ir::AstNodeType::VARIABLE_DECLARATION:
        case ir::AstNodeType::CLASS_DEFINITION:
        case ir::AstNodeType::CLASS_PROPERTY:
            break;
        default:
            LogWarning(diagnostic::PROHIBIT_TOP_LEVEL_STATEMENTS, statement->Start());
            break;
    }
}

void WarningAnalyzer::WarningsProhibitTopLevelStatements(const ir::AstNode *node)
{
    if (!node->IsClassDeclaration() || program_->NodeContainsNolint(node, Warnings::PROHIBIT_TOP_LEVEL_STATEMENTS)) {
        node->Iterate([&](auto *childNode) { WarningsProhibitTopLevelStatements(childNode); });
        return;
    }

    const auto *classDef = node->AsClassDeclaration()->Definition();
    if (!classDef->IsGlobal()) {
        node->Iterate([&](auto *childNode) { WarningsProhibitTopLevelStatements(childNode); });
        return;
    }

    for (const auto *itBody : classDef->Body()) {
        if (!itBody->IsMethodDefinition() || itBody->AsMethodDefinition()->Id() == nullptr ||
            itBody->AsMethodDefinition()->Id()->Name() != compiler::Signatures::INIT_METHOD) {
            continue;
        }
        const auto *func = itBody->AsMethodDefinition()->Function();
        ES2PANDA_ASSERT(func != nullptr);
        for (const auto *statement : func->Body()->AsBlockStatement()->Statements()) {
            if (program_->NodeContainsNolint(statement, Warnings::PROHIBIT_TOP_LEVEL_STATEMENTS)) {
                continue;
            }

            if (!statement->IsExpressionStatement()) {
                CheckProhibitedTopLevelStatements(statement);
                continue;
            }

            // Rewrite this part after fixing AST issue about tiop-level
            CheckTopLevelExpressions(statement->AsExpressionStatement()->GetExpression());
        }
    }
}

void WarningAnalyzer::WarningBoostEqualityStatement(const ir::AstNode *node)
{
    ES2PANDA_ASSERT(node != nullptr);

    if (node->IsBinaryExpression() && !program_->NodeContainsNolint(node, Warnings::BOOST_EQUALITY_STATEMENT)) {
        const auto binExpr = node->AsBinaryExpression();
        if (binExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_EQUAL ||
            binExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NOT_EQUAL) {
            if (binExpr->Right()->IsNullLiteral() && !binExpr->Left()->IsNullLiteral()) {
                LogWarning(diagnostic::BOOST_EQUALITY_STATEMENT, node->Start());
            }
        }
    }
    node->Iterate([&](auto *childNode) { WarningBoostEqualityStatement(childNode); });
}

void WarningAnalyzer::WarningRemoveAsync(const ir::AstNode *node)
{
    if (node->IsMethodDefinition() && !program_->NodeContainsNolint(node, Warnings::REMOVE_ASYNC)) {
        const auto methodDefinition = node->AsMethodDefinition();
        if (methodDefinition->HasAnyModifier(ir::ModifierFlags::ASYNC)) {
            LogWarning(diagnostic::REPLACE_ASYNC_FUNCTION_WITH_COROUTINE, methodDefinition->Start());
        }
    }
    node->Iterate([&](auto *childNode) { WarningRemoveAsync(childNode); });
}

void WarningAnalyzer::WarningRemoveLambda(const ir::AstNode *node)
{
    ES2PANDA_ASSERT(node != nullptr);

    if (node->IsArrowFunctionExpression() && !program_->NodeContainsNolint(node, Warnings::REMOVE_LAMBDA)) {
        LogWarning(diagnostic::REPLACE_LAMBDA_FUNCTION_WITH_REGULAR_FUNCTION, node->Start());
    }
    node->Iterate([&](auto *childNode) { WarningRemoveLambda(childNode); });
}

void WarningAnalyzer::LogWarning(const diagnostic::DiagnosticKind &diagnostic,
                                 const lexer::SourcePosition &position) const
{
    diagnosticEngine_.LogDiagnostic(diagnostic, util::DiagnosticMessageParams {}, position);
}

}  // namespace ark::es2panda::checker
