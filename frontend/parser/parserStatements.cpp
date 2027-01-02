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

#include "generated/diagnostic.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/ets/module.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/tryStatement.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "lexer/lexer.h"
#include "parser.h"
#include "parser/parserFlags.h"
#include "util/errorRecovery.h"
#include "util/es2pandaMacros.h"
#include "util/importPathManager.h"

namespace ark::es2panda::parser {
class FunctionContext;

using namespace std::literals::string_literals;

ArenaVector<ir::Statement *> Parser::ParseTopLevelStatements()
{
    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    while (Lexer()->GetToken().Type() != lexer::TokenType::EOS) {
        util::ErrorRecursionGuard infiniteLoopBlocker(Lexer());

        if (SkipIndexedDeclaration() || ParseIndexedRequest() ||
            Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON)) {
            continue;
        }
        auto stmt = ParseTopLevelStatement();
        if (stmt != nullptr) {
            statements.emplace_back(stmt);
        }
    }

    return statements;
}

static ir::Statement *ValidateExportableStatement(Parser *parser, ir::Statement *stmt,
                                                  ark::es2panda::ir::ModifierFlags memberModifiers,
                                                  lexer::SourcePosition pos)
{
    if (stmt != nullptr) {
        if (stmt->IsModule()) {
            return stmt;
        }
        if (stmt->IsAnnotationDeclaration()) {
            if ((memberModifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U) {
                parser->LogError(diagnostic::DEFAULT_EXPORT_OF_ANNOTATION, {}, stmt->Start());
            }
        }
        stmt->AddModifiers(memberModifiers);
    } else {
        if ((memberModifiers & (ir::ModifierFlags::EXPORT | ir::ModifierFlags::DEFAULT_EXPORT)) != 0U) {
            parser->LogError(diagnostic::EXPORT_OF_NON_DECLARATION, {}, pos);
        }
    }

    return stmt;
}
bool Parser::IsExportedDeclaration(ir::ModifierFlags memberModifiers)
{
    return (memberModifiers & ir::ModifierFlags::EXPORTED) != 0U;
}

bool Parser::IsInitializerBlockStart() const
{
    if (Lexer()->GetToken().Type() != lexer::TokenType::KEYW_STATIC) {
        return false;
    }

    auto savedPos = Lexer()->Save();
    Lexer()->NextToken();
    const bool validStart = Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE &&
                            ((GetContext().Status() & ParserStatus::IN_NAMESPACE) != 0 ||
                             GetProgram()->HasModuleDeclaration());
    Lexer()->Rewind(savedPos);
    return validStart;
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, G.FUD.05) solid logic, big switch case
ir::Statement *Parser::ParseTopLevelDeclStatement(StatementParsingFlags flags)
{
    auto [memberModifiers, startLoc] = ParseMemberModifiers();

    if (CheckAccessorDeclaration(memberModifiers)) {
        return ValidateExportableStatement(this, ParseTopLevelAccessor(memberModifiers), memberModifiers, startLoc);
    }

    ir::Statement *result = nullptr;
    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::KEYW_FUNCTION: {
            result = ParseFunctionDeclaration(false, memberModifiers);
            break;
        }
        case lexer::TokenType::KEYW_CONST:
            memberModifiers |= ir::ModifierFlags::CONST;
            if (InAmbientContext() && (memberModifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U &&
                (GetContext().Status() & ParserStatus::IN_NAMESPACE) == 0U) {
                result = ParseVariableDeclaration(VariableParsingFlags::CONST | VariableParsingFlags::DEFAULT_EXPORT);
                ConsumeSemicolon(result);
                break;
            }
            [[fallthrough]];
        case lexer::TokenType::KEYW_LET:
            result = ParseStatement(flags);
            break;
        case lexer::TokenType::KEYW_STATIC:
        case lexer::TokenType::KEYW_ABSTRACT:
        case lexer::TokenType::KEYW_FINAL:
        case lexer::TokenType::KEYW_ENUM:
        case lexer::TokenType::KEYW_INTERFACE:
        case lexer::TokenType::KEYW_CLASS:
            result = ParseTypeDeclaration(IsInitializerBlockStart());
            break;
        case lexer::TokenType::PUNCTUATOR_AT:
            result = ParseTopLevelAnnotation(memberModifiers);
            break;
        case lexer::TokenType::LITERAL_IDENT: {
            if (StartsNamedDeclaration(lexer::TokenType::KEYW_NAMESPACE)) {
                result = ParseNamespaceStatement(memberModifiers);
            } else {
                result = ParseIdentKeyword();
            }
            if (result == nullptr && (memberModifiers & (ir::ModifierFlags::EXPORTED)) != 0U) {
                return ParseExport(startLoc, memberModifiers);
            }
            break;
        }
        default: {
        }
    }

    if (result != nullptr) {
        result->SetStart(startLoc);
    }
    if (result == nullptr && IsExportedDeclaration(memberModifiers)) {
        return ParseExport(startLoc, memberModifiers);
    }

    return ValidateExportableStatement(this, result, memberModifiers, startLoc);
}

ir::Statement *Parser::ParseTopLevelStatement()
{
    const auto flags = StatementParsingFlags::ALLOW_LEXICAL;

    auto result = ParseTopLevelDeclStatement(flags);
    if (result == nullptr) {
        if (InAmbientContext()) {
            LogError(diagnostic::IMPLEMENTATION_IN_AMBIENT_CONTEXT);
        }
        result = ParseStatement(flags);
    }
    return result;
}

ir::Statement *Parser::FinishInitModuleStatement(ir::ExpressionStatement *statement)
{
    auto *call = statement->GetExpression()->AsCallExpression();
    if (!call->Callee()->IsIdentifier() || call->IsOptional() || call->TypeParams() != nullptr) {
        return statement;
    }
    const auto &args = call->Arguments();
    if (args.size() != 1 || !args.front()->IsStringLiteral() || call->TrailingLambda() != nullptr) {
        LogError(diagnostic::INVALID_INIT_MODULE_ARGUMENT, {}, call->Start());
        return AllocBrokenStatement(call->Range());
    }

    auto *target = GetImportPathManager()->ResolveImport(GetProgram(), *args.front());
    ES2PANDA_ASSERT(target != nullptr || DiagnosticEngine().IsAnyError());
    moduleInitializations_.push_back({statement, target});
    return statement;
}

ir::Statement *Parser::ParseAnnotationsInStatement(StatementParsingFlags flags)
{
    EatLeadingAtForAnnotation();

    auto annotations = ParseAnnotations(false);
    auto savePos = Lexer()->GetToken().Start();
    ir::Statement *result = ParseStatement(flags);
    if (result != nullptr) {
        ApplyAnnotationsToNode(result, std::move(annotations), savePos);
    }
    return result;
}

ArenaVector<ir::Statement *> Parser::ParseTopLevelDeclaration()
{
    auto topStatements = ParseTopLevelStatements();
    Lexer()->NextToken();
    return topStatements;
}

bool Parser::ValidateLabeledStatement(lexer::TokenType type)
{
    if (type != lexer::TokenType::KEYW_DO && type != lexer::TokenType::KEYW_WHILE &&
        type != lexer::TokenType::KEYW_FOR && type != lexer::TokenType::KEYW_SWITCH) {
        LogError(diagnostic::MISSING_LOOP_AFTER_LABEL, {}, Lexer()->GetToken().Start());
        return false;
    }

    return true;
}

bool Parser::ValidateForInStatement()
{
    LogError(diagnostic::UNSUPPORTED_FOR_IN);
    return false;
}

ir::Statement *Parser::ParseDebuggerStatement()
{
    LogError(diagnostic::UNSUPPORTED_DEBUGGER_STATEMENT);
    return AllocBrokenStatement(Lexer()->GetToken().Loc());
}

ir::Statement *Parser::ParseFunctionStatement([[maybe_unused]] const StatementParsingFlags flags)
{
    ES2PANDA_ASSERT((flags & StatementParsingFlags::GLOBAL) == 0);
    LogError(diagnostic::NESTED_FUNCTION_DECLARATION);
    ParseFunctionDeclaration(false, ir::ModifierFlags::NONE);
    return AllocBrokenStatement(Lexer()->GetToken().Loc());
}

ir::Statement *Parser::ParseTryStatement()
{
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat the 'try' keyword

    ir::BlockStatement *body = ParseBlockStatement();

    ArenaVector<ir::CatchClause *> catchClauses(Allocator()->Adapter());

    while (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_CATCH) {
        catchClauses.push_back(ParseCatchClause());
    }

    ir::BlockStatement *finalizer = nullptr;
    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_FINALLY) {
        Lexer()->NextToken();  // eat 'finally' keyword

        finalizer = ParseBlockStatement();
    }

    if (catchClauses.empty() && finalizer == nullptr) {
        LogError(diagnostic::MISSING_CATCH_OR_FINALLY, {}, startLoc);
        return AllocBrokenStatement(startLoc);
    }

    lexer::SourcePosition endLoc = finalizer != nullptr ? finalizer->End() : catchClauses.back()->End();

    auto *tryStatement = AllocNode<ir::TryStatement>(body, std::move(catchClauses), finalizer);
    ES2PANDA_ASSERT(tryStatement != nullptr);
    tryStatement->SetRange({startLoc, endLoc});
    ConsumeSemicolon(tryStatement);

    return tryStatement;
}

// NOLINTNEXTLINE(google-default-arguments)
ir::Statement *Parser::ParseClassStatement([[maybe_unused]] StatementParsingFlags flags,
                                           ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags modFlags)
{
    modFlags |= ParseClassModifiers();
    const auto &rangeClass = Lexer()->GetToken().Loc();
    const auto *kind = Lexer()->GetToken().Type() == lexer::TokenType::KEYW_CLASS ? "Class" : "Type";
    LogError(diagnostic::MISPLACED_TYPE_DECLARATION, {kind}, rangeClass.start);
    // Try to parse class and drop the result.
    ParseClassDeclaration(modifiers | ir::ClassDefinitionModifiers::ID_REQUIRED |
                              ir::ClassDefinitionModifiers::CLASS_DECL | ir::ClassDefinitionModifiers::LOCAL,
                          modFlags);
    return AllocBrokenStatement(rangeClass);
}

// NOLINTNEXTLINE(google-default-arguments)
ir::Statement *Parser::ParseStructStatement([[maybe_unused]] StatementParsingFlags flags,
                                            ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags modFlags)
{
    const auto &rangeStruct = Lexer()->GetToken().Loc();
    LogError(diagnostic::MISPLACED_TYPE_DECLARATION, {"Struct"}, rangeStruct.start);
    // Try to parse struct and drop the result.
    ParseClassDeclaration(modifiers | ir::ClassDefinitionModifiers::ID_REQUIRED |
                              ir::ClassDefinitionModifiers::CLASS_DECL | ir::ClassDefinitionModifiers::LOCAL,
                          modFlags);
    return AllocBrokenStatement(rangeStruct);
}

ir::Statement *Parser::ParseInterfaceStatement([[maybe_unused]] StatementParsingFlags flags)
{
    auto &rangeClass = Lexer()->GetToken().Loc();
    LogError(diagnostic::MISPLACED_TYPE_DECLARATION, {"Interface"}, Lexer()->GetToken().Start());
    ParseInterfaceDeclaration(false);
    return AllocBrokenStatement(rangeClass);
}

ir::Statement *Parser::ParseEnumStatement([[maybe_unused]] StatementParsingFlags flags)
{
    auto &rangeClass = Lexer()->GetToken().Loc();
    LogError(diagnostic::MISPLACED_TYPE_DECLARATION, {"Enum"}, Lexer()->GetToken().Start());
    ParseEnumDeclaration();
    return AllocBrokenStatement(rangeClass);
}

ir::Statement *Parser::ParseTypeAliasStatement()
{
    auto &rangeClass = Lexer()->GetToken().Loc();
    lexer::SourcePosition start = rangeClass.start;
    if (ParseTypeAliasDeclaration() == nullptr) {
        return nullptr;
    }
    LogError(diagnostic::MISPLACED_TYPE_DECLARATION, {"Type alias"}, start);
    return AllocBrokenStatement(rangeClass);
}

}  // namespace ark::es2panda::parser
