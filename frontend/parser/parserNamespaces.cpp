/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "ir/astNodeFlags.h"
#include "ir/statement.h"
#include "parser.h"
#include "parser/parserStatusContext.h"
#include "lexer/lexer.h"
#include "ir/astNode.h"
#include "ir/ets/module.h"
#include "ir/expressions/identifier.h"
#include "parser/program/program.h"
#include "util/errorRecovery.h"
#include "generated/diagnostic.h"

namespace ark::es2panda::parser {

using namespace std::literals::string_literals;

ir::Module *Parser::ParseNamespaceStatement(ir::ModifierFlags memberModifiers)
{
    auto savedCtx = SavedStatusContext<ParserStatus::IN_NAMESPACE>(&GetContext());

    constexpr auto modifiers = ir::ModifierFlags::EXPORT | ir::ModifierFlags::DEFAULT_EXPORT | ir::ModifierFlags::DECLARE;
    return ParseNamespace(ir::ModifierFlags {memberModifiers & modifiers})->AsModule();
}

ir::Statement *Parser::ParseNamespace(ir::ModifierFlags flags)
{
    if ((GetContext().Status() & ParserStatus::IN_NAMESPACE) == 0) {
        LogError(diagnostic::MISPLACED_NAMESPACE);
    }
    ir::Module *ns = ParseNamespaceImp(flags);
    ES2PANDA_ASSERT(ns != nullptr);
    return ns;
}

ir::Module *Parser::ParseNamespaceImp(ir::ModifierFlags flags)
{
    auto nsStart = Lexer()->GetToken().Start();
    Lexer()->NextToken();
    auto *result = AllocNode<ir::Module>(Allocator(), ArenaVector<ir::Statement *>(Allocator()->Adapter()),
                                         ExpectIdentifier(), ir::ModuleFlag::NAMESPACE, nullptr);
    ir::Module *parent = result;
    ir::Module *child = nullptr;
    auto prefixSize = declarationPrefix_.size();
    const bool indexed = GetProgram()->Declarations() != nullptr;
    if (indexed) {
        declarationPrefix_.append(result->Ident()->Name().Utf8()).push_back('.');
    }
    while (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD) {
        Lexer()->NextToken();
        auto start = Lexer()->GetToken().Start();
        child = AllocNode<ir::Module>(Allocator(), ArenaVector<ir::Statement *>(Allocator()->Adapter()),
                                      ExpectIdentifier(), ir::ModuleFlag::NAMESPACE, nullptr);
        child->SetParent(parent);
        child->SetRange({start, Lexer()->GetToken().Start()});
        child->AddModifiers(ir::ModifierFlags::EXPORT);
        if ((flags & ir::ModifierFlags::DECLARE) != 0) {
            child->AddModifiers(ir::ModifierFlags::DECLARE);
        }
        parent->AddStatement(child);
        parent = child;
        if (indexed) {
            declarationPrefix_.append(child->Ident()->Name().Utf8()).push_back('.');
        }
    }
    auto statements = this->ParseNamespaceBlockStatements();
    declarationPrefix_.resize(prefixSize);
    auto nsEnd = Lexer()->GetToken().End();
    Lexer()->NextToken();
    if (child != nullptr) {
        child->SetNamespaceChainLastNode();
        child->SetStatements(std::move(statements));
    } else {
        result->SetNamespaceChainLastNode();
        result->SetStatements(std::move(statements));
    }
    result->AddModifiers(flags);
    result->SetRange({nsStart, nsEnd});
    return result;
}

ArenaVector<ir::Statement *> Parser::ParseNamespaceBlockStatements()
{
    ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    while (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE) {
        util::ErrorRecursionGuard infiniteLoopBlocker(Lexer());
        if (SkipIndexedDeclaration()) {
            continue;
        }
        if (Lexer()->GetToken().Type() == lexer::TokenType::EOS) {
            LogError(diagnostic::UNEXPECTED_TOKEN);
            break;
        }
        if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON)) {
            continue;
        }
        auto status = GetContext().Status();
        auto st = ParseTopLevelStatement();
        GetContext().Status() = status;
        statements.emplace_back(st);
    }
    return statements;
}

}  // namespace ark::es2panda::parser
