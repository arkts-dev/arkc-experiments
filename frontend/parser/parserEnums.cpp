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

#include "parser/parser.h"

#include "generated/diagnostic.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/typeNode.h"
#include "lexer/lexer.h"

#include <utility>

namespace ark::es2panda::parser {

ir::Statement *Parser::ParseEnumDeclaration()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::KEYW_ENUM);
    auto start = Lexer()->GetToken().Start();
    Lexer()->NextToken();
    auto *key = ParseDeclaredTypeName();

    ir::TypeNode *annotation = nullptr;
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON)) {
        auto options = TypeAnnotationParsingOptions::REPORT_ERROR;
        annotation = ParseTypeAnnotation(&options);
    }

    using TT = lexer::TokenType;
    auto const opening = Lexer()->GetToken().Type();
    if (opening != TT::PUNCTUATOR_LEFT_BRACE && !(opening == TT::EOS && key->IsErrorPlaceHolder())) {
        LogError(diagnostic::TOKEN_MISMATCH, {"{", Lexer()->GetToken().ToString()});
    }
    bool const hasOpener = opening == TT::PUNCTUATOR_LEFT_BRACE || opening == TT::PUNCTUATOR_LEFT_PARENTHESIS ||
                           opening == TT::PUNCTUATOR_LEFT_SQUARE_BRACKET;
    if (hasOpener) {
        Lexer()->NextToken(lexer::NextTokenFlags::KEYWORD_TO_IDENT);
    }

    ArenaVector<ir::AstNode *> members(Allocator()->Adapter());
    auto const parseMember = [this, &members](bool &) {
        auto const &token = Lexer()->GetToken();
        if (token.Type() == lexer::TokenType::PUNCTUATOR_COMMA ||
            token.Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
            LogError(diagnostic::EXPECTED_IDENTIFIER_GOT_TOKEN, {token.ToString()});
            if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION)) {
                ParseEnumExpression();
            }
            return false;
        }
        auto *name = ExpectIdentifier(false, true);
        auto *init =
            Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION) ? ParseEnumExpression() : nullptr;
        if (name->IsErrorPlaceHolder()) {
            return false;
        }
        auto *member = AllocNode<ir::TSEnumMember>(name, init, init == nullptr);
        member->SetRange({name->Start(), init == nullptr ? name->End() : init->End()});
        members.push_back(member);
        return true;
    };
    // After a missing brace, keep a plausible first member or leave the next declaration to its owner.
    auto end = Lexer()->GetToken().Start();
    if (hasOpener || opening == TT::LITERAL_IDENT || opening == TT::PUNCTUATOR_RIGHT_BRACE) {
        ParseList(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE, lexer::NextTokenFlags::KEYWORD_TO_IDENT, parseMember, &end,
                  ParseListOptions::ALLOW_TRAILING_SEP);
    }
    auto *decl = AllocNode<ir::TSEnumDeclaration>(
        Allocator(), key, std::move(members),
        ir::TSEnumDeclaration::ConstructorFlags {false, false, InAmbientContext()}, annotation);
    decl->SetRange({start, end});
    return decl;
}

ir::Statement *Parser::ParsePotentialConstEnum(VariableParsingFlags flags)
{
    if ((flags & VariableParsingFlags::CONST) == 0) {
        LogError(diagnostic::EXPECTED_VARIABLE_DECLARATION);
    } else {
        LogError(diagnostic::UNSUPPORTED_CONST_ENUM);
    }
    return ParseEnumDeclaration();
}

ir::Expression *Parser::ParseEnumExpression()
{
    auto start = Lexer()->GetToken().Start();
    if (auto *expression = ParseExpression()) {
        return expression;
    }
    LogError(diagnostic::MISSING_ENUM_INITIALIZER, {}, start);
    auto *recovery = AllocNode<ir::NumberLiteral>(lexer::Number(0));
    recovery->SetRange({start, start});
    return recovery;
}

}  // namespace ark::es2panda::parser
