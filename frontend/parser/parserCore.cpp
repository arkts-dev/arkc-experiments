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
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classElement.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/objectExpression.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include "parser.h"
#include "parserForwards.h"
#include "parserStatusContext.h"
#include "public/public.h"
#include "util/errorRecovery.h"
#include "varbinder/privateBinding.h"

using namespace std::literals::string_literals;

namespace ark::es2panda::parser {
Parser::Parser(public_lib::Context *ctx, ParserStatus status)
    : context_(ctx->parserProgram, status),
      options_(ctx->options),
      ctx_(ctx),
      importPathManager_(std::make_unique<util::ImportPathManager>(ctx))
{
}

util::DiagnosticEngine &Parser::DiagnosticEngine() const
{
    return *Context()->diagnosticEngine;
}

void Parser::ParseGlobal()
{
    ES2PANDA_ASSERT(Context()->parserProgram == nullptr);
    importPathManager_->SetupGlobalProgram();
    ES2PANDA_ASSERT(Context()->parserProgram != nullptr);
    SetProgram(Context()->parserProgram);
    GetContext().SetProgram(Context()->parserProgram);

    ES2PANDA_ASSERT(Context()->parserProgram == GetProgram());
    auto lexer = InitLexer();

    if (Context()->sourceFile->isModule) {
        context_.Status() |= (ParserStatus::MODULE);
    }

    ParseGlobalImpl();
}

bool Parser::InAmbientContext() const
{
    return GetProgram()->IsDeclarationModule() && Lexer()->IsProgramSource();
}

ExpressionParseFlags Parser::CarryExpressionParserFlag(ExpressionParseFlags origin, ExpressionParseFlags carry)
{
    return static_cast<ExpressionParseFlags>(origin & carry);
}

ExpressionParseFlags Parser::CarryPatternFlags(ExpressionParseFlags flags)
{
    return CarryExpressionParserFlag(flags, ExpressionParseFlags::POTENTIALLY_IN_PATTERN |
                                                ExpressionParseFlags::OBJECT_PATTERN);
}

void Parser::LogIfPrivateIdent(ClassElementDescriptor *desc, const diagnostic::DiagnosticKind &diagnostic,
                               const util::DiagnosticMessageParams &diagnosticParams)
{
    if (desc->isPrivateIdent) {
        LogError(diagnostic, diagnosticParams);
    }
}

// NOLINTNEXTLINE(google-default-arguments)

void Parser::ValidateClassSetter([[maybe_unused]] ClassElementDescriptor *desc,
                                 [[maybe_unused]] const ArenaVector<ir::AstNode *> &properties,
                                 [[maybe_unused]] ir::Expression *propName, ir::ScriptFunction *func)
{
    ValidateGetterSetter(ir::MethodDefinitionKind::SET, func);
}

void Parser::ValidateClassGetter([[maybe_unused]] ClassElementDescriptor *desc,
                                 [[maybe_unused]] const ArenaVector<ir::AstNode *> &properties,
                                 [[maybe_unused]] ir::Expression *propName, ir::ScriptFunction *func)
{
    ValidateGetterSetter(ir::MethodDefinitionKind::GET, func);
}

ir::ClassElement *Parser::ParseClassStaticBlock()
{
    if (InAmbientContext()) {
        LogError(diagnostic::IMPLEMENTATION_IN_AMBIENT_CONTEXT);
    }
    const lexer::SourcePosition &startPos = lexer_->GetToken().Start();

    lexer_->NextToken();  // eat 'static'

    SavedParserContext context(this, ParserStatus::ALLOW_SUPER | ParserStatus::STATIC_BLOCK);
    context_.Status() &= ~(ParserStatus::ASYNC_FUNCTION | ParserStatus::GENERATOR_FUNCTION);

    lexer_->NextToken();  // eat '{'

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());

    ArenaVector<ir::Statement *> statements = ParseStatementList();

    // redundant check -> we have it in parse statements
    // we even do not consume '}' after
    ExpectToken(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE, false);

    auto *body = AllocNode<ir::BlockStatement>(Allocator(), std::move(statements));
    // clang-format off
    auto *func = AllocNode<ir::ScriptFunction>(
        Allocator(), ir::ScriptFunction::ScriptFunctionData {
            body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
            ir::ScriptFunctionFlags::EXPRESSION | ir::ScriptFunctionFlags::STATIC_BLOCK,
            ir::ModifierFlags::STATIC});
    // clang-format on

    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);
    auto *staticBlock = AllocNode<ir::ClassStaticBlock>(funcExpr, Allocator());
    ES2PANDA_ASSERT(staticBlock != nullptr);
    staticBlock->SetRange({startPos, lexer_->GetToken().End()});

    lexer_->NextToken();  // eat '}'

    return staticBlock;
}

void Parser::CreateImplicitConstructor(ArenaVector<ir::AstNode *> &properties, ir::ClassDefinitionModifiers modifiers,
                                       ir::ModifierFlags flags, const lexer::SourcePosition &startLoc)
{
    // A declaration lists the constructors supplied by its implementation.
    if ((flags & ir::ModifierFlags::DECLARE) != 0 || (modifiers & ir::ClassDefinitionModifiers::ANONYMOUS) != 0) {
        return;
    }
    if (std::any_of(properties.begin(), properties.end(), [](const auto *prop) {
            return prop->IsMethodDefinition() && prop->AsMethodDefinition()->IsConstructor();
        })) {
        return;
    }

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    auto *body = AllocNode<ir::BlockStatement>(Allocator(), std::move(statements));
    constexpr auto CTOR = ir::ModifierFlags::CONSTRUCTOR;
    auto sfFlags = ir::ScriptFunctionFlags::CONSTRUCTOR | ir::ScriptFunctionFlags::SYNTHETIC;
    auto *func = AllocNode<ir::ScriptFunction>(
        Allocator(), ir::ScriptFunction::ScriptFunctionData {
                         body, ir::FunctionSignature(nullptr, std::move(params), nullptr), sfFlags, CTOR});

    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);
    auto *key = AllocNode<ir::Identifier>("constructor", Allocator());

    func->SetIdent(key->Clone(Allocator(), nullptr));

    auto *ctor = AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::CONSTRUCTOR, key, funcExpr, CTOR,
                                                 Allocator(), false);
    ES2PANDA_ASSERT(ctor != nullptr);

    const lexer::SourceRange range(startLoc, startLoc);
    ctor->IterateRecursively([&range](ir::AstNode *node) { node->SetRange(range); });
    properties.push_back(ctor);
}

// NOLINTNEXTLINE(google-default-arguments)

Parser::ClassBody Parser::ParseClassBody(ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags flags)
{
    auto savedCtx = SavedStatusContext<ParserStatus::IN_CLASS_BODY>(&context_);

    lexer::SourcePosition startLoc = lexer_->GetToken().Start();
    const auto startOfInnerBody = lexer_->GetToken().End();
    lexer_->NextToken(lexer::NextTokenFlags::KEYWORD_TO_IDENT);

    ir::MethodDefinition *ctor = nullptr;
    ArenaVector<ir::AstNode *> properties(Allocator()->Adapter());

    while (lexer_->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE &&
           lexer_->GetToken().Type() != lexer::TokenType::EOS) {
        if (lexer_->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON)) {
            continue;
        }

        util::ErrorRecursionGuard infiniteLoopBlocker(Lexer());
        ir::AstNode *property = ParseClassElement(properties, flags);
        if (property->IsEmptyStatement()) {  // Error processing.
            continue;
        }

        if (CheckClassElement(property, ctor, properties)) {
            continue;
        }
        properties.push_back(property);
    }

    CreateImplicitConstructor(properties, modifiers, flags, startOfInnerBody);
    const bool hasRightBrace = lexer_->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE;
    lexer::SourcePosition endLoc = lexer_->GetToken().End();
    ExpectToken(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE);
    if (!hasRightBrace) {
        endLoc = lexer_->GetToken().End();
    }
    return {ctor, std::move(properties), lexer::SourceRange {startLoc, endLoc}};
}

ArenaVector<ir::Expression *> Parser::ParseFunctionParams()
{
    ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS);

    ArenaVector<ir::Expression *> params(Allocator()->Adapter());
    bool seenOptional = false;
    auto parseFunc = [this, &params, &seenOptional](bool &) {
        auto *parameter = ParseFunctionParameter();
        if (parameter == nullptr) {
            return false;
        }
        auto *param = parameter->IsParameterExpression() ? parameter->AsParameterExpression() : nullptr;
        const bool optional = param != nullptr && param->IsOptional();
        if (seenOptional && !optional && (param == nullptr || param->RestParameter() == nullptr)) {
            LogError(diagnostic::REQUIRED_PARAM_AFTER_OPTIONAL, {}, parameter->Start());
        }

        if (param != nullptr && param->Ident()->IsReceiver() && !params.empty()) {
            LogError(diagnostic::FUNC_PARAM_THIS_FIRST);
            return false;
        }

        seenOptional |= optional;
        ValidateRestParameter(parameter);
        params.push_back(parameter);
        return true;
    };

    ParseList(lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS, lexer::NextTokenFlags::NONE, parseFunc, nullptr,
              ParseListOptions::ALLOW_TRAILING_SEP);

    return params;
}

FunctionSignature Parser::ParseFunctionSignature(ParserStatus status)
{
    ir::TSTypeParameterDeclaration *typeParamDecl = ParseFunctionTypeParameters();

    // Check if constructor has type parameters
    if ((status & ParserStatus::CONSTRUCTOR_FUNCTION) != 0 && typeParamDecl != nullptr) {
        LogError(diagnostic::CONSTRUCTOR_TYPE_PARAMETERS);
    }

    if (lexer_->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
        auto parameter = (status & ParserStatus::ARROW_FUNCTION) != 0 ? ParseFunctionParameter() : nullptr;
        if (parameter != nullptr) {
            ArenaVector<ir::Expression *> param(Allocator()->Adapter());
            param.push_back(parameter);
            auto res = ir::FunctionSignature(typeParamDecl, std::move(param), nullptr, false);
            return {std::move(res), ir::ScriptFunctionFlags::NONE};
        }
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS);
    }

    FunctionParameterContext funcParamContext(&context_);

    auto params = ParseFunctionParams();

    ir::TypeNode *returnTypeAnnotation = nullptr;
    bool hasReceiver = !params.empty() && params[0]->IsParameterExpression() &&
                       params[0]->AsParameterExpression()->Ident()->IsReceiver();
    if (hasReceiver) {
        SavedParserContext contextAfterParseParams(this, GetContext().Status() | ParserStatus::HAS_RECEIVER);
        returnTypeAnnotation = ParseFunctionReturnType(status);
    } else {
        returnTypeAnnotation = ParseFunctionReturnType(status);
    }

    auto res = ir::FunctionSignature(typeParamDecl, std::move(params), returnTypeAnnotation, hasReceiver);
    return {std::move(res), ir::ScriptFunctionFlags::NONE};
}

ir::SpreadElement *Parser::ParseSpreadElement(ExpressionParseFlags flags)
{
    ES2PANDA_ASSERT(lexer_->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD);
    lexer::SourcePosition startLocation = lexer_->GetToken().Start();
    bool inPattern = (flags & ExpressionParseFlags::MUST_BE_PATTERN) != 0;
    lexer_->NextToken();

    ir::Expression *argument {};
    if (inPattern) {
        argument = ParsePatternElement(ExpressionParseFlags::IN_REST);
        if ((flags & ExpressionParseFlags::OBJECT_PATTERN) != 0 && !argument->IsIdentifier()) {
            LogError(diagnostic::RESTPARAM_ID_IN_DEC_CONTEXT);
        }
    } else {
        argument = ParseExpression(flags);
    }

    auto nodeType = inPattern ? ir::AstNodeType::REST_ELEMENT : ir::AstNodeType::SPREAD_ELEMENT;
    auto *spreadElementNode = AllocNode<ir::SpreadElement>(nodeType, Allocator(), argument);
    ES2PANDA_ASSERT(spreadElementNode != nullptr);
    spreadElementNode->SetRange({startLocation, argument->End()});
    return spreadElementNode;
}

void Parser::CheckRestrictedBinding()
{
    ES2PANDA_ASSERT(lexer_->GetToken().Type() == lexer::TokenType::LITERAL_IDENT);
    CheckRestrictedBinding(lexer_->GetToken().KeywordType());
}

void Parser::CheckRestrictedBinding(lexer::TokenType keywordType)
{
    if (keywordType == lexer::TokenType::KEYW_ARGUMENTS || keywordType == lexer::TokenType::KEYW_EVAL) {
        LogError(diagnostic::EVAL_OR_ARGUMENTS_IN_STRICT_MODE, {}, lexer_->GetToken().Start());
    }
}

void Parser::CheckRestrictedBinding(const util::StringView &ident, const lexer::SourcePosition &pos)
{
    if (ident.Is("eval") || ident.Is("arguments")) {
        LogError(diagnostic::EVAL_OR_ARGUMENTS_IN_STRICT_MODE, {}, pos);
    }
}

void Parser::ValidateLvalueAssignmentTarget(ir::Expression *node)
{
    switch (node->Type()) {
        case ir::AstNodeType::IDENTIFIER: {
            CheckRestrictedBinding(node->AsIdentifier()->Name(), node->Start());
            break;
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            break;
        }
        default: {
            LogError(diagnostic::INVALID_LEFT_SIDE_IN_ASSIGNMENT);
        }
    }
}

void Parser::ValidateArrowParameterBindings(const ir::Expression *node)
{
    switch (node->Type()) {
        case ir::AstNodeType::IDENTIFIER: {
            CheckRestrictedBinding(node->AsIdentifier()->Name(), node->Start());
            break;
        }
        case ir::AstNodeType::OMITTED_EXPRESSION: {
            break;
        }
        case ir::AstNodeType::REST_ELEMENT: {
            ValidateArrowParameterBindings(node->AsRestElement()->Argument());
            break;
        }
        case ir::AstNodeType::PROPERTY: {
            break;
        }
        case ir::AstNodeType::OBJECT_PATTERN: {
            const auto &props = node->AsObjectPattern()->Properties();

            for (auto *it : props) {
                ValidateArrowParameterBindings(it);
            }
            break;
        }
        case ir::AstNodeType::ARRAY_PATTERN: {
            const auto &elements = node->AsArrayPattern()->Elements();

            for (auto *it : elements) {
                ValidateArrowParameterBindings(it);
            }
            break;
        }
        case ir::AstNodeType::ASSIGNMENT_PATTERN: {
            ValidateArrowParameterBindings(node->AsAssignmentPattern()->Left());
            // CC-OFFNXT(G.FMT.06-CPP) project code style
            break;
        }
        default: {
            LogError(diagnostic::UNEXPECTED_ARROWPARAM_ELEMENT);
        }
    }
}

bool Parser::ParsePunctuatorGreaterThan(bool throwError)
{
    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT: {
            Lexer()->BackwardToken(lexer::TokenType::PUNCTUATOR_GREATER_THAN, 1);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT: {
            Lexer()->BackwardToken(lexer::TokenType::PUNCTUATOR_GREATER_THAN, 2U);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT_EQUAL: {
            Lexer()->BackwardToken(lexer::TokenType::PUNCTUATOR_GREATER_THAN, 3U);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN: {
            break;
        }
        default: {
            if (throwError) {
                LogError(diagnostic::EXPECTED_PARAM_GOT_PARAM,
                         {TokenToString(lexer::TokenType::PUNCTUATOR_GREATER_THAN),
                          TokenToString(Lexer()->GetToken().Type())});
            }
            return false;
        }
    }
    Lexer()->NextToken();  // eat `>`
    return true;
}

util::StringView Parser::ParseSymbolIteratorIdentifier() const noexcept
{
    // Duplicate check - just in case of improper call!
    if (lexer_->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        return util::StringView {};
    }

    lexer_->NextToken();
    if (lexer_->GetToken().Type() != lexer::TokenType::LITERAL_IDENT || !lexer_->GetToken().Ident().Is("Symbol")) {
        return util::StringView {};
    }

    lexer_->NextToken();
    if (lexer_->GetToken().Type() != lexer::TokenType::PUNCTUATOR_PERIOD) {
        return util::StringView {};
    }

    lexer_->NextToken();
    if (lexer_->GetToken().Type() != lexer::TokenType::LITERAL_IDENT || !lexer_->GetToken().Ident().Is("iterator")) {
        return util::StringView {};
    }

    lexer_->NextToken();
    if (lexer_->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_SQUARE_BRACKET) {
        return util::StringView {};
    }

    //  Just replace '[Symbol.iterator]` identifier with the standard '$_iterator' name.
    return util::StringView {compiler::Signatures::ITERATOR_METHOD};
}

// 'overload' remains an ordinary identifier. Only reject the obsolete declaration
// when both the name and the opening brace are present.
ir::Statement *Parser::RejectOverloadList()
{
    using TT = lexer::TokenType;
    const auto &token = lexer_->GetToken();
    if (token.Type() != TT::LITERAL_IDENT || !token.Ident().Is("overload")) {
        return nullptr;
    }
    const auto saved = lexer_->Save();
    const auto start = token.Start();
    lexer_->NextToken();
    if (token.NewLine() || (token.Type() != TT::LITERAL_IDENT && token.Type() != TT::KEYW_CONSTRUCTOR) ||
        lexer_->Lookahead() != lexer::LEX_CHAR_LEFT_BRACE) {
        lexer_->Rewind(saved);
        return nullptr;
    }

    LogError(diagnostic::EXPLICIT_OVERLOAD_LIST, {}, start);
    lexer_->NextToken();  // '{'
    lexer_->NextToken();
    while (token.Type() == TT::LITERAL_IDENT || token.Type() == TT::PUNCTUATOR_PERIOD ||
           token.Type() == TT::PUNCTUATOR_COMMA) {
        lexer_->NextToken();
    }
    lexer_->TryEatTokenType(TT::PUNCTUATOR_RIGHT_BRACE);
    return AllocBrokenStatement({start, token.Start()});
}

// The opening bracket was consumed by the member parser. Do not retry its contents as separate declarations.
void Parser::RejectBracketedMember(const lexer::SourcePosition &start)
{
    using TT = lexer::TokenType;
    const auto &token = lexer_->GetToken();
    const bool index = token.Type() == TT::PUNCTUATOR_COLON ||
                       (token.Type() == TT::LITERAL_IDENT && lexer_->Lookahead() == lexer::LEX_CHAR_COLON);
    LogError(index ? diagnostic::INDEX_SIGNATURE : diagnostic::COMPUTED_MEMBER_NAME, {}, start);

    size_t depth = 1;
    while (depth != 0) {
        auto kind = lexer_->GetToken().Type();
        if (kind == TT::EOS || kind == TT::PUNCTUATOR_RIGHT_BRACE || kind == TT::PUNCTUATOR_SEMI_COLON) {
            return;
        }
        if (kind == TT::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
            ++depth;
        } else if (kind == TT::PUNCTUATOR_RIGHT_SQUARE_BRACKET) {
            --depth;
        }
        lexer_->NextToken();
    }

    if (lexer_->TryEatTokenType(TT::PUNCTUATOR_COLON) || lexer_->GetToken().Type() == TT::PUNCTUATOR_LEFT_PARENTHESIS) {
        SkipInvalidTypeTail();
    }
    if (lexer_->TryEatTokenType(TT::PUNCTUATOR_SUBSTITUTION)) {
        ParseExpression();
    } else if (lexer_->GetToken().Type() == TT::PUNCTUATOR_LEFT_BRACE) {
        FunctionContext functionContext(this, ParserStatus::FUNCTION);
        ParseBlockStatement();
    }
}

static bool IsUtilityType(const lexer::Token &token)
{
    return token.Ident().Is(compiler::Signatures::AWAITED_TYPE_NAME) ||
           token.Ident().Is(compiler::Signatures::RETURN_TYPE_TYPE_NAME);
}

ir::Identifier *Parser::ValidateIdentifierAndReportErrors(const lexer::Token &token, bool isUserDefinedType,
                                                          TypeAnnotationParsingOptions options,
                                                          const lexer::SourcePosition &tokenStart)
{
    bool allowTypeParam = (options & TypeAnnotationParsingOptions::ADD_TYPE_PARAMETER_BINDING) != 0;
    if (!allowTypeParam && !IsValidIdentifierName(token)) {
        LogError(diagnostic::PREDEFINED_TYPE_AS_IDENTIFIER, {token.Ident()}, tokenStart);
        lexer_->NextToken();
        return AllocBrokenExpression(tokenStart);
    }
    if (!allowTypeParam && IsUtilityType(token)) {
        LogError(diagnostic::USING_RESERVED_NAME_AS_VARIABLE_OR_TYPE_NAME, {token.Ident()}, tokenStart);
        lexer_->NextToken();
        return AllocBrokenExpression(tokenStart);
    }
    if (token.IsDefinableTypeName() && isUserDefinedType) {
        LogError(diagnostic::NOT_ALLOWED_USER_DEFINED_TYPE);
    }
    return nullptr;
}

ir::Identifier *Parser::ExpectIdentifier([[maybe_unused]] bool isReference, bool isUserDefinedType,
                                         TypeAnnotationParsingOptions options)
{
    auto const &token = lexer_->GetToken();
    auto const tokenType = token.Type();
    auto const tokenStart = token.Start();
    if (auto *errorIdent = ValidateIdentifierAndReportErrors(token, isUserDefinedType, options, tokenStart);
        errorIdent != nullptr) {
        return errorIdent;
    }

    util::StringView tokenName {};

    if (tokenType == lexer::TokenType::LITERAL_IDENT) {
        tokenName = token.Ident();
    } else if (tokenType == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        // Special case for processing of special '[Symbol.iterator]` identifier using in stdlib.
        tokenName = ParseSymbolIteratorIdentifier();
        if (tokenName.Empty()) {
            RejectBracketedMember(tokenStart);
            return AllocBrokenExpression(tokenStart);
        }
    }

    if (tokenName.Empty()) {
        if ((options & TypeAnnotationParsingOptions::REPORT_ERROR) == 0) {
            return nullptr;
        }
        auto const &kind = !token.IsLiteral() && token.IsKeyword() ? diagnostic::HARD_KEYWORD_IDENT
                                                                   : diagnostic::IDENTIFIER_EXPECTED_HERE;
        LogError(kind, {token.ToString()}, tokenStart);
        lexer_->NextToken();
        return AllocBrokenExpression(tokenStart);
    }

    auto *ident = AllocNode<ir::Identifier>(tokenName, Allocator());
    ES2PANDA_ASSERT(ident != nullptr);
    //  NOTE: here actual token can be changed!
    ident->SetRange({tokenStart, lexer_->GetToken().End()});
    lexer_->NextToken();
    return ident;
}

void Parser::ExpectToken(lexer::TokenType tokenType, bool consumeToken)
{
    auto const &token = lexer_->GetToken();
    auto const actualType = token.Type();
    if (actualType == tokenType) {
        if (consumeToken) {
            lexer_->NextToken();
        }
        return;
    }

    if (tokenType != lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::EXPECTED_PARAM_GOT_PARAM, {TokenToString(tokenType), TokenToString(actualType)});
    } else {
        LogError(diagnostic::UNEXPECTED_TOKEN_ID);
    }

    if (!consumeToken) {
        return;
    }

    if (!lexer::Token::IsPunctuatorToken(actualType)) {
        return;
    }

    auto savedPos = lexer_->Save();
    lexer_->NextToken();
    if (lexer_->GetToken().Type() == tokenType) {
        lexer_->NextToken();
        return;
    }

    lexer_->Rewind(savedPos);
}

void Parser::LogUnexpectedToken(lexer::TokenType tokenType)
{
    LogError(diagnostic::UNEXPECTED_TOKEN_PARAM, {TokenToString(tokenType)});
}

void Parser::LogUnexpectedToken(lexer::Token const &token)
{
    if (token.ToString() != ERROR_LITERAL) {
        LogError(diagnostic::UNEXPECTED_TOKEN_PARAM, {token.ToString()});
    }
}

void Parser::LogExpectedToken(lexer::TokenType tokenType)
{
    if (tokenType != lexer::TokenType::LITERAL_IDENT && tokenType != lexer::TokenType::LITERAL_STRING) {
        LogError(diagnostic::UNEXPECTED_TOKEN_EXPECTED_PARAM, {TokenToString(tokenType)});
    } else if (tokenType == lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::UNEXPECTED_TOKEN_ID);
        lexer_->GetToken().SetTokenStr(ERROR_LITERAL);
    } else if (tokenType == lexer::TokenType::LITERAL_STRING) {
        LogError(diagnostic::UNEXPECTED_TOKEN_STRING_LITERAL);
        lexer_->GetToken().SetTokenStr(ERROR_LITERAL);
    }
    lexer_->GetToken().SetTokenType(tokenType);
}

void Parser::LogError(const diagnostic::DiagnosticKind &diagnostic,
                      const util::DiagnosticMessageParams &diagnosticParams, const lexer::SourcePosition &pos)
{
    DiagnosticEngine().LogDiagnostic(diagnostic, diagnosticParams, pos);
}

void Parser::LogError(const diagnostic::DiagnosticKind &diagnostic,
                      const util::DiagnosticMessageParams &diagnosticParams)
{
    LogError(diagnostic, diagnosticParams, lexer_->GetToken().Start());
}

lexer::SourcePosition Parser::GetPositionForDiagnostic() const
{
    return Lexer()->GetToken().Start();
}

bool Parser::TryEatTypeKeyword()
{
    bool res = false;
    auto posBeforeType = Lexer()->Save();
    lexer::LexerPosition posAfterType = posBeforeType;
    if (Lexer()->TryEatTokenKeyword(lexer::TokenType::KEYW_TYPE)) {
        posAfterType = Lexer()->Save();
        res = (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT ||
               Lexer()->GetToken().Type() == lexer::TokenType::KEYW_DEFAULT ||
               Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY ||
               Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
        if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_FROM) {
            Lexer()->NextToken();
            if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_STRING) {
                res = false;
            }
        }
    }

    if (res) {
        Lexer()->Rewind(posAfterType);
    } else {
        Lexer()->Rewind(posBeforeType);
    }
    return res;
}

static void UpdateSourceEndIfNeeded(lexer::Lexer *lexer, lexer::SourcePosition *sourceEnd)
{
    if (sourceEnd != nullptr) {
        *sourceEnd = lexer->GetToken().End();
    }
}

static bool CanRecoverMissingComma(lexer::Lexer *lexer)
{
    auto const &token = lexer->GetToken();
    if (token.NewLine() || !token.IsLiteral()) {
        return false;
    }
    // Require evidence of another list element. A sequence of bare words may be
    // part of an already malformed element or the beginning of a new statement.
    auto next = lexer->Lookahead();
    return next == lexer::LEX_CHAR_COMMA || next == lexer::LEX_CHAR_RIGHT_PAREN ||
           next == lexer::LEX_CHAR_RIGHT_SQUARE || next == lexer::LEX_CHAR_RIGHT_BRACE ||
           next == lexer::LEX_CHAR_COLON || next == lexer::LEX_CHAR_LEFT_SQUARE;
}

bool Parser::ParseList(lexer::TokenType termToken, lexer::NextTokenFlags flags,
                       const std::function<bool(bool &typeKeywordOnSpecifier)> &parseElement,
                       lexer::SourcePosition *sourceEnd, ParseListOptions parseListOptions)
{
    bool success = true;
    bool allowTypeKeyword = (parseListOptions & ParseListOptions::ALLOW_TYPE_KEYWORD) != 0U;
    auto sep = lexer::TokenType::PUNCTUATOR_COMMA;
    bool typeKeywordOnSpecifier = false;
    while (Lexer()->GetToken().Type() != termToken && Lexer()->GetToken().Type() != lexer::TokenType::EOS) {
        // ErrorRecursionGuard is not feasible because we can break without consuming any tokens
        if (allowTypeKeyword && TryEatTypeKeyword()) {
            typeKeywordOnSpecifier = true;
            continue;
        }
        auto savedPos = lexer_->Save();
        auto elemSuccess = parseElement(typeKeywordOnSpecifier);
        // Keep a malformed numeric suffix such as GH in 0xABCDEFGH within one element.
        if (savedPos.GetToken().Type() == lexer::TokenType::LITERAL_NUMBER &&
            savedPos.GetToken().End().index == Lexer()->GetToken().Start().index && Lexer()->GetToken().IsLiteral()) {
            LogUnexpectedToken(Lexer()->GetToken());
            Lexer()->NextToken(flags);
            success = false;
        }
        bool hasSep = false;
        if (Lexer()->GetToken().Type() == sep) {
            Lexer()->NextToken(flags);
            hasSep = true;
        }
        if (!elemSuccess) {
            // list element is invalid
            success = false;
            if (savedPos == lexer_->Save()) {
                lexer_->NextToken();
            }
            continue;
        }
        if (termToken == Lexer()->GetToken().Type()) {
            if (hasSep && (parseListOptions & ParseListOptions::ALLOW_TRAILING_SEP) == 0U) {
                LogError(diagnostic::TRAILING_COMMA_NOT_ALLOWED);
            }
            break;
        }
        if (hasSep) {
            continue;
        }
        LogError(diagnostic::UNEXPECTED_TOKEN_EXPECTED_PARAM_OR_PARAM,
                 {lexer::TokenToString(sep), lexer::TokenToString(termToken)});
        if (savedPos == lexer_->Save() || !CanRecoverMissingComma(Lexer())) {
            UpdateSourceEndIfNeeded(Lexer(), sourceEnd);
            return false;
        }
        success = false;
    }
    UpdateSourceEndIfNeeded(Lexer(), sourceEnd);
    ExpectToken(termToken);
    return success;
}

ir::Identifier *Parser::AllocBrokenExpression(const lexer::SourcePosition &pos)
{
    return AllocBrokenExpression({pos, pos});
}

ir::Identifier *Parser::AllocBrokenExpression(const lexer::SourceRange &range)
{
    auto *node = AllocNode<ir::Identifier>(Allocator());
    ES2PANDA_ASSERT(node != nullptr);
    node->SetRange(range);
    return node;
}

ir::TypeNode *Parser::AllocBrokenType(const lexer::SourcePosition &pos)
{
    return AllocBrokenType({pos, pos});
}

ir::TypeNode *Parser::AllocBrokenType(const lexer::SourceRange &range)
{
    auto node = AllocNode<ir::BrokenTypeNode>(Allocator());
    ES2PANDA_ASSERT(node != nullptr);
    node->SetRange(range);
    return node;
}

ArenaAllocator *Parser::Allocator() const
{
    return ctx_->Allocator();
}

}  // namespace ark::es2panda::parser

namespace ark::es2panda::parser {
ir::ScriptFunction *Parser::ParseFunctionCommon(ParserStatus newStatus)
{
    FunctionContext functionContext(this, newStatus | ParserStatus::FUNCTION | ParserStatus::ALLOW_NEW_TARGET);

    lexer::SourcePosition startLoc = lexer_->GetToken().Start();

    auto [signature, throw_marker] = ParseFunctionSignature(newStatus);

    auto [letDeclare, body, endLoc, isOverload] = ParseFunctionBody(signature.Params(), newStatus, context_.Status());

    if (isOverload) {
        functionContext.AddFlag(ir::ScriptFunctionFlags::OVERLOAD);
    }

    if ((GetContext().Status() & ParserStatus::FUNCTION_HAS_RETURN_STATEMENT) != 0) {
        functionContext.AddFlag(ir::ScriptFunctionFlags::HAS_RETURN);
        GetContext().Status() &= ~ParserStatus::FUNCTION_HAS_RETURN_STATEMENT;
    }

    functionContext.AddFlag(throw_marker);
    auto *funcNode = AllocNode<ir::ScriptFunction>(
        Allocator(),
        ir::ScriptFunction::ScriptFunctionData {body,
                                                std::move(signature),     // CC-OFFNXT(G.FMT.02-CPP) project code style
                                                functionContext.Flags(),  // CC-OFFNXT(G.FMT.02-CPP) project code style
                                                {}});                     // CC-OFF(G.FMT.02-CPP) project code style
    ES2PANDA_ASSERT(funcNode != nullptr);

    funcNode->SetRange({startLoc, endLoc});

    return funcNode;
}
}  // namespace ark::es2panda::parser
