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
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/module.h"
#include "ir/ets/nonNullishTypeNode.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsThisType.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/lexer.h"
#include "nolintParser.h"
#include "parser.h"
#include "parser/parserFlags.h"
#include "parser/parserStatusContext.h"
#include "util/errorRecovery.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <utility>

namespace ark::es2panda::parser {
class FunctionContext;

using namespace std::literals::string_literals;

ir::TypeNode *Parser::ParseFunctionReturnType([[maybe_unused]] ParserStatus status)
{
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_COLON) {
        return nullptr;
    }
    if ((status & ParserStatus::CONSTRUCTOR_FUNCTION) != 0U) {
        LogError(diagnostic::TYPE_ANNOTATION_FOR_CONSTRUCTOR);
    }
    Lexer()->NextToken();  // eat ':'
    TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR |
                                           TypeAnnotationParsingOptions::CAN_BE_TS_TYPE_PREDICATE |
                                           TypeAnnotationParsingOptions::RETURN_TYPE;
    return ParseTypeAnnotation(&options);
}

ir::TypeNode *Parser::ParsePrimitiveType(TypeAnnotationParsingOptions *options, ir::PrimitiveKind type)
{
    if (((*options) & TypeAnnotationParsingOptions::DISALLOW_PRIMARY_TYPE) != 0) {
        LogError(diagnostic::PRIMITIVE_NOT_ALLOWED);
    }

    auto *const typeAnnotation = AllocNode<ir::PrimitiveType>(type, Allocator());
    ES2PANDA_ASSERT(typeAnnotation != nullptr);
    typeAnnotation->SetRange(Lexer()->GetToken().Loc());
    Lexer()->NextToken();
    return typeAnnotation;
}

ir::TypeNode *Parser::ParseUnionType(ir::TypeNode *const firstType)
{
    ArenaVector<ir::TypeNode *> types(Allocator()->Adapter());
    types.push_back(firstType->AsTypeNode());

    while (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_BITWISE_OR) {
        Lexer()->NextToken();  // eat '|'

        auto options = TypeAnnotationParsingOptions::REPORT_ERROR | TypeAnnotationParsingOptions::DISALLOW_UNION;
        auto typeAnnotation = ParseTypeAnnotation(&options);
        if (!typeAnnotation->IsBrokenTypeNode()) {
            types.push_back(typeAnnotation);
        }
    }

    auto const endLoc = types.back()->End();
    auto *const unionType = AllocNode<ir::UnionType>(std::move(types), Allocator());
    ES2PANDA_ASSERT(unionType != nullptr);
    unionType->SetRange({firstType->Start(), endLoc});
    return unionType;
}

ir::TypeNode *Parser::GetTypeAnnotationOfPrimitiveType([[maybe_unused]] lexer::TokenType tokenType,
                                                       TypeAnnotationParsingOptions *options)
{
    ir::TypeNode *typeAnnotation = nullptr;
    switch (tokenType) {
        case lexer::TokenType::KEYW_BOOLEAN:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::BOOLEAN);
            break;
        case lexer::TokenType::KEYW_DOUBLE:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::DOUBLE);
            break;
        case lexer::TokenType::KEYW_BYTE:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::BYTE);
            break;
        case lexer::TokenType::KEYW_FLOAT:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::FLOAT);
            break;
        case lexer::TokenType::KEYW_SHORT:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::SHORT);
            break;
        case lexer::TokenType::KEYW_INT:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::INT);
            break;
        case lexer::TokenType::KEYW_CHAR:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::CHAR);
            break;
        case lexer::TokenType::KEYW_LONG:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::LONG);
            break;
        case lexer::TokenType::KEYW_VOID:
            typeAnnotation = ParsePrimitiveType(options, ir::PrimitiveKind::VOID);
            break;
        default:
            typeAnnotation = ParseTypeReference(options);
            break;
    }
    return typeAnnotation;
}

ir::TypeNode *Parser::ParseFunctionType(TypeAnnotationParsingOptions *options)
{
    auto startLoc = Lexer()->GetToken().Start();
    const bool isUnionMember = ((*options) & TypeAnnotationParsingOptions::DISALLOW_UNION) != 0;
    const bool isBareFunctionType = ((*options) & TypeAnnotationParsingOptions::PARENTHESIZED_TYPE) == 0;
    auto params = ParseFunctionParams();
    bool hasReceiver = !params.empty() && params[0]->IsParameterExpression() &&
                       params[0]->AsParameterExpression()->Ident()->IsReceiver();
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_ARROW)) {
        if ((*options & TypeAnnotationParsingOptions::REPORT_ERROR) == 0) {
            return nullptr;
        }
        auto const &token = Lexer()->GetToken();
        LogError(diagnostic::EXPECTED_PARAM_GOT_PARAM, {"=>", token.ToString()});
        // Keep the enclosing delimiter or initializer intact. A colon often introduces
        // a return type written as in a function declaration.
        if (token.Type() == lexer::TokenType::PUNCTUATOR_COLON ||
            (!token.NewLine() && (token.IsLiteral() || IsPrimitiveType(token.KeywordType())))) {
            SkipInvalidTypeTail();
        }
        return AllocBrokenType({startLoc, Lexer()->GetToken().Start()});
    }

    TypeAnnotationParsingOptions returnTypeOptions = *options;
    returnTypeOptions &= ~TypeAnnotationParsingOptions::DISALLOW_UNION;

    ir::TypeNode *returnTypeAnnotation = nullptr;
    if (hasReceiver) {
        SavedParserContext contextAfterParseParams(this, GetContext().Status() | ParserStatus::HAS_RECEIVER);
        returnTypeAnnotation = ParseTypeAnnotation(&returnTypeOptions);
    } else {
        returnTypeAnnotation = ParseTypeAnnotation(&returnTypeOptions);
    }
    if (returnTypeAnnotation == nullptr) {
        return nullptr;
    }

    if (isUnionMember && isBareFunctionType && returnTypeAnnotation->IsUnionType()) {
        const auto endLoc = returnTypeAnnotation->End();
        const auto ambiguousType = GetProgram()->SourceCode().substr(startLoc.index, endLoc.index - startLoc.index);
        LogError(diagnostic::AMBIGUOUS_FUNC_TYPE_INUNION, {ambiguousType}, startLoc);
    }

    auto *funcType = AllocNode<ir::FunctionType>(
        ir::FunctionSignature(nullptr, std::move(params), returnTypeAnnotation, hasReceiver),
        ir::ScriptFunctionFlags::NONE, Allocator());
    funcType->SetRange({startLoc, returnTypeAnnotation->End()});

    return funcType;
}

bool Parser::ParseTriplePeriod(bool spreadTypePresent)
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD) {
        if (spreadTypePresent) {
            LogError(diagnostic::ONLY_SPREAD_AT_LAST_INDEX);
        }

        spreadTypePresent = true;
        Lexer()->NextToken();  // eat '...'
    } else if (spreadTypePresent) {
        // This can't be implemented to any index, with type consistency. If a spread type is in the middle of
        // the tuple, then bounds check can't be made for element access, so the type of elements after the
        // spread can't be determined in compile time.
        LogError(diagnostic::SPREAD_MUST_BE_LAST_IN_TUPLE);
    }

    return spreadTypePresent;
}

ir::TypeNode *Parser::ParseTupleType(TypeAnnotationParsingOptions *const options)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET);

    const auto startLoc = Lexer()->GetToken().Start();
    ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET);

    ArenaVector<ir::TypeNode *> tupleTypeList(Allocator()->Adapter());
    auto *const tupleType = AllocNode<ir::Tuple>(Allocator());

    auto parseElem = [this, options, &tupleTypeList, &tupleType](bool &) {
        TypeAnnotationParsingOptions elemOptions = *options;
        elemOptions &= ~(TypeAnnotationParsingOptions::DISALLOW_UNION);
        auto *const currentTypeAnnotation = ParseTypeAnnotation(&elemOptions);
        if (currentTypeAnnotation == nullptr) {  // Error processing.
            Lexer()->NextToken();
            return false;
        }

        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_QUESTION_MARK) {
            LogError(diagnostic::OPTIONAL_TUPLE_ELEMENT);
            Lexer()->NextToken();
        }
        currentTypeAnnotation->SetParent(tupleType);
        tupleTypeList.push_back(currentTypeAnnotation);

        return true;
    };

    lexer::SourcePosition endLoc;
    ParseList(lexer::TokenType::PUNCTUATOR_RIGHT_SQUARE_BRACKET, lexer::NextTokenFlags::NONE, parseElem, &endLoc,
              ParseListOptions::ALLOW_TRAILING_SEP);

    ES2PANDA_ASSERT(tupleType != nullptr);
    tupleType->SetTypeAnnotationsList(std::move(tupleTypeList));
    tupleType->SetRange({startLoc, endLoc});

    return tupleType;
}

// Helper function for  Parser::GetTypeAnnotationFromToken(...) method
ir::TypeNode *Parser::ParsePotentialFunctionalType(TypeAnnotationParsingOptions *options)
{
    auto savePos = Lexer()->Save();
    ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS);

    auto isPotentiallyOptionalWithTypeAnnotation = [this]() {
        bool res = false;

        if (Lexer()->Lookahead() != lexer::LEX_CHAR_QUESTION) {
            return res;
        }

        auto currentPos = Lexer()->Save();
        // jump to '?' token
        Lexer()->NextToken();

        if (Lexer()->Lookahead() == lexer::LEX_CHAR_COLON) {
            res = true;
        }

        Lexer()->Rewind(currentPos);
        return res;
    };
    if (((*options) & TypeAnnotationParsingOptions::IGNORE_FUNCTION_TYPE) == 0 &&
        (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS ||
         Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD ||
         Lexer()->Lookahead() == lexer::LEX_CHAR_COLON || isPotentiallyOptionalWithTypeAnnotation())) {
        GetContext().Status() |= (ParserStatus::ALLOW_DEFAULT_VALUE | ParserStatus::ALLOW_RECEIVER);
        // '(' is consumed in `ParseFunctionType`
        Lexer()->Rewind(savePos);
        auto typeAnnotation = ParseFunctionType(options);
        GetContext().Status() ^= (ParserStatus::ALLOW_DEFAULT_VALUE | ParserStatus::ALLOW_RECEIVER);
        return typeAnnotation;
    }
    Lexer()->Rewind(savePos);
    return nullptr;
}

std::pair<ir::TypeNode *, bool> Parser::ParseNonNullableType(TypeAnnotationParsingOptions *options)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_NON_NULLABLE);
    const auto start = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat NonNullable

    ExpectToken(lexer::TokenType::PUNCTUATOR_LESS_THAN, true);
    auto *const typeAnnotation = ParseTypeAnnotation(options);
    const auto end = Lexer()->GetToken().End();
    ParsePunctuatorGreaterThan();
    auto *node = AllocNode<ir::NonNullishTypeNode>(typeAnnotation, Allocator());
    node->SetRange({start, end});
    return std::make_pair(node, true);
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
// Just to reduce the size of ParseTypeAnnotation(...) method
std::pair<ir::TypeNode *, bool> Parser::GetTypeAnnotationFromToken(TypeAnnotationParsingOptions *options)
{
    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_NON_NULLABLE) {
        return ParseNonNullableType(options);
    }

    if (IsPrimitiveType(Lexer()->GetToken().KeywordType()) ||
        Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT) {
        return {ParseLiteralIdent(options), true};
    }

    ir::TypeNode *typeAnnotation;
    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::LITERAL_NULL: {
            typeAnnotation = AllocNode<ir::NullType>(Allocator());
            break;
        }
        case lexer::TokenType::KEYW_UNDEFINED: {
            typeAnnotation = AllocNode<ir::UndefinedType>(Allocator());
            break;
        }
        case lexer::TokenType::LITERAL_STRING:
        case lexer::TokenType::PUNCTUATOR_BACK_TICK: {
            auto range = Lexer()->GetToken().Loc();
            LogError(diagnostic::INVALID_TYPE);
            if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_BACK_TICK) {
                range = ParseTemplateLiteral()->Range();
            } else {
                Lexer()->NextToken();
            }
            return {AllocBrokenType(range), false};
        }
        case lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS: {
            return GetTypeAnnotationFromParentheses(options);
        }
        case lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET:
            return std::make_pair(ParseTupleType(options), true);
        case lexer::TokenType::KEYW_THIS:
            return std::make_pair(ParseThisType(options), true);
        case lexer::TokenType::PUNCTUATOR_LEFT_BRACE:
            if (((*options) & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
                auto startPos = Lexer()->GetToken().Start();
                auto modifiers = ir::ClassDefinitionModifiers::ID_REQUIRED | ir::ClassDefinitionModifiers::CLASS_DECL |
                                 ir::ClassDefinitionModifiers::DECLARATION;
                auto flags = ir::ModifierFlags::NONE;
                ParseClassBody(modifiers, flags);
                LogError(diagnostic::ERROR_ARKTS_NO_OBJ_LITERAL_TO_DECL_TYPE, {}, startPos);
                return {AllocBrokenType({startPos, Lexer()->GetToken().End()}), false};
            }
            [[fallthrough]];
        default: {
            return {nullptr, true};
        }
    }
    ES2PANDA_ASSERT(typeAnnotation != nullptr);
    typeAnnotation->SetRange(Lexer()->GetToken().Loc());
    Lexer()->NextToken();
    return std::make_pair(typeAnnotation, true);
}

std::pair<ir::TypeNode *, bool> Parser::GetTypeAnnotationFromParentheses(TypeAnnotationParsingOptions *options)
{
    auto startLoc = Lexer()->GetToken().Start();

    ir::TypeNode *typeAnnotation = ParsePotentialFunctionalType(options);
    if (typeAnnotation != nullptr) {
        typeAnnotation->SetStart(startLoc);
        return std::make_pair(typeAnnotation, true);
    }

    lexer::LexerPosition savedPos = Lexer()->Save();
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS)) {
        if (((*options) & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
            LogExpectedToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS);
            return {AllocBrokenType(Lexer()->GetToken().Loc()), false};
        }
        return {nullptr, false};
    }

    auto innerOptions = *options | TypeAnnotationParsingOptions::PARENTHESIZED_TYPE;
    typeAnnotation = ParseTypeAnnotation(&innerOptions);
    if (typeAnnotation == nullptr) {
        return std::make_pair(typeAnnotation, true);
    }

    typeAnnotation->SetStart(startLoc);

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_BITWISE_OR) {
        typeAnnotation = ParseUnionType(typeAnnotation);
    }

    ParseRightParenthesis(options, typeAnnotation, savedPos);

    return std::make_pair(typeAnnotation, true);
}

bool IsSimpleReturnThis(lexer::Token const &tokenAfterThis)
{
    return (tokenAfterThis.Type() == lexer::TokenType::PUNCTUATOR_ARROW) ||
           (tokenAfterThis.Type() == lexer::TokenType::PUNCTUATOR_COMMA) ||
           (tokenAfterThis.Type() == lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS) ||
           (tokenAfterThis.Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) ||
           (tokenAfterThis.Type() == lexer::TokenType::PUNCTUATOR_SEMI_COLON) ||
           ((tokenAfterThis.Flags() & lexer::TokenFlags::NEW_LINE) != 0);
}

ir::TypeNode *Parser::ParseThisType(TypeAnnotationParsingOptions *options)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::KEYW_THIS);

    auto startPos = Lexer()->GetToken().Start();
    auto const tokenLoc = Lexer()->GetToken().Loc();
    Lexer()->NextToken();  // eat 'this'

    // A syntax error should be thrown if
    // - the usage of 'this' as a type is not allowed in the current context, or
    // - 'this' is not used as a return type, or
    // - the current context is an arrow function (might be inside a method of a class where 'this' is allowed).
    // - Specially, Function with Receiver, Lambda with Receiver and Function type with Receiver can return 'this'.
    bool reportErr = (*options & TypeAnnotationParsingOptions::REPORT_ERROR) != 0;
    bool allowThisType = ((GetContext().Status() & ParserStatus::ALLOW_THIS_TYPE) != 0);
    bool isArrowFunc = (GetContext().Status() & ParserStatus::ARROW_FUNCTION) != 0;
    bool parseReturnType = (*options & TypeAnnotationParsingOptions::RETURN_TYPE) != 0;
    bool isExtensionFunction = (GetContext().Status() & ParserStatus::HAS_RECEIVER) != 0;
    bool isInUnion = (*options & TypeAnnotationParsingOptions::DISALLOW_UNION) != 0;
    bool isInstance = (*options & TypeAnnotationParsingOptions::INSTANCEOF) != 0;
    if (isExtensionFunction) {
        if (reportErr && (!IsSimpleReturnThis(Lexer()->GetToken()) || isInUnion)) {
            LogError(diagnostic::THIS_IN_NON_STATIC_METHOD, {}, startPos);
        }
    } else if (reportErr && isInstance) {
        LogError(diagnostic::INVALID_RIGHT_INSTANCEOF, {}, startPos);
        auto end = tokenLoc.end;
        while (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_PERIOD) &&
               Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT) {
            end = Lexer()->GetToken().End();
            Lexer()->NextToken();
        }
        return AllocBrokenType({startPos, end});
    } else if (reportErr && (!allowThisType || !parseReturnType || isArrowFunc)) {
        LogError(diagnostic::THIS_IN_NON_STATIC_METHOD, {}, startPos);
    }

    auto *const thisType = AllocNode<ir::TSThisType>(Allocator());
    ES2PANDA_ASSERT(thisType != nullptr);
    thisType->SetRange(tokenLoc);

    return thisType;
}

ir::TypeNode *Parser::CreateErrorForWrongArrayType(lexer::SourcePosition &startPos)
{
    auto const &token = Lexer()->GetToken();
    if (token.IsLiteral() || IsPrimitiveType(token.KeywordType()) ||
        token.Type() == lexer::TokenType::PUNCTUATOR_MINUS) {
        LogError(diagnostic::INDEXED_ACCESS_TYPE, {}, startPos);
        SkipInvalidTypeTail();
        Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_RIGHT_SQUARE_BRACKET);
    } else {
        LogError(diagnostic::EXPECTED_PARAM_GOT_PARAM, {"]", token.ToString()});
    }
    return AllocBrokenType({startPos, Lexer()->GetToken().Start()});
}

ir::TypeNode *Parser::ParseTsArrayType(ir::TypeNode *typeNode, TypeAnnotationParsingOptions *options)
{
    while (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        // A new index signature can follow an ambient member without a semicolon.
        if ((*options & TypeAnnotationParsingOptions::POTENTIAL_NEW_ARRAY) != 0 ||
            (InAmbientContext() && Lexer()->GetToken().NewLine() &&
             Lexer()->Lookahead() != lexer::LEX_CHAR_RIGHT_SQUARE)) {
            return typeNode;
        }

        lexer::SourcePosition startPos = Lexer()->GetToken().Start();

        Lexer()->NextToken();  // eat '['

        if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_SQUARE_BRACKET) {
            if ((*options & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
                return CreateErrorForWrongArrayType(startPos);
            }
            return AllocBrokenType(startPos);
        }

        typeNode = AllocNode<ir::TSArrayType>(typeNode, Allocator());
        typeNode->SetRange({startPos, Lexer()->GetToken().End()});
        Lexer()->NextToken();  // eat ']'
    }
    return typeNode;
}

ir::TypeNode *Parser::ParseTypeAnnotationNoPreferParam(TypeAnnotationParsingOptions *options)
{
    bool const reportError = ((*options) & TypeAnnotationParsingOptions::REPORT_ERROR) != 0;
    ArenaVector<ir::AnnotationUsage *> annotations {Allocator()->Adapter()};
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_AT) {
        EatLeadingAtForAnnotation();
        annotations = ParseAnnotations(false);
    }
    bool isTypeAliasContext = ((*options) & TypeAnnotationParsingOptions::TYPE_ALIAS_CONTEXT) != 0;
    if (!isTypeAliasContext && !annotations.empty() &&
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS &&
        !IsArrowFunctionExpressionStart()) {
        for (auto *anno : annotations) {
            if (!anno->HasParameterParen()) {
                LogError(diagnostic::ANNOTATION_PAREN_REQUIRED, {}, Lexer()->GetToken().Start());
                return AllocBrokenType({Lexer()->GetToken().Start(), Lexer()->GetToken().End()});
            }
        }
    }
    auto startPos = Lexer()->GetToken().Start();
    auto [typeAnnotation, needFurtherProcessing] = GetTypeAnnotationFromToken(options);

    if (typeAnnotation == nullptr) {
        auto const range = Lexer()->GetToken().Loc();
        if (reportError) {
            LogError(diagnostic::INVALID_TYPE);
            // An unsupported literal type belongs to this position, not the next argument.
            if (Lexer()->GetToken().IsPropNameLiteral()) {
                Lexer()->NextToken();
                if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_AS) {
                    SkipInvalidTypeTail();
                }
            }
        }
        return AllocBrokenType(range);
    }

    if (((*options) & TypeAnnotationParsingOptions::DISALLOW_UNION) == 0 &&
        Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_BITWISE_AND)) {
        LogError(diagnostic::INTERSECTION_TYPES);
        Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT);
        return AllocBrokenType({Lexer()->GetToken().Start(), Lexer()->GetToken().End()});
    }

    if (!needFurtherProcessing || typeAnnotation->IsBrokenTypeNode()) {
        return typeAnnotation;
    }

    typeAnnotation = ParseTsArrayType(typeAnnotation, options);

    ApplyAnnotationsToNode(typeAnnotation, std::move(annotations), startPos, *options);
    return typeAnnotation;
}

static bool IsReadonlyApplicableType(ir::TypeNode *typeNode)
{
    return typeNode->IsTSArrayType() || typeNode->IsTuple() ||
           (typeNode->IsTypeReference() &&
            typeNode->AsTypeReference()->BaseName()->Name() == compiler::Signatures::ARRAY);
}

ir::TypeNode *Parser::ParseTypeAnnotation(TypeAnnotationParsingOptions *options)
{
    const auto startPos = Lexer()->GetToken().Start();
    if ((*options &
         (TypeAnnotationParsingOptions::DISALLOW_UNION | TypeAnnotationParsingOptions::ANNOTATION_NOT_ALLOW)) == 0 &&
        Lexer()->TryEatTokenFromKeywordType(lexer::TokenType::KEYW_TYPEOF)) {
        LogError(diagnostic::TYPEOF_IN_ANNOTATION);
        return AllocBrokenType(Lexer()->GetToken().Loc());
    }

    bool hasReadonly = Lexer()->TryEatTokenFromKeywordType(lexer::TokenType::KEYW_READONLY);

    auto typeAnnotation = ParseTypeAnnotationNoPreferParam(options);
    if (hasReadonly && !typeAnnotation->IsBrokenTypeNode()) {
        if (!IsReadonlyApplicableType(typeAnnotation)) {
            LogError(diagnostic::READONLY_ONLY_ON_ARRAY_OR_TUPLE);
        }
        typeAnnotation->SetStart(startPos);
        typeAnnotation->AddModifiers(ir::ModifierFlags::READONLY_PARAMETER);
    }

    if (((*options) & TypeAnnotationParsingOptions::DISALLOW_UNION) == 0 &&
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_BITWISE_OR) {
        typeAnnotation = ParseUnionType(typeAnnotation);
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_EXTENDS &&
        (*options & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
        LogError(diagnostic::CONDITIONAL_TYPE);
        SkipInvalidTypeTail();
        return AllocBrokenType({startPos, Lexer()->GetToken().Start()});
    }
    return typeAnnotation;
}

void Parser::SkipInvalidTypeTail()
{
    // A branch can use syntax outside the ArkTS type grammar, including 'infer' and literal types.
    // Leave the enclosing alias, tuple or type argument list to its caller.
    using TT = lexer::TokenType;
    size_t depth = 0;
    bool expectType = true;
    do {
        auto const &token = Lexer()->GetToken();
        auto const kind = token.Type();
        if (kind == TT::EOS || (depth == 0 && kind == TT::PUNCTUATOR_SEMI_COLON)) {
            return;
        }
        if (token.NewLine() && (kind == TT::KEYW_LET || kind == TT::KEYW_CONST || kind == TT::KEYW_EXPORT ||
                                kind == TT::KEYW_CLASS || kind == TT::KEYW_FUNCTION || kind == TT::KEYW_INTERFACE ||
                                kind == TT::KEYW_ENUM || token.KeywordType() == TT::KEYW_TYPE || IsNamespaceDecl())) {
            return;
        }
        if (depth == 0) {
            if (kind == TT::PUNCTUATOR_COMMA || kind == TT::PUNCTUATOR_GREATER_THAN ||
                kind == TT::PUNCTUATOR_RIGHT_SHIFT || kind == TT::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT ||
                kind == TT::PUNCTUATOR_SUBSTITUTION || (!expectType && kind == TT::PUNCTUATOR_LEFT_BRACE)) {
                return;
            }
            if (token.NewLine() && !expectType && kind != TT::PUNCTUATOR_QUESTION_MARK &&
                kind != TT::PUNCTUATOR_COLON && kind != TT::PUNCTUATOR_BITWISE_OR && kind != TT::KEYW_EXTENDS) {
                return;
            }
        }
        expectType = kind == TT::KEYW_EXTENDS || kind == TT::PUNCTUATOR_QUESTION_MARK ||
                     kind == TT::PUNCTUATOR_COLON || kind == TT::PUNCTUATOR_BITWISE_OR || kind == TT::PUNCTUATOR_ARROW;
        if (kind == TT::PUNCTUATOR_LEFT_PARENTHESIS || kind == TT::PUNCTUATOR_LEFT_SQUARE_BRACKET ||
            kind == TT::PUNCTUATOR_LEFT_BRACE || kind == TT::PUNCTUATOR_LESS_THAN) {
            ++depth;
        } else if (kind == TT::PUNCTUATOR_RIGHT_PARENTHESIS || kind == TT::PUNCTUATOR_RIGHT_SQUARE_BRACKET ||
                   kind == TT::PUNCTUATOR_RIGHT_BRACE) {
            if (depth == 0) {
                return;
            }
            --depth;
        } else if (depth > 0 && ParsePunctuatorGreaterThan(false)) {
            --depth;
            continue;
        }
        Lexer()->NextToken();
    } while (true);
}

}  // namespace ark::es2panda::parser
