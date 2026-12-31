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
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/functionType.h"
#include "ir/ets/module.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsThisType.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/lexer.h"
#include "parser.h"
#include "parser/parserFlags.h"
#include "parser/parserStatusContext.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <tuple>
#include <utility>

namespace ark::es2panda::parser {
class FunctionContext;

using namespace std::literals::string_literals;

static bool IsClassModifier(lexer::TokenType type)
{
    return type == lexer::TokenType::KEYW_STATIC || type == lexer::TokenType::KEYW_ABSTRACT ||
           type == lexer::TokenType::KEYW_FINAL;
}

bool Parser::StartsLiteralClass()
{
    auto const &token = Lexer()->GetToken();
    if (token.Type() != lexer::TokenType::LITERAL_IDENT || !token.Ident().Is("literal")) {
        return false;
    }
    auto next = PeekToken();
    return next.Type() == lexer::TokenType::KEYW_CLASS && !next.NewLine();
}

ir::ModifierFlags Parser::ParseClassModifiers()
{
    ir::ModifierFlags flags = ir::ModifierFlags::NONE;

    while (IsClassModifier(Lexer()->GetToken().KeywordType())) {
        ir::ModifierFlags currentFlag = ir::ModifierFlags::NONE;

        switch (Lexer()->GetToken().KeywordType()) {
            case lexer::TokenType::KEYW_STATIC: {
                currentFlag = ir::ModifierFlags::STATIC;
                break;
            }
            case lexer::TokenType::KEYW_FINAL: {
                currentFlag = ir::ModifierFlags::FINAL;
                break;
            }
            case lexer::TokenType::KEYW_ABSTRACT: {
                currentFlag = ir::ModifierFlags::ABSTRACT;
                break;
            }
            default: {
                ES2PANDA_UNREACHABLE();
            }
        }

        if ((flags & currentFlag) != 0) {
            LogError(diagnostic::DUPLICATE_MODIFIER, {TokenToString(Lexer()->GetToken().KeywordType())});
        }

        Lexer()->NextToken();
        flags |= currentFlag;
    }

    if (StartsLiteralClass()) {
        Lexer()->NextToken();
        flags |= ir::ModifierFlags::LITERAL;
    }

    return flags;
}

ir::TypeNode *Parser::ParseHeritageType()
{
    auto options = TypeAnnotationParsingOptions::REPORT_ERROR | TypeAnnotationParsingOptions::IGNORE_FUNCTION_TYPE |
                   TypeAnnotationParsingOptions::HERITAGE_CLAUSE;
    return ParseTypeReference(&options);
}

ir::Expression *Parser::ParseSuperClassReference()
{
    return Lexer()->TryEatTokenType(lexer::TokenType::KEYW_EXTENDS) ? ParseHeritageType() : nullptr;
}

static bool IsClassMemberAccessModifier(lexer::TokenType type)
{
    return type == lexer::TokenType::KEYW_PUBLIC || type == lexer::TokenType::KEYW_PRIVATE ||
           type == lexer::TokenType::KEYW_PROTECTED;
}

void Parser::ReportAccessModifierError(const lexer::Token &token)
{
    const auto keywordType = token.KeywordType();
    if (InAmbientContext() && keywordType != lexer::TokenType::KEYW_PUBLIC &&
        keywordType != lexer::TokenType::KEYW_PROTECTED) {
        LogError(diagnostic::AMBIENT_MEMBER_ACCESS_MODIFIER, {token.ToString()}, token.Start());
    }
}

std::tuple<ir::ModifierFlags, bool, bool> Parser::ParseClassMemberAccessModifiers()
{
    if (!IsClassMemberAccessModifier(Lexer()->GetToken().Type())) {
        return {ir::ModifierFlags::PUBLIC, false, true};
    }

    char32_t nextCp = Lexer()->Lookahead();
    if (nextCp == lexer::LEX_CHAR_EQUALS || nextCp == lexer::LEX_CHAR_COLON || nextCp == lexer::LEX_CHAR_LEFT_PAREN) {
        return {ir::ModifierFlags::NONE, false, false};
    }

    ir::ModifierFlags accessFlag = ir::ModifierFlags::NONE;

    const auto token = Lexer()->GetToken();

    switch (token.KeywordType()) {
        case lexer::TokenType::KEYW_PUBLIC: {
            accessFlag = ir::ModifierFlags::PUBLIC;
            break;
        }
        case lexer::TokenType::KEYW_PRIVATE: {
            accessFlag = ir::ModifierFlags::PRIVATE;
            break;
        }
        case lexer::TokenType::KEYW_PROTECTED: {
            accessFlag = ir::ModifierFlags::PROTECTED;
            break;
        }
        case lexer::TokenType::EOS: {  // process invalid tokenType
            return {ir::ModifierFlags::NONE, false, false};
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    ReportAccessModifierError(token);

    if (((GetContext().Status() & ParserStatus::FUNCTION) != 0) &&
        (accessFlag == ir::ModifierFlags::PUBLIC || accessFlag == ir::ModifierFlags::PRIVATE ||
         accessFlag == ir::ModifierFlags::PROTECTED)) {
        LogError(diagnostic::LOCAL_ACCESS_MODIFIER, {}, Lexer()->GetToken().Start());
    }

    Lexer()->NextToken();
    return {accessFlag, true, false};
}

static bool FollowsMemberName(char32_t cp)
{
    return cp == lexer::LEX_CHAR_EQUALS || cp == lexer::LEX_CHAR_COLON || cp == lexer::LEX_CHAR_LEFT_PAREN ||
           cp == lexer::LEX_CHAR_LESS_THAN || cp == lexer::LEX_CHAR_QUESTION;
}

static bool IsClassFieldModifier(lexer::TokenType type)
{
    return type == lexer::TokenType::KEYW_STATIC || type == lexer::TokenType::KEYW_READONLY;
}

void Parser::ParseClassFieldModifiers(ir::ModifierFlags &memberModifiers)
{
    while (IsClassFieldModifier(Lexer()->GetToken().KeywordType())) {
        if (FollowsMemberName(Lexer()->Lookahead())) {
            return;
        }

        ir::ModifierFlags currentFlag;

        switch (Lexer()->GetToken().KeywordType()) {
            case lexer::TokenType::KEYW_STATIC: {
                currentFlag = ir::ModifierFlags::STATIC;
                break;
            }
            case lexer::TokenType::KEYW_READONLY: {
                currentFlag = ir::ModifierFlags::READONLY;
                break;
            }
            default: {
                ES2PANDA_UNREACHABLE();
            }
        }

        if ((memberModifiers & currentFlag) != 0) {
            LogError(diagnostic::DUPLICATE_MODIFIER, {TokenToString(Lexer()->GetToken().KeywordType())});
        }

        Lexer()->NextToken();
        memberModifiers |= currentFlag;
    }
}

bool Parser::IsClassMethodModifier(lexer::TokenType type) noexcept
{
    switch (type) {
        case lexer::TokenType::KEYW_STATIC:
        case lexer::TokenType::KEYW_FINAL:
        case lexer::TokenType::KEYW_NATIVE:
        case lexer::TokenType::KEYW_ASYNC:
        case lexer::TokenType::KEYW_OVERRIDE:
        case lexer::TokenType::KEYW_ABSTRACT: {
            return true;
        }
        default: {
            break;
        }
    }

    return false;
}

ir::AstNode *Parser::TryParseAmbientSignature(ir::ModifierFlags modifiers, bool isDefault)
{
    using TT = lexer::TokenType;
    if (Lexer()->GetToken().Type() == TT::PUNCTUATOR_LEFT_PARENTHESIS) {
        auto *name = CreateInvokeIdentifier();
        auto *method = ParseClassMethodDefinition(name, modifiers | ir::ModifierFlags::STATIC, isDefault);
        method->SetStart(name->Start());
        return method;
    }
    if (Lexer()->GetToken().Type() != TT::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        return nullptr;
    }
    // A dotted member name and an index signature can both start with '[Symbol'.
    const auto start = Lexer()->Save();
    Lexer()->NextToken();
    if (Lexer()->GetToken().Type() == TT::LITERAL_IDENT && Lexer()->Lookahead() == lexer::LEX_CHAR_DOT) {
        Lexer()->Rewind(start);
        return nullptr;
    }
    return ParseAmbientSignature(start.GetToken().Start());
}

// Helper method for ir::ModifierFlags Parser::ParseClassMethodModifiers(bool seenStatic)
ir::ModifierFlags Parser::ParseClassMethodModifierFlag()
{
    ir::ModifierFlags currentFlag = ir::ModifierFlags::NONE;

    switch (Lexer()->GetToken().KeywordType()) {
        case lexer::TokenType::KEYW_STATIC: {
            currentFlag = ir::ModifierFlags::STATIC;
            break;
        }
        case lexer::TokenType::KEYW_FINAL: {
            currentFlag = ir::ModifierFlags::FINAL;
            break;
        }
        case lexer::TokenType::KEYW_NATIVE: {
            currentFlag = ir::ModifierFlags::NATIVE;
            break;
        }
        case lexer::TokenType::KEYW_ASYNC: {
            currentFlag = ir::ModifierFlags::ASYNC;
            break;
        }
        case lexer::TokenType::KEYW_OVERRIDE: {
            currentFlag = ir::ModifierFlags::OVERRIDE;
            break;
        }
        case lexer::TokenType::KEYW_ABSTRACT: {
            currentFlag = ir::ModifierFlags::ABSTRACT;
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    return currentFlag;
}

void Parser::ParseClassMethodModifiers(ir::ModifierFlags &memberModifiers)
{
    while (IsClassMethodModifier(Lexer()->GetToken().KeywordType())) {
        if (FollowsMemberName(Lexer()->Lookahead())) {
            return;
        }

        auto currentFlag = ParseClassMethodModifierFlag();
        if ((memberModifiers & currentFlag) != 0) {
            LogError(diagnostic::DUPLICATE_MODIFIER, {TokenToString(Lexer()->GetToken().KeywordType())});
        } else if (currentFlag == ir::ModifierFlags::ASYNC && InAmbientContext()) {
            LogError(diagnostic::ASYNC_IN_AMBIENT_CONTEXT);
        }

        Lexer()->NextToken();
        memberModifiers |= currentFlag;
    }
}

ir::TypeNode *Parser::ConvertToOptionalUnionType(ir::TypeNode *typeAnno)
{
    if (typeAnno == nullptr) {
        return nullptr;
    }

    ArenaVector<ir::TypeNode *> types(Allocator()->Adapter());
    if (typeAnno->IsUnionType()) {
        auto const &members = typeAnno->AsUnionType()->Types();
        if (std::any_of(members.begin(), members.end(), [](auto *type) { return type->IsUndefinedType(); })) {
            return typeAnno;
        }
        types.reserve(members.size() + 1U);
        types.insert(types.end(), members.begin(), members.end());
    } else {
        types.reserve(2U);
        types.push_back(typeAnno);
    }
    auto *undefined = AllocNode<ir::UndefinedType>(Allocator());
    undefined->SetRange(typeAnno->Range());
    types.push_back(undefined);
    auto *result = AllocNode<ir::UnionType>(std::move(types), Allocator());
    result->SetRange(typeAnno->Range());
    return result;
}

void Parser::ValidateFieldModifiers(ir::ModifierFlags modifiers, bool optionalField, ir::Expression *initializer,
                                    lexer::SourcePosition pos)
{
    const bool isDefinite = (modifiers & ir::ModifierFlags::DEFINITE) != 0;
    const bool isStatic = (modifiers & ir::ModifierFlags::STATIC) != 0;
    const bool isOverride = (modifiers & ir::ModifierFlags::OVERRIDE) != 0;
    const bool isReadonly = (modifiers & ir::ModifierFlags::READONLY) != 0;

    if (isStatic && isOverride) {
        LogError(diagnostic::STATIC_OVERRIDE_MODIFIER, {}, pos);
        return;
    }

    if (isDefinite) {
        if (isStatic) {
            LogError(diagnostic::STATIC_LATE_FIELD, {}, pos);
        }
        if (initializer != nullptr) {
            LogError(diagnostic::LATE_FIELD_WITH_INITIALIZER, {}, pos);
        }
        if (optionalField) {
            LogError(diagnostic::CONFLICTING_FIELD_MODIFIERS, {}, pos);
        }
        if (isReadonly) {
            LogError(diagnostic::READONLY_LATE_FIELD, {}, pos);
        }
    }
}

// NOLINTNEXTLINE(google-default-arguments)
void Parser::ParseClassFieldDefinition(ir::Identifier *fieldName, ir::ModifierFlags modifiers,
                                       ArenaVector<ir::AstNode *> *declarations, bool isDefault)
{
    lexer::SourcePosition endLoc = fieldName->End();
    ir::TypeNode *typeAnnotation = nullptr;
    TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
    bool optionalField = false;

    auto start = Lexer()->GetToken().Start();
    if (Lexer()->GetToken().Type() == (lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK)) {
        endLoc = Lexer()->GetToken().End();
        modifiers |= ir::ModifierFlags::DEFINITE;
        Lexer()->NextToken();
    }
    if (Lexer()->GetToken().Type() == (lexer::TokenType::PUNCTUATOR_QUESTION_MARK)) {
        endLoc = Lexer()->GetToken().End();
        optionalField = true;
        Lexer()->NextToken();
    }
    if (Lexer()->GetToken().Type() == (lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK)) {
        endLoc = Lexer()->GetToken().End();
        modifiers |= ir::ModifierFlags::DEFINITE;
        Lexer()->NextToken();
    }
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON)) {
        typeAnnotation = ParseTypeAnnotation(&options);
        if (typeAnnotation == nullptr) {
            LogError(diagnostic::EXPECTED_TYPE);
            return;
        }

        endLoc = typeAnnotation->End();
    }

    typeAnnotation = optionalField ? ConvertToOptionalUnionType(typeAnnotation) : typeAnnotation;

    ir::Expression *initializer = nullptr;
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION)) {
        if (InAmbientContext() && typeAnnotation != nullptr &&
            Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD) {
            modifiers |= ir::ModifierFlags::FIELD_DEFAULT;
            endLoc = Lexer()->GetToken().End();
            Lexer()->NextToken();
        } else {
            initializer = ParseExpression();
            if (InAmbientContext() && !fieldName->IsErrorPlaceHolder()) {
                LogError(diagnostic::AMBIENT_INITIALIZER, {fieldName->Name()}, initializer->Start());
            }
        }
    } else if (typeAnnotation == nullptr) {
        typeAnnotation = AllocNode<ir::BrokenTypeNode>(Allocator());
        typeAnnotation->SetRange({endLoc, endLoc});
        LogError(diagnostic::MISSING_FIELD_TYPE, {}, endLoc);
    }

    ValidateFieldModifiers(modifiers, optionalField, initializer, start);

    auto *field = AllocNode<ir::ClassProperty>(fieldName, initializer, typeAnnotation, modifiers, Allocator(), false);
    ES2PANDA_ASSERT(field != nullptr);
    field->SetDefaultAccessModifier(isDefault);
    if (optionalField) {
        field->AddModifiers(ir::ModifierFlags::OPTIONAL);
    }
    field->SetRange({fieldName->Start(), initializer != nullptr ? initializer->End() : endLoc});

    declarations->push_back(field);
}

ir::MethodDefinition *Parser::ParseClassMethodDefinition(ir::Identifier *methodName, ir::ModifierFlags modifiers,
                                                         bool isDefault)
{
    auto newStatus = ParserStatus::NEED_RETURN_TYPE | ParserStatus::ALLOW_SUPER;
    auto methodKind = ir::MethodDefinitionKind::METHOD;

    if ((modifiers & ir::ModifierFlags::CONSTRUCTOR) != 0) {
        newStatus = ParserStatus::CONSTRUCTOR_FUNCTION | ParserStatus::ALLOW_SUPER | ParserStatus::ALLOW_SUPER_CALL;
        methodKind = ir::MethodDefinitionKind::CONSTRUCTOR;
    }

    if ((modifiers & ir::ModifierFlags::ASYNC) != 0) {
        newStatus |= ParserStatus::ASYNC_FUNCTION;
    }

    if ((modifiers & ir::ModifierFlags::STATIC) == 0) {
        newStatus |= ParserStatus::ALLOW_THIS_TYPE;
    }

    ir::ScriptFunction *func = ParseFunction(newStatus);
    ES2PANDA_ASSERT(func != nullptr);
    func->SetIdent(methodName);
    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);
    ES2PANDA_ASSERT(funcExpr != nullptr);
    funcExpr->SetRange(func->Range());
    func->AddModifiers(modifiers);

    auto *id = methodName->Clone(Allocator(), nullptr);
    ES2PANDA_ASSERT(id != nullptr);
    auto *method = AllocNode<ir::MethodDefinition>(methodKind, id, funcExpr, modifiers, Allocator(), false);
    ES2PANDA_ASSERT(method != nullptr);
    method->SetDefaultAccessModifier(isDefault);
    method->SetRange(funcExpr->Range());
    return method;
}

ir::MethodDefinition *Parser::ParseClassMethod(ClassElementDescriptor *desc,
                                               const ArenaVector<ir::AstNode *> &properties, ir::Expression *propName,
                                               lexer::SourcePosition *propEnd)
{
    if (desc->methodKind != ir::MethodDefinitionKind::SET &&
        (desc->newStatus & ParserStatus::CONSTRUCTOR_FUNCTION) == 0) {
        desc->newStatus |= ParserStatus::NEED_RETURN_TYPE;
    }

    ir::ScriptFunction *func = ParseFunction(desc->newStatus);
    ES2PANDA_ASSERT(func != nullptr);
    if (propName->IsIdentifier()) {
        ES2PANDA_ASSERT(propName->Parent() == nullptr);
        func->SetIdent(propName->AsIdentifier());
    }

    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);
    ES2PANDA_ASSERT(funcExpr != nullptr);
    funcExpr->SetRange(func->Range());

    if (desc->methodKind == ir::MethodDefinitionKind::SET) {
        ValidateClassSetter(desc, properties, propName, func);
    } else if (desc->methodKind == ir::MethodDefinitionKind::GET) {
        ValidateClassGetter(desc, properties, propName, func);
    }

    *propEnd = func->End();
    func->AddFlag(ir::ScriptFunctionFlags::METHOD);
    auto *method =
        AllocNode<ir::MethodDefinition>(desc->methodKind, propName->Clone(Allocator(), nullptr)->AsExpression(),
                                        funcExpr, desc->modifiers, Allocator(), desc->isComputed);
    ES2PANDA_ASSERT(method != nullptr);
    method->SetRange(funcExpr->Range());

    return method;
}

void Parser::UpdateMemberModifiers(ir::ModifierFlags &memberModifiers, bool &seenStatic)
{
    if (InAmbientContext()) {
        memberModifiers |= ir::ModifierFlags::DECLARE;
    }

    char32_t nextCp = Lexer()->Lookahead();
    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_STATIC && nextCp != lexer::LEX_CHAR_EQUALS &&
        nextCp != lexer::LEX_CHAR_COLON && nextCp != lexer::LEX_CHAR_LEFT_PAREN &&
        nextCp != lexer::LEX_CHAR_LESS_THAN) {
        Lexer()->NextToken();
        memberModifiers |= ir::ModifierFlags::STATIC;
        seenStatic = true;
    } else {
        seenStatic = false;
    }

    ir::ModifierFlags previousMemberModifiers;
    do {
        previousMemberModifiers = memberModifiers;
        RejectDeclareModifier(/* member */ true);
        if (IsClassFieldModifier(Lexer()->GetToken().KeywordType())) {
            ParseClassFieldModifiers(memberModifiers);
        } else if (IsClassMethodModifier(Lexer()->GetToken().Type())) {
            ParseClassMethodModifiers(memberModifiers);
        }

        // if there is no new modifier among the memberModifiers, we processed everything we could, we can stop
    } while (previousMemberModifiers != memberModifiers);

    if ((memberModifiers & ir::ModifierFlags::ASYNC) != 0) {
        if ((memberModifiers & ir::ModifierFlags::NATIVE) != 0) {
            LogError(diagnostic::ASYNC_NATIVE_CONFLICT);
        } else if ((memberModifiers & ir::ModifierFlags::ABSTRACT) != 0) {
            LogError(diagnostic::ABSTRACT_ASYNC_METHOD);
        }
    }
}

std::tuple<bool, bool, bool> Parser::HandleClassElementModifiers(ir::ModifierFlags &memberModifiers)
{
    RejectDeclareModifier(/* member */ true);
    auto [modifierFlags, isStepToken, isDefault] = ParseClassMemberAccessModifiers();
    memberModifiers |= modifierFlags;

    bool seenStatic = false;
    UpdateMemberModifiers(memberModifiers, seenStatic);

    return {seenStatic, isStepToken, isDefault};
}

ir::AstNode *Parser::ParseClassElement(const ArenaVector<ir::AstNode *> &properties, ir::ModifierFlags flags)
{
    auto startLoc = Lexer()->GetToken().Start();

    ArenaVector<ir::AnnotationUsage *> annotations(Allocator()->Adapter());
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_AT) {
        EatLeadingAtForAnnotation();
        annotations = ParseAnnotations(false);
    }

    ir::ModifierFlags memberModifiers = ir::ModifierFlags::NONE;
    auto savedPos = Lexer()->Save();  // NOLINT(clang-analyzer-deadcode.DeadStores)

    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_STATIC &&
        Lexer()->Lookahead() == lexer::LEX_CHAR_LEFT_BRACE) {
        return ParseClassStaticBlock();
    }

    auto [seenStatic, isStepToken, isDefault] = HandleClassElementModifiers(memberModifiers);
    if (auto *invalid = RejectOverloadList()) {
        return invalid;
    }

    ir::AstNode *result = nullptr;
    const auto &token = Lexer()->GetToken();
    const auto memberStart = token.Start();
    const auto next = Lexer()->Lookahead();
    using TT = lexer::TokenType;
    if (next == lexer::LEX_CHAR_LEFT_PAREN && (token.Type() == TT::KEYW_FOR || token.Type() == TT::KEYW_WHILE ||
                                               token.Type() == TT::KEYW_IF || token.Type() == TT::KEYW_SWITCH)) {
        // Recover a misplaced statement as a unit. Keep method-shaped declarations
        // such as 'if()' and 'if(x: int)' on the reserved-name path.
        const auto first = PeekToken(2).Type();
        const auto second = PeekToken(3).Type();
        if (first != TT::PUNCTUATOR_RIGHT_PARENTHESIS && first != TT::PUNCTUATOR_AT &&
            first != TT::PUNCTUATOR_PERIOD_PERIOD_PERIOD && second != TT::PUNCTUATOR_COLON &&
            second != TT::PUNCTUATOR_QUESTION_MARK) {
            LogUnexpectedToken(token);
            FunctionContext functionContext(this, ParserStatus::FUNCTION);
            ParseStatement();
            return AllocBrokenStatement({memberStart, Lexer()->GetToken().Start()});
        }
    }
    if (token.IsKeyword() && (next == lexer::LEX_CHAR_COLON ||
                              (next == lexer::LEX_CHAR_LEFT_PAREN && token.Type() != lexer::TokenType::KEYW_CONSTRUCTOR))) {
        result = ParseInnerRest(properties, memberModifiers, startLoc, isDefault);
        ApplyAnnotationsToClassElement(result, std::move(annotations), memberStart);
        return result;
    }
    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::KEYW_INTERFACE:
        case lexer::TokenType::KEYW_CLASS:
        case lexer::TokenType::KEYW_ENUM:
            result = ParseInnerTypeDeclaration(memberModifiers, savedPos, isStepToken, seenStatic);
            break;
        case lexer::TokenType::LITERAL_IDENT: {
            if (StartsLiteralClass() || StartsNamedDeclaration(lexer::TokenType::KEYW_STRUCT)) {
                result = ParseInnerTypeDeclaration(memberModifiers, savedPos, isStepToken, seenStatic);
            } else if (StartsNamedDeclaration(lexer::TokenType::KEYW_NAMESPACE)) {
                result = ParseNamespace(flags);
            } else {
                result = ParseInnerRest(properties, memberModifiers, startLoc, isDefault);
            }
            break;
        }
        case lexer::TokenType::KEYW_CONSTRUCTOR:
            result = ParseInnerConstructorDeclaration(memberModifiers, startLoc, isDefault);
            break;
        case lexer::TokenType::KEYW_PUBLIC:
        case lexer::TokenType::KEYW_PRIVATE:
        case lexer::TokenType::KEYW_PROTECTED: {
            LogError(diagnostic::MISPLACED_ACCESS_MODIFIER);
            Lexer()->NextToken();
            return AllocBrokenStatement(memberStart);
        }
        default: {
            result = ParseInnerRest(properties, memberModifiers, startLoc, isDefault);
            break;
        }
    }
    ApplyAnnotationsToClassElement(result, std::move(annotations), memberStart);
    return result;
}

void *Parser::ApplyAnnotationsToClassElement(ir::AstNode *property, ArenaVector<ir::AnnotationUsage *> &&annotations,
                                             lexer::SourcePosition pos)
{
    if (property == nullptr) {
        return nullptr;
    }

    if (annotations.empty()) {
        return property;
    }

    if (property->IsTSInterfaceBody()) {
        for (auto *node : property->AsTSInterfaceBody()->Body()) {
            ArenaVector<ir::AnnotationUsage *> cloneAnnotations(Allocator()->Adapter());
            for (auto *annotationUsage : annotations) {
                auto cloneAnnotationUsage = annotationUsage->Clone(Allocator(), node);
                ES2PANDA_ASSERT(cloneAnnotationUsage != nullptr);
                cloneAnnotations.push_back(cloneAnnotationUsage->AsAnnotationUsage());
            }
            ApplyAnnotationsToNode(node, std::move(cloneAnnotations), pos);
        }
    } else {
        ApplyAnnotationsToNode(property, std::move(annotations), pos);
    }

    return property;
}

ir::MethodDefinition *Parser::ParseClassGetterSetterMethod(const ArenaVector<ir::AstNode *> &properties,
                                                           const ir::ModifierFlags memberModifiers, bool isDefault)
{
    ClassElementDescriptor desc;
    desc.methodKind = Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_GET ? ir::MethodDefinitionKind::GET
                                                                                      : ir::MethodDefinitionKind::SET;
    desc.propStart = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat get/set
    auto *methodName = ExpectIdentifier();
    ES2PANDA_ASSERT(methodName != nullptr);

    desc.newStatus = ParserStatus::ALLOW_SUPER;
    desc.modifiers = memberModifiers;

    lexer::SourcePosition propEnd = methodName->End();
    ir::MethodDefinition *method = ParseClassMethod(&desc, properties, methodName, &propEnd);
    ES2PANDA_ASSERT(method != nullptr);
    method->SetDefaultAccessModifier(isDefault);
    auto *func = method->Function();
    ES2PANDA_ASSERT(func != nullptr);
    func->AddModifiers(desc.modifiers);
    method->SetRange({desc.propStart, propEnd});
    if (desc.methodKind == ir::MethodDefinitionKind::GET) {
        func->AddFlag(ir::ScriptFunctionFlags::GETTER);
    } else {
        func->AddFlag(ir::ScriptFunctionFlags::SETTER);
    }

    return method;
}

ir::AstNode *Parser::ParseInterfaceGetterSetterMethod()
{
    auto methodKind = Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_GET ? ir::MethodDefinitionKind::GET
                                                                                      : ir::MethodDefinitionKind::SET;
    Lexer()->NextToken();  // eat get/set
    auto *name = ExpectIdentifier();
    if (name->IsErrorPlaceHolder()) {
        return AllocBrokenExpression(name->Range());
    }
    auto *method = ParseInterfaceMethod(name, ir::ModifierFlags::PUBLIC, methodKind);
    auto *id = method->Id();
    auto *func = method->Function();
    ES2PANDA_ASSERT(id != nullptr);
    ES2PANDA_ASSERT(func != nullptr);
    if (methodKind == ir::MethodDefinitionKind::GET) {
        func->AddFlag(ir::ScriptFunctionFlags::GETTER);
    } else {
        func->AddFlag(ir::ScriptFunctionFlags::SETTER);
    }

    func->SetIdent(id->Clone(Allocator(), nullptr));
    func->AddModifiers(method->Modifiers());

    bool hasReturn = func->ReturnTypeAnnotation() != nullptr;
    if (hasReturn && methodKind == ir::MethodDefinitionKind::SET) {
        LogError(diagnostic::SETTER_RETURN_TYPE, {}, func->Range().start);
    }

    return method;
}

ir::TSInterfaceDeclaration *Parser::ParseInterfaceBody(ir::Identifier *name, bool isStatic)
{
    GetContext().Status() |= ParserStatus::ALLOW_THIS_TYPE;

    ir::TSTypeParameterDeclaration *typeParamDecl = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN) {
        auto options =
            TypeAnnotationParsingOptions::REPORT_ERROR | TypeAnnotationParsingOptions::ALLOW_DECLARATION_SITE_VARIANCE;
        typeParamDecl = ParseTypeParameterDeclaration(&options);
    }

    ArenaVector<ir::TSInterfaceHeritage *> extends(Allocator()->Adapter());
    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_EXTENDS) {
        extends = ParseInterfaceExtendsClause();
    }

    lexer::SourcePosition bodyStart = Lexer()->GetToken().Start();
    const bool deferred = SkipDeclarationBody();
    auto members = deferred ? ArenaVector<ir::AstNode *>(Allocator()->Adapter()) : ParseTypeLiteralOrInterface();
    auto *body = AllocNode<ir::TSInterfaceBody>(std::move(members));
    ES2PANDA_ASSERT(body != nullptr);
    body->SetRange({bodyStart, Lexer()->GetToken().End()});

    const auto isExternal = IsExternal();
    auto *interfaceDecl = AllocNode<ir::TSInterfaceDeclaration>(
        Allocator(), std::move(extends),
        ir::TSInterfaceDeclaration::ConstructorData {name, typeParamDecl, body, isStatic, isExternal});
    if (deferred) {
        regions_.emplace(interfaceDecl, Region {bodyStart.index, GetContext().Status()});
    }

    Lexer()->NextToken();
    GetContext().Status() &= ~ParserStatus::ALLOW_THIS_TYPE;

    return interfaceDecl;
}

ir::Statement *Parser::ParseInterfaceDeclaration(bool isStatic)
{
    lexer::SourcePosition interfaceStart = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat interface keyword

    auto *id = ParseDeclaredTypeName();

    auto *declNode = ParseInterfaceBody(id, isStatic);
    ES2PANDA_ASSERT(declNode != nullptr);

    declNode->SetRange({interfaceStart, declNode->Body()->Range().end});
    return declNode;
}

// NOLINTNEXTLINE(google-default-arguments)
ir::ClassDefinition *Parser::ParseClassDefinition(ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags flags)
{
    Lexer()->NextToken();

    ir::Identifier *identNode = ParseDeclaredTypeName();
    ir::TSTypeParameterDeclaration *typeParamDecl = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN) {
        auto options =
            TypeAnnotationParsingOptions::REPORT_ERROR | TypeAnnotationParsingOptions::ALLOW_DECLARATION_SITE_VARIANCE;
        typeParamDecl = ParseTypeParameterDeclaration(&options);
    }

    // Parse SuperClass
    auto [superClass, superTypeParams] = ParseSuperClass();

    if (superClass != nullptr) {
        GetContext().Status() |= ParserStatus::ALLOW_SUPER;
    }

    if (InAmbientContext()) {
        flags |= ir::ModifierFlags::DECLARE;
    }

    // Parse implements clause
    ArenaVector<ir::TSClassImplements *> implements(Allocator()->Adapter());
    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_IMPLEMENTS) {
        Lexer()->NextToken();
        implements = ParseClassImplementClause();
    }

    ArenaVector<ir::AstNode *> properties(Allocator()->Adapter());
    ir::MethodDefinition *ctor = nullptr;
    lexer::SourceRange bodyRange;
    const auto bodyStart = Lexer()->GetToken().Start();
    const bool deferred = SkipDeclarationBody();

    if (deferred) {
        bodyRange = {bodyStart, Lexer()->GetToken().End()};
        Lexer()->NextToken();
    } else if ((flags & ir::ModifierFlags::DECLARE) != 0U &&
        Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        // without ClassBody
        bodyRange = lexer::SourceRange {Lexer()->GetToken().Start(), Lexer()->GetToken().Start()};
        LogError(diagnostic::AMBIENT_CLASS_MISSING_BODY);
    } else {
        ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_BRACE, false);

        if (Lexer()->GetToken().Type() == lexer::TokenType::EOS) {
            bodyRange = Lexer()->GetToken().Loc();
        } else {
            std::tie(ctor, properties, bodyRange) = ParseClassBody(modifiers, flags);
        }
    }

    auto *classDefinition =
        AllocNode<ir::ClassDefinition>(Allocator(), identNode, typeParamDecl, superTypeParams, std::move(implements),
                                       ctor, superClass, std::move(properties), modifiers, flags);
    ES2PANDA_ASSERT(classDefinition != nullptr);

    classDefinition->SetRange({identNode->Start(), bodyRange.end});
    if (deferred) {
        regions_.emplace(classDefinition, Region {bodyStart.index, GetContext().Status()});
    }

    GetContext().Status() &= ~ParserStatus::ALLOW_SUPER;

    return classDefinition;
}

ir::ModifierFlags Parser::ParseInterfaceMethodModifiers()
{
    if (Lexer()->GetToken().IsKeyword() && FollowsMemberName(Lexer()->Lookahead())) {
        return ir::ModifierFlags::PUBLIC;
    }
    if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT ||
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET ||
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
        return ir::ModifierFlags::PUBLIC;
    }

    if ((GetContext().Status() & ParserStatus::FUNCTION) != 0) {
        if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_PRIVATE) {
            LogError(diagnostic::LOCAL_ACCESS_MODIFIER, {}, Lexer()->GetToken().Start());
        }
    }

    // NOTE(pantos): The 'private' modifier is only allowed for default methods, it is checked later for properties
    const auto keywordType = Lexer()->GetToken().KeywordType();
    const bool isPrivate = (keywordType == lexer::TokenType::KEYW_PRIVATE);
    const bool isDefaultInAmbient = (keywordType == lexer::TokenType::KEYW_DEFAULT) && InAmbientContext();
    if (!isPrivate && !isDefaultInAmbient) {
        LogError(diagnostic::EXPECTED_IDENTIFIER_GOT_TOKEN, {Lexer()->GetToken().ToString()}, Lexer()->GetToken().Start());
    }
    Lexer()->NextToken();
    const auto accessFlag = isPrivate ? ir::ModifierFlags::PRIVATE : ir::ModifierFlags::PUBLIC;
    return isDefaultInAmbient ? ir::ModifierFlags::DEFAULT | accessFlag : accessFlag;
}

ir::TypeNode *Parser::ParseInterfaceTypeAnnotation()
{
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON) &&
        Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT &&
        Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE) {
        LogError(diagnostic::MISSING_INTERFACE_FIELD_TYPE);
        Lexer()->GetToken().SetTokenType(lexer::TokenType::PUNCTUATOR_COLON);
        Lexer()->NextToken();
    }

    TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
    return ParseTypeAnnotation(&options);
}

void Parser::ParseInterfaceModifiers(ir::ModifierFlags &fieldModifiers, bool &optionalField)
{
    auto processDefinite = [this, &fieldModifiers]() {
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            Lexer()->NextToken();
            fieldModifiers |= ir::ModifierFlags::DEFINITE;
            return true;
        }
        return false;
    };
    auto start = Lexer()->GetToken().Start();
    processDefinite();

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_QUESTION_MARK) {
        Lexer()->NextToken();
        optionalField = true;
    }

    processDefinite();

    if ((fieldModifiers & ir::ModifierFlags::DEFINITE) != 0) {
        LogError(diagnostic::INTERFACE_PROPERTY_WITH_DEFINITE_ASSIGNMENT, {}, start);
    }

    if ((fieldModifiers & ir::ModifierFlags::DEFINITE) != 0 && optionalField) {
        LogError(diagnostic::CONFLICTING_FIELD_MODIFIERS, {}, start);
    }
}

ir::AstNode *Parser::ParseInterfaceField(ir::Identifier *name)
{
    ir::ModifierFlags fieldModifiers = ir::ModifierFlags::PUBLIC;
    if (InAmbientContext()) {
        fieldModifiers |= ir::ModifierFlags::DECLARE;
    }
    bool optionalField = false;
    ParseInterfaceModifiers(fieldModifiers, optionalField);

    auto *typeAnnotation = ParseInterfaceTypeAnnotation();
    if (name->IsErrorPlaceHolder()) {
        return AllocBrokenExpression(name->Range());
    }
    auto *field = AllocNode<ir::ClassProperty>(name, nullptr, typeAnnotation, fieldModifiers, Allocator(), false);
    field->SetEnd(typeAnnotation->End());

    if (optionalField) {
        field->AddModifiers(ir::ModifierFlags::OPTIONAL);
    }

    return field;
}

static lexer::SourcePosition GetEndLoc(ir::BlockStatement *body, ir::ScriptFunction *func, lexer::Lexer *lexer)
{
    if (body != nullptr) {
        return body->End();
    }

    if (func->ReturnTypeAnnotation() != nullptr) {
        return func->ReturnTypeAnnotation()->End();
    }

    if (!func->Params().empty()) {
        return func->Params().back()->End();
    }

    return lexer->GetToken().End();
}

void Parser::ThrowOptionalMethodErrorIfNeeded()
{
    if ((Lexer()->Lookahead() == lexer::LEX_CHAR_LEFT_PAREN || Lexer()->Lookahead() == lexer::LEX_CHAR_LESS_THAN) &&
        Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_QUESTION_MARK)) {
        LogError(diagnostic::UNSUPPORTED_OPTIONAL_METHOD, {});
    }
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
ir::MethodDefinition *Parser::ParseInterfaceMethod(ir::Identifier *name, ir::ModifierFlags flags,
                                                    ir::MethodDefinitionKind methodKind)
{
    FunctionContext functionContext(this, ParserStatus::FUNCTION);

    ThrowOptionalMethodErrorIfNeeded();

    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();

    auto [signature, throwMarker] = ParseFunctionSignature(ParserStatus::NEED_RETURN_TYPE);

    // Keep a stray word before the body or terminator in this signature.
    auto const &token = Lexer()->GetToken();
    if (token.Type() == lexer::TokenType::LITERAL_IDENT && !token.NewLine()) {
        auto const next = Lexer()->Lookahead();
        if (next == lexer::LEX_CHAR_LEFT_BRACE || next == lexer::LEX_CHAR_SEMICOLON) {
            LogUnexpectedToken(token);
            Lexer()->NextToken();
        }
    }

    ir::BlockStatement *body = nullptr;

    bool isDeclare = InAmbientContext();
    if (isDeclare) {
        flags |= ir::ModifierFlags::DECLARE;
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        if (isDeclare) {
            LogError(diagnostic::IMPLEMENTATION_IN_AMBIENT_CONTEXT);
        } else if (methodKind == ir::MethodDefinitionKind::SET || methodKind == ir::MethodDefinitionKind::GET) {
            LogError(diagnostic::NON_ABSTRACT_INTERFACE_ACCESSOR, {}, startLoc);
        }
        body = ParseBlockStatement();
    } else if ((flags & (ir::ModifierFlags::PRIVATE)) != 0 && !isDeclare) {
        LogError(diagnostic::PRIVATE_INTERFACE_METHOD_WITHOUT_BODY, {}, startLoc);
    }

    functionContext.AddFlag(throwMarker);

    if ((GetContext().Status() & ParserStatus::FUNCTION_HAS_RETURN_STATEMENT) != 0) {
        functionContext.AddFlag(ir::ScriptFunctionFlags::HAS_RETURN);
        GetContext().Status() ^= ParserStatus::FUNCTION_HAS_RETURN_STATEMENT;
    }

    auto *func = AllocNode<ir::ScriptFunction>(
        Allocator(),
        ir::ScriptFunction::ScriptFunctionData {body, std::move(signature), functionContext.Flags(), flags});
    ES2PANDA_ASSERT(func != nullptr);
    if ((flags & ir::ModifierFlags::STATIC) == 0 && (flags & ir::ModifierFlags::DEFAULT) == 0 && body == nullptr) {
        func->AddModifiers(ir::ModifierFlags::ABSTRACT);
    }
    func->SetRange({name->Start(), GetEndLoc(body, func, Lexer())});
    ValidateGetterSetter(methodKind, func);
    auto *funcExpr = AllocNode<ir::FunctionExpression>(func);
    ES2PANDA_ASSERT(funcExpr != nullptr);
    funcExpr->SetRange(func->Range());
    func->AddFlag(ir::ScriptFunctionFlags::METHOD);

    func->SetIdent(name);
    ES2PANDA_ASSERT(name->Clone(Allocator(), nullptr) != nullptr);
    auto *method = AllocNode<ir::MethodDefinition>(methodKind, name->Clone(Allocator(), nullptr)->AsExpression(),
                                                   funcExpr, flags, Allocator(), false);
    ES2PANDA_ASSERT(method != nullptr);
    method->SetRange(funcExpr->Range());

    return method;
}

ir::AstNode *Parser::ParseAnnotationsInInterfaceBody()
{
    EatLeadingAtForAnnotation();

    auto annotations = ParseAnnotations(false);
    auto savePos = Lexer()->GetToken().Start();
    ir::AstNode *result = ParseTypeLiteralOrInterfaceMember();
    if (result != nullptr) {
        ApplyAnnotationsToNode(result, std::move(annotations), savePos);
    }
    return result;
}

void Parser::LookForOptionalMethod(char32_t &nextCp)
{
    if (nextCp == lexer::LEX_CHAR_QUESTION) {
        const auto startPos = Lexer()->Save();
        Lexer()->NextToken();
        if (Lexer()->Lookahead() == lexer::LEX_CHAR_LEFT_PAREN || Lexer()->Lookahead() == lexer::LEX_CHAR_LESS_THAN) {
            nextCp = Lexer()->Lookahead();
        }
        Lexer()->Rewind(startPos);
    }
}

ir::AstNode *Parser::ParseTypeLiteralOrInterfaceMember()
{
    RejectDeclareModifier(/* member */ true);
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_AT) {
        return ParseAnnotationsInInterfaceBody();
    }

    auto keyword = Lexer()->GetToken().KeywordType();
    if ((keyword == lexer::TokenType::KEYW_GET || keyword == lexer::TokenType::KEYW_SET) &&
        !FollowsMemberName(Lexer()->Lookahead())) {
        return ParseInterfaceGetterSetterMethod();
    }

    if (keyword == lexer::TokenType::KEYW_NEW && Lexer()->Lookahead() == lexer::LEX_CHAR_LEFT_PAREN) {
        auto range = Lexer()->GetToken().Loc();
        LogError(diagnostic::INTERFACE_CONSTRUCTOR_SIGNATURE);
        Lexer()->NextToken();
        return AllocBrokenExpression(range);
    }
    if (keyword == lexer::TokenType::KEYW_OVERRIDE && !FollowsMemberName(Lexer()->Lookahead())) {
        LogError(diagnostic::OVERRIDE_IN_INTERFACE);
        Lexer()->NextToken();
    }
    auto modLoc = Lexer()->GetToken().Start();
    ir::ModifierFlags modifiers = ParseInterfaceMethodModifiers();
    if (auto *invalid = RejectOverloadList()) {
        return invalid;
    }
    auto startLoc = Lexer()->GetToken().Start();
    const bool isReadonly = StartsNamedDeclaration(lexer::TokenType::KEYW_READONLY);
    if (isReadonly) {
        Lexer()->NextToken();
    }
    if (InAmbientContext()) {
        if (auto *signature = TryParseAmbientSignature(modifiers | ir::ModifierFlags::DECLARE, false)) {
            return signature;
        }
    }

    auto const &token = Lexer()->GetToken();
    auto const bracketed = token.Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET;
    auto next = Lexer()->Lookahead();
    LookForOptionalMethod(next);
    if (!bracketed && token.Type() != lexer::TokenType::LITERAL_IDENT &&
        !(token.IsKeyword() && FollowsMemberName(next))) {
        LogError(diagnostic::EXPECTED_NAME, {"member"}, startLoc);
        return AllocBrokenExpression(token.Loc());
    }

    auto *name = bracketed ? ParseBracketedMemberName() : ExpectIdentifier();
    if (bracketed && name->IsErrorPlaceHolder()) {
        return AllocBrokenExpression(name->Range());
    }
    if (bracketed || next == lexer::LEX_CHAR_LEFT_PAREN || next == lexer::LEX_CHAR_LESS_THAN) {
        if (isReadonly) {
            LogError(diagnostic::READONLY_INTERFACE_METHOD, {}, startLoc);
        }
        auto *method = ParseInterfaceMethod(name, modifiers, ir::MethodDefinitionKind::METHOD);
        method->SetStart(startLoc);
        return method;
    }

    auto *field = ParseInterfaceField(name);
    if ((modifiers & ir::ModifierFlags::PRIVATE) != 0) {
        LogError(diagnostic::EXPECTED_IDENTIFIER_GOT_TOKEN, {"private"}, modLoc);
    }
    field->SetStart(startLoc);
    if (isReadonly) {
        field->AddModifiers(ir::ModifierFlags::READONLY);
    }
    return field;
}

bool Parser::CheckClassElement(ir::AstNode *property, [[maybe_unused]] ir::MethodDefinition *&ctor,
                               [[maybe_unused]] ArenaVector<ir::AstNode *> &properties)
{
    if (property->IsClassStaticBlock()) {
        if (std::any_of(properties.cbegin(), properties.cend(),
                        [](const auto *prop) { return prop->IsClassStaticBlock(); })) {
            LogError(diagnostic::MULTIPLE_STATIC_BLOCKS, {}, property->Start());
        }

        auto *id = AllocNode<ir::Identifier>(compiler::Signatures::CCTOR, Allocator());
        property->AsClassStaticBlock()->Function()->SetIdent(id);
    }

    if (property->IsTSInterfaceBody()) {
        return CheckClassElementInterfaceBody(property, properties);
    }

    if (!property->IsMethodDefinition()) {
        return false;
    }

    auto const *const method = property->AsMethodDefinition();
    auto const *const function = method->Function();

    //  Check the special '$_get' and '$_set' methods using for object's index access
    if (method->Kind() == ir::MethodDefinitionKind::METHOD) {
        CheckPredefinedMethods(function, property->Start());
    }

    return false;  // resolve overloads later on scopes stage
}

void Parser::CheckPredefinedMethods(ir::ScriptFunction const *function, const lexer::SourcePosition &position)
{
    ES2PANDA_ASSERT(function != nullptr);
    auto const name = function->Id()->Name();

    auto const checkAsynchronous = [this, function, &name, &position]() -> void {
        if (function->IsAsyncFunc()) {
            LogError(diagnostic::ASYNC_PREDEFINED_METHOD, {std::string(name)}, position);
        }
    };

    if (name.Is(compiler::Signatures::GET_INDEX_METHOD)) {
        checkAsynchronous();

        bool isValid = function->Params().size() == 1U;
        if (isValid) {
            if (function->Params()[0]->IsBrokenExpression()) {
                return;
            }
            auto const *const param = function->Params()[0]->AsParameterExpression();
            isValid = !param->IsOptional() && !param->IsRestParameter();
        }

        if (!isValid) {
            LogError(diagnostic::INDEX_GETTER_PARAMETER_COUNT, {std::string(name)}, position);
        }
    } else if (name.Is(compiler::Signatures::SET_INDEX_METHOD)) {
        checkAsynchronous();

        bool isValid = function->Params().size() == 2U;
        if (isValid) {
            if (function->Params()[0]->IsBrokenExpression() || function->Params()[1]->IsBrokenExpression()) {
                return;
            }
            auto const *const param1 = function->Params()[0]->AsParameterExpression();
            auto const *const param2 = function->Params()[1]->AsParameterExpression();
            isValid = !param1->IsOptional() && !param1->IsRestParameter() && !param2->IsOptional() &&
                      !param2->IsRestParameter();
        }

        if (!isValid) {
            LogError(diagnostic::INDEX_SETTER_PARAMETER_COUNT, {std::string(name)}, position);
        }
    } else if (name.Is(compiler::Signatures::ITERATOR_METHOD)) {
        checkAsynchronous();

        if (!function->Params().empty()) {
            LogError(diagnostic::ITERATOR_METHOD_WITH_PARAMETERS, {std::string(name)}, position);
        }
    }
}

void Parser::RejectDeclareModifier(bool member)
{
    while (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_DECLARE) {
        auto saved = Lexer()->Save();
        Lexer()->NextToken();
        const auto &next = Lexer()->GetToken();
        // The contextual keyword is still a valid name, as in declare() or declare as T.
        const bool startsMember = next.IsKeyword() || next.Type() == lexer::TokenType::LITERAL_IDENT ||
                                  next.Type() == lexer::TokenType::PUNCTUATOR_AT ||
                                  (member && next.Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET);
        if (!startsMember || next.NewLine() || next.KeywordType() == lexer::TokenType::KEYW_AS ||
            lexer::Token::IsBinaryToken(next.Type())) {
            Lexer()->Rewind(saved);
            return;
        }

        // Older bytecode embeds declarations written with the explicit modifier.
        if (!GetProgram()->Is<util::ModuleKind::CACHE_DECL>()) {
            LogError(diagnostic::UNSUPPORTED_DECLARE_MODIFIER, {}, saved.GetToken().Start());
        }
    }
}

ir::ModifierFlags Parser::ParseExportModifiers()
{
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_DEFAULT)) {
        return ir::ModifierFlags::DEFAULT_EXPORT;
    }
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        LogError(diagnostic::UNSUPPORTED_EXPORT_ASSIGNMENT);
        return ir::ModifierFlags::NONE;
    }

    auto start = Lexer()->Save();
    if (!Lexer()->TryEatContextualKeyword(lexer::TokenType::KEYW_TYPE)) {
        return ir::ModifierFlags::EXPORT;
    }
    const auto &next = Lexer()->GetToken();
    if (next.Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        return ir::ModifierFlags::EXPORT | ir::ModifierFlags::TYPE_ONLY;
    }
    // A type alias and an export of the name 'type' both need the original token.
    if (IsTypeAliasName() || next.Type() == lexer::TokenType::PUNCTUATOR_SEMI_COLON ||
        next.Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE || next.Type() == lexer::TokenType::EOS) {
        Lexer()->Rewind(start);
    } else if (next.Type() != lexer::TokenType::KEYW_CLASS && next.Type() != lexer::TokenType::KEYW_INTERFACE &&
               next.Type() != lexer::TokenType::KEYW_ENUM && next.Type() != lexer::TokenType::KEYW_ABSTRACT &&
               next.Type() != lexer::TokenType::KEYW_FINAL) {
        if (next.NewLine()) {
            Lexer()->Rewind(start);
        } else {
            LogError(diagnostic::EXPECTED_TYPE_EXPORT);
        }
    }
    return ir::ModifierFlags::EXPORT;
}

std::pair<ir::ModifierFlags, lexer::SourcePosition> Parser::ParseMemberModifiers()
{
    auto memberModifiers = ir::ModifierFlags::STATIC | ir::ModifierFlags::PUBLIC;

    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_EXPORT)) {
        memberModifiers |= ParseExportModifiers();
    }

    if (InAmbientContext()) {
        memberModifiers |= ir::ModifierFlags::DECLARE;
    }
    RejectDeclareModifier();
    const auto modifierStart = Lexer()->GetToken().Start();
    auto functionModifiers = ir::ModifierFlags::NONE;
    while (true) {
        const auto keyword = Lexer()->GetToken().KeywordType();
        if (keyword != lexer::TokenType::KEYW_ASYNC && keyword != lexer::TokenType::KEYW_NATIVE) {
            break;
        }
        const auto flag =
            keyword == lexer::TokenType::KEYW_ASYNC ? ir::ModifierFlags::ASYNC : ir::ModifierFlags::NATIVE;
        if ((functionModifiers & flag) != 0) {
            LogError(diagnostic::DUPLICATE_MODIFIER, {TokenToString(keyword)});
        } else if (functionModifiers != ir::ModifierFlags::NONE) {
            LogError(diagnostic::ASYNC_NATIVE_CONFLICT);
        } else if (flag == ir::ModifierFlags::ASYNC && InAmbientContext()) {
            LogError(diagnostic::ASYNC_IN_AMBIENT_CONTEXT);
        }
        functionModifiers |= flag;
        Lexer()->NextToken();
        RejectDeclareModifier();
    }

    if (functionModifiers != ir::ModifierFlags::NONE) {
        const auto &next = Lexer()->GetToken();
        const bool isNative = (functionModifiers & ir::ModifierFlags::NATIVE) != 0;
        if (next.Type() == lexer::TokenType::KEYW_FUNCTION || next.KeywordType() == lexer::TokenType::KEYW_GET ||
            next.KeywordType() == lexer::TokenType::KEYW_SET) {
            // Recover a conflicting pair as a native signature, which needs no body.
            memberModifiers |= isNative ? ir::ModifierFlags::NATIVE : ir::ModifierFlags::ASYNC;
        } else {
            LogError(isNative ? diagnostic::NATIVE_ON_NON_FUNCTION_DECLARATION
                              : diagnostic::ASYNC_ON_NON_FUNCTION_DECLARATION,
                     {}, modifierStart);
        }
    }
    return std::make_pair(memberModifiers, startLoc);
}

}  // namespace ark::es2panda::parser
