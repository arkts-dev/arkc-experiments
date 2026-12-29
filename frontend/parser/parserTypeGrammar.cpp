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
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/yieldExpression.h"
#include "ir/statement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsModuleBlock.h"
#include "ir/ts/tsModuleDeclaration.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeAssertion.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/keywordsUtil.h"
#include "lexer/lexer.h"
#include "parser.h"
#include "parser/parserStatusContext.h"
#include "util/errorRecovery.h"
#include "varbinder/privateBinding.h"

namespace ark::es2panda::parser {

// NOLINTNEXTLINE(google-default-arguments)

bool Parser::IsNamespaceDecl()
{
    if (Lexer()->GetToken().KeywordType() != lexer::TokenType::KEYW_NAMESPACE) {
        return false;
    }
    auto savedPos = Lexer()->Save();
    Lexer()->NextToken();
    // namespace is a soft keyword, so it can be used as an identifier outside declarations
    // If followed by an identifier (literal or keyword), it's treated as a declaration
    // Using keywords as identifiers is invalid, but that error is handled later during parsing
    bool isNamespaceDecl =
        Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT || Lexer()->GetToken().IsKeyword();
    Lexer()->Rewind(savedPos);
    return isNamespaceDecl;
}

ir::Statement *Parser::ParsePotentialExpressionStatement(StatementParsingFlags flags)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT);

    switch (Lexer()->GetToken().KeywordType()) {
        case lexer::TokenType::KEYW_TYPE: {
            const auto maybeAlias = ParseTypeAliasStatement();
            if (maybeAlias != nullptr) {
                return maybeAlias;
            }
            break;
        }
        case lexer::TokenType::KEYW_ABSTRACT: {
            Lexer()->NextToken();  // eat abstract keyword

            if (Lexer()->GetToken().Type() != lexer::TokenType::KEYW_CLASS) {
                LogError(diagnostic::ABSTRACT_METHODS_ONLY_IN_ABSTRACT_CLASS);
                if (Lexer()->GetToken().IsKeyword()) {
                    return ParseExpressionStatement(flags);
                }
                Lexer()->GetToken().SetTokenType(lexer::TokenType::KEYW_CLASS);
            }

            return ParseClassStatement(flags, ir::ClassDefinitionModifiers::NONE, ir::ModifierFlags::ABSTRACT);
        }
        case lexer::TokenType::KEYW_GLOBAL: {
            return ParseModuleDeclaration();
        }
        case lexer::TokenType::KEYW_NAMESPACE: {
            if (InAmbientContext() || IsNamespaceDecl()) {
                return ParseNamespace(ir::ModifierFlags::NONE);
            }
            [[fallthrough]];
        }
        default: {
            break;
        }
    }
    return ParseExpressionStatement(flags);
}

ir::TSTypeAssertion *Parser::ParseTypeAssertion()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN);
    lexer::SourcePosition start = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat '<'

    TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
    ir::TypeNode *typeAnnotation = ParseTypeAnnotation(&options);

    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_GREATER_THAN) {
        return nullptr;
    }

    Lexer()->NextToken();  // eat '>'
    ir::Expression *expression = ParseExpression();
    if (expression == nullptr) {
        return nullptr;
    }
    auto *typeAssertion = AllocNode<ir::TSTypeAssertion>(typeAnnotation, expression);
    ES2PANDA_ASSERT(typeAssertion != nullptr);
    typeAssertion->SetRange({start, Lexer()->GetToken().End()});

    return typeAssertion;
}

// NOLINTNEXTLINE(google-default-arguments)
ir::Statement *Parser::ParseModuleDeclaration([[maybe_unused]] StatementParsingFlags flags)
{
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    GetContext().Status() |= ParserStatus::MODULE;

    return ParseAmbientExternalModuleDeclaration(startLoc);
}

ir::ArrowFunctionExpression *Parser::ParseGenericArrowFunction()
{
    ArrowFunctionContext arrowFunctionContext(this, false);

    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN);
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();

    auto typeParamDeclOptions = TypeAnnotationParsingOptions::REPORT_ERROR;
    ir::TSTypeParameterDeclaration *typeParamDecl = ParseTypeParameterDeclaration(&typeParamDeclOptions);

    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
        return nullptr;
    }

    FunctionParameterContext funcParamContext(&GetContext());
    auto params = ParseFunctionParams();

    ParserStatus arrowStatus = ParserStatus::NO_OPTS;
    if (std::any_of(params.begin(), params.end(), [](const auto *param) { return !param->IsIdentifier(); })) {
        arrowStatus = ParserStatus::HAS_COMPLEX_PARAM;
    }

    ir::TypeNode *returnTypeAnnotation = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_COLON) {
        Lexer()->NextToken();  // eat ':'
        TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
        returnTypeAnnotation = ParseTypeAnnotation(&options);
    }

    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_ARROW) {
        return nullptr;
    }

    ArrowFunctionDescriptor desc(std::move(params), startLoc, arrowStatus);

    return ParseArrowFunctionExpressionBody(&arrowFunctionContext, &desc, typeParamDecl, returnTypeAnnotation);
}

ir::TSModuleDeclaration *Parser::ParseAmbientExternalModuleDeclaration(const lexer::SourcePosition &startLoc)
{
    bool isGlobal = false;
    ir::Expression *name = nullptr;

    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_GLOBAL) {
        isGlobal = true;
        name = AllocNode<ir::Identifier>(Lexer()->GetToken().Ident(), Allocator());
    } else {
        ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_STRING);

        if (!InAmbientContext()) {
            LogError(diagnostic::ONLY_AMBIENT_MODULES_QUOTED_NAMES);
        }

        name = AllocNode<ir::StringLiteral>(Lexer()->GetToken().String());
    }
    ES2PANDA_ASSERT(name != nullptr);
    name->SetRange(Lexer()->GetToken().Loc());

    Lexer()->NextToken();

    ir::Statement *body = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        body = ParseTsModuleBlock();
    } else if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_SEMI_COLON) {
        Lexer()->NextToken();
    } else {
        // test exists for ts extension only
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_SEMI_COLON);
        Lexer()->NextToken();
    }

    auto *moduleDecl = AllocNode<ir::TSModuleDeclaration>(Allocator(), name, body,
                                                          ir::TSModuleDeclaration::ConstructorFlags {isGlobal, true});
    ES2PANDA_ASSERT(moduleDecl != nullptr);
    moduleDecl->SetRange({startLoc, Lexer()->GetToken().End()});

    return moduleDecl;
}

ir::TSModuleBlock *Parser::ParseTsModuleBlock()
{
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
    }

    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    Lexer()->NextToken();
    auto statements = ParseStatementList();

    auto *blockNode = AllocNode<ir::TSModuleBlock>(std::move(statements));
    ES2PANDA_ASSERT(blockNode != nullptr);
    blockNode->SetRange({startLoc, Lexer()->GetToken().End()});

    ExpectToken(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE);
    return blockNode;
}

bool Parser::ParseHeritageSeparator(lexer::SourcePosition const &elementStart)
{
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COMMA)) {
        return true;
    }

    auto const &token = Lexer()->GetToken();
    if (token.Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE || token.Type() == lexer::TokenType::EOS) {
        return false;
    }
    // Only another type name is evidence for a missing comma. Leave the
    // opening brace to the body parser, even after a malformed element.
    bool const consumed = token.Start().index != elementStart.index;
    if (consumed && token.Type() == lexer::TokenType::LITERAL_IDENT && !token.NewLine()) {
        LogError(diagnostic::UNEXPECTED_TOKEN_EXPECTED_PARAM, {","});
        return true;
    }
    if (Lexer()->Lookahead() == lexer::LEX_CHAR_LEFT_BRACE) {
        if (consumed) {
            LogUnexpectedToken(token);
        }
        Lexer()->NextToken();
    }
    return false;
}

ArenaVector<ir::TSInterfaceHeritage *> Parser::ParseInterfaceExtendsClause()
{
    Lexer()->NextToken();  // eat extends keyword

    ArenaVector<ir::TSInterfaceHeritage *> extends(Allocator()->Adapter());

    while (true) {
        auto const start = Lexer()->GetToken().Start();
        auto *typeReference = ParseInterfaceExtendsElement();
        ES2PANDA_ASSERT(typeReference != nullptr);
        auto *heritage = AllocNode<ir::TSInterfaceHeritage>(typeReference);
        ES2PANDA_ASSERT(heritage != nullptr);
        heritage->SetRange(typeReference->Range());
        extends.push_back(heritage);
        if (!ParseHeritageSeparator(start)) {
            break;
        }
    }

    return extends;
}

ir::TSTypeParameterDeclaration *Parser::ParseFunctionTypeParameters()
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN) {
        auto options = TypeAnnotationParsingOptions::REPORT_ERROR;
        return ParseTypeParameterDeclaration(&options);
    }

    return nullptr;
}

ArenaVector<ir::AstNode *> Parser::ParseTypeLiteralOrInterfaceBody()
{
    ArenaVector<ir::AstNode *> members(Allocator()->Adapter());

    while (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE &&
           Lexer()->GetToken().Type() != lexer::TokenType::EOS) {
        util::ErrorRecursionGuard infiniteLoopBlocker(Lexer());

        ir::AstNode *member = ParseTypeLiteralOrInterfaceMember();
        if (member->IsEmptyStatement()) {
            continue;
        }
        if (member->IsMethodDefinition() && member->AsMethodDefinition()->Function() != nullptr &&
            member->AsMethodDefinition()->Function()->IsOverload() &&
            member->AsMethodDefinition()->Function()->Body() != nullptr) {
            continue;
        }

        auto const &token = Lexer()->GetToken();
        auto const separator = [&token] {
            return token.Type() == lexer::TokenType::PUNCTUATOR_COMMA ||
                   token.Type() == lexer::TokenType::PUNCTUATOR_SEMI_COLON;
        };
        bool const broken = member->IsExpression() && member->AsExpression()->IsBrokenExpression();
        if (!broken) {
            members.push_back(member);
        }
        if (token.Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE || token.Type() == lexer::TokenType::EOS) {
            break;
        }
        if (member->IsMethodDefinition()) {
            if (token.Type() == lexer::TokenType::PUNCTUATOR_SEMI_COLON) {
                member->SetEnd(token.End());
            } else if (!token.NewLine()) {
                LogUnexpectedToken(token);
                if (token.Type() == lexer::TokenType::LITERAL_IDENT) {
                    continue;
                }
            }
        } else if (!broken && !separator() && !token.NewLine()) {
            if (token.Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
                LogError(diagnostic::INTERFACE_MEMBER_INIT_NOT_ALLOWED);
            } else {
                LogError(diagnostic::UNEXPECTED_TOKEN_EXPECTED_PARAM, {","});
                if (token.Type() == lexer::TokenType::LITERAL_IDENT) {
                    continue;
                }
            }
        }
        // Keep the real separator and the next declaration intact.
        while (!separator() && !token.NewLine() && token.Type() != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE &&
               token.Type() != lexer::TokenType::EOS) {
            Lexer()->NextToken();
        }
        if (separator()) {
            Lexer()->NextToken(lexer::NextTokenFlags::KEYWORD_TO_IDENT);
        }
    }

    return members;
}

ArenaVector<ir::AstNode *> Parser::ParseTypeLiteralOrInterface()
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_IMPLEMENTS) {
        LogError(diagnostic::INTERFACE_DEC_IMPLEMENTS);
        Lexer()->NextToken();         // eat 'implements'
        ParseClassImplementClause();  // Try to parse implements, but drop the result;
    }

    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        if (Lexer()->GetToken().Type() == lexer::TokenType::EOS) {
            LogError(diagnostic::UNEXPECTED_TOKEN_EXPECTED_PARAM, {"{"});
            return ArenaVector<ir::AstNode *>(Allocator()->Adapter());
        }
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
    }

    Lexer()->NextToken(lexer::NextTokenFlags::KEYWORD_TO_IDENT);  // eat '{'

    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_OVERRIDE) {
        LogError(diagnostic::OVERRIDE_IN_INTERFACE);
        Lexer()->NextToken();  // eat 'override'
    }

    auto members = ParseTypeLiteralOrInterfaceBody();

    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE) {
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE);
    }

    return members;
}

// NOLINTNEXTLINE(google-default-arguments)

//  Auxiliary method to reduce the size of functions.
ir::TSTypeParameterDeclaration *Parser::ParseTypeParameterDeclarationImpl(TypeAnnotationParsingOptions *options)
{
    ArenaVector<ir::TSTypeParameter *> params(Allocator()->Adapter());
    bool seenDefault = false;
    size_t requiredParams = 0U;

    while (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_GREATER_THAN) {
        auto newOptions = *options | TypeAnnotationParsingOptions::ADD_TYPE_PARAMETER_BINDING;
        ir::TSTypeParameter *currentParam = ParseTypeParameter(&newOptions);

        if (currentParam == nullptr) {
            // Maybe error processing.
            return nullptr;
        }

        if (currentParam->DefaultType() != nullptr) {
            seenDefault = true;
        } else if (seenDefault) {
            LogError(diagnostic::REQUIRED_TYPE_PARAM_AFTER_OPTIONAL);
        } else {
            requiredParams++;
        }

        params.push_back(currentParam);

        if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_COMMA) {
            break;
        }

        Lexer()->NextToken();
    }

    if (params.empty()) {
        LogError(diagnostic::TYPE_PARAM_LIST_EMPTY);
    }

    return AllocNode<ir::TSTypeParameterDeclaration>(std::move(params), requiredParams);
}

ir::TSTypeParameterDeclaration *Parser::ParseTypeParameterDeclaration(TypeAnnotationParsingOptions *options)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN);

    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat '<'

    auto *typeParamDecl = ParseTypeParameterDeclarationImpl(options);
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_GREATER_THAN) {
        if ((*options & TypeAnnotationParsingOptions::REPORT_ERROR) == 0) {
            return nullptr;
        }
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_GREATER_THAN);
    }

    lexer::SourcePosition endLoc = Lexer()->GetToken().End();
    Lexer()->NextToken();  // eat '>'

    if (typeParamDecl != nullptr) {
        typeParamDecl->SetRange({startLoc, endLoc});
    }
    return typeParamDecl;
}

std::tuple<ir::Expression *, ir::TSTypeParameterInstantiation *> Parser::ParseSuperClass()
{
    ir::Expression *superClass = ParseSuperClassReference();

    ir::TSTypeParameterInstantiation *superTypeParams = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN ||
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT) {
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT) {
            Lexer()->BackwardToken(lexer::TokenType::PUNCTUATOR_LESS_THAN, 1);
        }

        TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
        superTypeParams = ParseTypeParameterInstantiation(&options);
    }

    return {superClass, superTypeParams};
}

ArenaVector<ir::TSClassImplements *> Parser::ParseClassImplementClause()
{
    ArenaVector<ir::TSClassImplements *> implements(Allocator()->Adapter());

    while (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_BRACE &&
           Lexer()->GetToken().Type() != lexer::TokenType::EOS) {
        lexer::SourcePosition implStart = Lexer()->GetToken().Start();
        auto [expr, implTypeParams] = ParseClassImplementsElement();
        auto *impl = AllocNode<ir::TSClassImplements>(expr, implTypeParams);
        ES2PANDA_ASSERT(impl != nullptr);
        impl->SetRange({implStart, Lexer()->GetToken().End()});
        implements.push_back(impl);
        if (!ParseHeritageSeparator(implStart)) {
            break;
        }
    }

    if (implements.empty()) {
        LogError(diagnostic::IMPLEMENTS_CLAUSE_EMPTY);
    }

    return implements;
}

bool Parser::CheckClassElementInterfaceBody(ir::AstNode *property, ArenaVector<ir::AstNode *> &properties)
{
    for (auto *it : property->AsTSInterfaceBody()->Body()) {
        properties.push_back(it);
    }

    return true;
}

ir::Expression *Parser::ParseQualifiedName(ExpressionParseFlags flags)
{
    ir::Expression *expr = nullptr;

    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::LITERAL_IDENT:
            expr = AllocNode<ir::Identifier>(Lexer()->GetToken().Ident(), Allocator());
            ES2PANDA_ASSERT(expr != nullptr);
            expr->SetRange(Lexer()->GetToken().Loc());
            Lexer()->NextToken();
            break;
        default:
            LogError(diagnostic::ID_EXPECTED);
            return AllocBrokenExpression(Lexer()->GetToken().Loc());
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD) {
        expr = ParseQualifiedReference(expr, flags);
    }

    return expr;
}

ir::Expression *Parser::ParseQualifiedReference(ir::Expression *typeName, ExpressionParseFlags flags)
{
    lexer::SourcePosition startLoc = typeName->Start();
    lexer::SourcePosition endLoc = typeName->End();

    do {
        Lexer()->NextToken();  // eat '.'

        ir::Identifier *propName {};
        if ((flags & ExpressionParseFlags::IMPORT) != 0 &&
            Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
            Lexer()->NextToken();  // eat '*'
            propName = AllocNode<ir::Identifier>(varbinder::Binder::STAR_IMPORT, Allocator());
        } else if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::ID_EXPECTED);
            propName = AllocBrokenExpression(Lexer()->GetToken().Loc());
        } else {
            propName = AllocNode<ir::Identifier>(Lexer()->GetToken().Ident(), Allocator());
        }

        if (propName == nullptr) {
            return AllocBrokenExpression(Lexer()->GetToken().Loc());
        }
        propName->SetRange(Lexer()->GetToken().Loc());

        typeName = AllocNode<ir::TSQualifiedName>(typeName, propName, Allocator());
        ES2PANDA_ASSERT(typeName != nullptr);
        endLoc = propName->End();
        typeName->SetRange({typeName->AsTSQualifiedName()->Left()->Start(), endLoc});

        if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT) {
            Lexer()->NextToken();
        }
    } while (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD);

    typeName->SetRange({startLoc, endLoc});

    return typeName;
}

//  Auxiliary method to reduce the size of functions.
ir::TSTypeParameterInstantiation *Parser::ParseTypeParameterInstantiationImpl(TypeAnnotationParsingOptions *options)
{
    ir::TypeArgumentBuilder params;

    while (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_GREATER_THAN) {
        auto tmpOptions = *options;
        tmpOptions &= ~TypeAnnotationParsingOptions::IGNORE_FUNCTION_TYPE;
        // Need to parse correctly the cases like `x: T|C<T|U>`
        tmpOptions &= ~TypeAnnotationParsingOptions::DISALLOW_UNION;
        auto const &token = Lexer()->GetToken();
        // A type can be named 'out'. Only the two-word form 'out T' is a modifier here.
        bool const variance = token.KeywordType() == lexer::TokenType::KEYW_IN ||
                              (token.KeywordType() == lexer::TokenType::KEYW_OUT &&
                               lexer::KeywordsUtil::IsIdentifierStart(Lexer()->Lookahead()));
        if (variance && (tmpOptions & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
            auto start = token.Start();
            LogError(diagnostic::VARIANCE_NOD_ALLOWED);
            SkipInvalidTypeTail();
            params.push_back(AllocBrokenType({start, Lexer()->GetToken().Start()}));
        } else {
            auto *argument = ParseTypeAnnotation(&tmpOptions);
            if (argument == nullptr) {
                return nullptr;
            }
            if (argument->IsBrokenTypeNode() && (tmpOptions & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
                SkipInvalidTypeTail();
            }
            params.push_back(argument);
        }

        switch (Lexer()->GetToken().Type()) {
            case lexer::TokenType::PUNCTUATOR_COMMA: {
                Lexer()->NextToken();
                continue;
            }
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
                return nullptr;
            }
        }
    }

    return AllocNode<ir::TSTypeParameterInstantiation>(ir::TypeArgumentView(params));
}

ir::TSTypeParameterInstantiation *Parser::ParseTypeParameterInstantiation(TypeAnnotationParsingOptions *options)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN);

    const bool inPotentialNewArray = (*options & TypeAnnotationParsingOptions::POTENTIAL_NEW_ARRAY) != 0;
    *options &= ~TypeAnnotationParsingOptions::POTENTIAL_NEW_ARRAY;
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat '<'

    auto *typeParamInst = ParseTypeParameterInstantiationImpl(options);
    if (inPotentialNewArray) {
        *options |= TypeAnnotationParsingOptions::POTENTIAL_NEW_ARRAY;
    }

    lexer::SourcePosition endLoc = Lexer()->GetToken().End();
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_GREATER_THAN) {
        if ((*options & TypeAnnotationParsingOptions::REPORT_ERROR) == 0) {
            return nullptr;
        }
        auto const &token = Lexer()->GetToken();
        LogError(diagnostic::EXPECTED_PARAM_GOT_PARAM, {">", token.ToString()});
        if (!token.NewLine() && (token.IsLiteral() || IsPrimitiveType(token.KeywordType()))) {
            SkipInvalidTypeTail();
            ParsePunctuatorGreaterThan(false);
        }
    } else {
        Lexer()->NextToken();  // eat '>'
    }
    if (typeParamInst != nullptr) {
        typeParamInst->SetRange({startLoc, endLoc});
    }
    return typeParamInst;
}

void Parser::ConvertThisKeywordToIdentIfNecessary()
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_THIS) {
        Lexer()->GetToken().SetTokenType(lexer::TokenType::LITERAL_IDENT);
        Lexer()->GetToken().SetTokenStr(ERROR_LITERAL);
    }
}

ParserStatus Parser::ValidateArrowParameterAssignment(ir::AssignmentExpression *assignmentExpr)
{
    if (assignmentExpr->Right()->IsYieldExpression()) {
        LogError(diagnostic::YIELD_IN_ARROW_FUN_PARAM);
    }

    if (assignmentExpr->Right()->IsAwaitExpression()) {
        LogError(diagnostic::AWAIT_IN_ARROW_FUN_PARAM);
    }

    if (!assignmentExpr->ConvertibleToAssignmentPattern()) {
        LogError(diagnostic::INVALID_DESTRUCTURING_TARGET);
    }

    if (assignmentExpr->Left()->IsIdentifier() && assignmentExpr->Left()->AsIdentifier()->IsOptional()) {
        LogError(diagnostic::PARAM_CANNOT_HAVE_QUESTION_MARK, {}, assignmentExpr->Start());
    }

    ValidateArrowParameterBindings(assignmentExpr);
    return ParserStatus::HAS_COMPLEX_PARAM;
}

ParserStatus Parser::ValidateArrowParameterArray(ir::ArrayExpression *arrayPattern)
{
    if (!arrayPattern->ConvertibleToArrayPattern()) {
        LogError(diagnostic::INVALID_DESTRUCTURING_TARGET);
    }

    if (!InAmbientContext() && ((GetContext().Status() & ParserStatus::FUNCTION) != 0) && arrayPattern->IsOptional()) {
        LogError(diagnostic::BINDING_PATTERN_PARAM_CANNOT_BE_OPTIONAL, {}, arrayPattern->Start());
    }

    ValidateArrowParameterBindings(arrayPattern);
    return ParserStatus::HAS_COMPLEX_PARAM;
}

ParserStatus Parser::ValidateArrowParameterObject(ir::ObjectExpression *objectPattern)
{
    if (!objectPattern->ConvertibleToObjectPattern()) {
        LogError(diagnostic::INVALID_DESTRUCTURING_TARGET);
    }

    if (!InAmbientContext() && ((GetContext().Status() & ParserStatus::FUNCTION) != 0) && objectPattern->IsOptional()) {
        LogError(diagnostic::BINDING_PATTERN_PARAM_CANNOT_BE_OPTIONAL, {}, objectPattern->Start());
    }

    ValidateArrowParameterBindings(objectPattern);
    return ParserStatus::HAS_COMPLEX_PARAM;
}

ParserStatus Parser::ValidateArrowParameter(ir::Expression *expr, bool *seenOptional)
{
    switch (expr->Type()) {
        case ir::AstNodeType::SPREAD_ELEMENT: {
            if (!expr->AsSpreadElement()->ConvertibleToRest(true)) {
                LogError(diagnostic::INVALID_REST_ELEMENT);
            }

            [[fallthrough]];
        }
        case ir::AstNodeType::IDENTIFIER: {
            const util::StringView &identifier = expr->AsIdentifier()->Name();
            bool isOptional = expr->AsIdentifier()->IsOptional();
            if ((*seenOptional) && !isOptional) {
                LogError(diagnostic::REQUIRED_PARAM_AFTER_OPTIONAL, {}, expr->Start());
            }

            (*seenOptional) |= isOptional;

            if (identifier.Is("arguments")) {
                LogError(diagnostic::BINDING_ARGS_INVALID);
            } else if (identifier.Is("eval")) {
                LogError(diagnostic::BINDING_EVAL_INVALID);
            }

            ValidateArrowParameterBindings(expr);
            return ParserStatus::NO_OPTS;
        }
        case ir::AstNodeType::OBJECT_EXPRESSION:
            return ValidateArrowParameterObject(expr->AsObjectExpression());
        case ir::AstNodeType::ARRAY_EXPRESSION:
            return ValidateArrowParameterArray(expr->AsArrayExpression());
        case ir::AstNodeType::ASSIGNMENT_EXPRESSION:
            return ValidateArrowParameterAssignment(expr->AsAssignmentExpression());
        default:
            break;
    }
    LogError(diagnostic::INSUFFICIENT_PARAM_IN_ARROW_FUN);
    return ParserStatus::NO_OPTS;
}

}  // namespace ark::es2panda::parser
