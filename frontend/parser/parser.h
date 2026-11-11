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

#ifndef ES2PANDA_PARSER_CORE_PARSER_IMPL_H
#define ES2PANDA_PARSER_CORE_PARSER_IMPL_H

#include "parserForwards.h"
#include "ir/base/scriptFunctionSignature.h"
#include "lexer/token/sourceLocation.h"
#include "generated/tokenType.h"
#include "parser/context/parserContext.h"
#include "parser/parserFlags.h"
#include "util/diagnosticEngine.h"
#include "util/helpers.h"
#include "util/importPathManager.h"
#include "util/recursiveGuard.h"

namespace ark::es2panda::lexer {
enum class NextTokenFlags : uint32_t;
}  // namespace ark::es2panda::lexer

namespace ark::es2panda::util {
class Options;
class SourcePositionHelper;
class ImportPathManager;
}  // namespace ark::es2panda::util

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::ir {
class TSClassImplements;
}  // namespace ark::es2panda::ir

#include "util/arktsconfig.h"
#include "innerSourceParser.h"
#include "ir/base/classDefinition.h"
#include "ir/module/importDeclaration.h"
#include <utility>

namespace ark::es2panda::ir {
class PackageDeclaration;
enum class ClassDefinitionModifiers : uint32_t;
enum class PrimitiveKind;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::parser {

class Program;

using ENUMBITOPS_OPERATORS;

enum class TypeAnnotationParsingOptions : uint32_t {
    NO_OPTS = 0U,
    IN_UNION = 1U << 0U,
    ALLOW_CONST = 1U << 1U,
    IN_INTERSECTION = 1U << 2U,
    RESTRICT_EXTENDS = 1U << 3U,
    REPORT_ERROR = 1U << 4U,
    CAN_BE_TS_TYPE_PREDICATE = 1U << 5U,
    BREAK_AT_NEW_LINE = 1U << 6U,
    RETURN_TYPE = 1U << 7U,
    POTENTIAL_CLASS_LITERAL = 1U << 8U,
    ALLOW_INTERSECTION = 1U << 9U,
    ADD_TYPE_PARAMETER_BINDING = 1U << 10U,
    DISALLOW_PRIMARY_TYPE = 1U << 11U,
    ALLOW_WILDCARD = 1U << 12U,
    IGNORE_FUNCTION_TYPE = 1U << 13U,
    ALLOW_DECLARATION_SITE_VARIANCE = 1U << 14U,
    DISALLOW_UNION = 1U << 15U,
    POTENTIAL_NEW_ARRAY = 1U << 16U,
    ANNOTATION_NOT_ALLOW = 1U << 17U,
    INSTANCEOF = 1U << 18U,
    TYPE_ALIAS_CONTEXT = 1U << 19U,
    IGNORE_KEYW_KEYOF = 1U << 20U,
    PARENTHESIZED_TYPE = 1U << 21U
};

enum class ParseListOptions : uint32_t {
    NO_OPT = 0U,
    ALLOW_TRAILING_SEP = 1U << 0U,
    ALLOW_TYPE_KEYWORD = 1U << 1U,
};

struct SpecifiersInfo final {
    ArenaVector<ir::ImportSpecifier *> result;
    ArenaVector<ir::ImportDefaultSpecifier *> resultDefault;
    ArenaVector<ir::ExportSpecifier *> resultExportDefault;
    lexer::SourcePosition rightBackPos {};
};

struct ArrowParamState final {
    size_t openParens;
    size_t openBraces;
    size_t openBrackets;
    bool expectIdentifier;
};

class Parser final {
public:
    explicit Parser(public_lib::Context *ctx, ParserStatus status = ParserStatus::NO_OPTS);
    NO_COPY_SEMANTIC(Parser);
    NO_MOVE_SEMANTIC(Parser);
    ~Parser() = default;

    void ParseGlobal();

    util::DiagnosticEngine &DiagnosticEngine() const;

    void SetParserStatus(ParserStatus status)
    {
        GetContext().Status() |= status;
    }

    bool HasParserStatus(ParserStatus status) const noexcept
    {
        return (GetContext().Status() & status) != 0;
    }

    lexer::SourcePosition GetPositionForDiagnostic() const;

    public_lib::Context *Context() const
    {
        return ctx_;
    }

    util::ImportPathManager *GetImportPathManager()
    {
        return importPathManager_.get();
    }

private:
    static ExpressionParseFlags CarryExpressionParserFlag(ExpressionParseFlags origin, ExpressionParseFlags carry);
    static ExpressionParseFlags CarryPatternFlags(ExpressionParseFlags flags);

    void LogIfPrivateIdent(ClassElementDescriptor *desc, const diagnostic::DiagnosticKind &diagnostic,
                           const util::DiagnosticMessageParams &diagnosticParams = {});
    ir::VariableDeclaratorFlag GetFlag(VariableParsingFlags flags);

    void ValidateAccessor(ExpressionParseFlags flags);
    void CheckPropertyKeyAsyncModifier(ParserStatus *methodStatus);
    ir::Property *ParseShorthandProperty(const lexer::LexerPosition *startPos);
    void ParseGeneratorPropertyModifier(ExpressionParseFlags flags, ParserStatus *methodStatus);
    bool ParsePropertyModifiers(ExpressionParseFlags flags, ir::PropertyKind *propertyKind, ParserStatus *methodStatus);
    ir::Expression *ParsePropertyValue(ir::PropertyKind propertyKind, ParserStatus methodStatus,
                                       ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    void ParsePropertyEndErrorHendler();
    bool ParsePropertyEnd();

    // ExpressionParser.Cpp

    ir::Expression *ParseKeywordExpression();
    ir::Expression *ParseBinaryExpression(ir::Expression *left,
                                          ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    void ValidateUpdateExpression(ir::Expression *returnExpression, bool isChainExpression);
    ir::Expression *ParseMemberExpression(bool ignoreCallExpression = false,
                                          ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *SetupChainExpr(ir::Expression *const top, lexer::SourcePosition startLoc);
    void ValidateParenthesizedExpression(ir::Expression *lhsExpression);
    void ValidateGroupedExpression(ir::Expression *lhsExpression);
    void ValidateAssignmentTarget(ExpressionParseFlags flags, ir::Expression *node);
    void ValidateLvalueAssignmentTarget(ir::Expression *node);
    void ValidateArrowParameterBindings(const ir::Expression *node);
    ir::Identifier *ParseNamedExport(lexer::Token *exportedToken);
    ir::Expression *CreateBinaryAssignmentExpression(ir::Expression *assignmentExpression,
                                                     ir::Expression *lhsExpression, lexer::TokenType tokenType);

    // StatementParser.Cpp

    void CheckFunctionDeclaration(StatementParsingFlags flags);
    void CheckLabelledFunction(const ir::Statement *node);
    bool ParseDirective(ArenaVector<ir::Statement *> *statements);
    void ParseDirectivePrologue(ArenaVector<ir::Statement *> *statements);
    ir::BlockStatement *ParseFunctionBody();
    std::tuple<ForStatementKind, ir::AstNode *, ir::Expression *, ir::Expression *> ParseIsForInOf(
        ir::Expression *leftNode, ExpressionParseFlags exprFlags);
    std::tuple<ForStatementKind, ir::AstNode *, ir::Expression *, ir::Expression *> ParseForInOf(
        ir::Expression *leftNode, ExpressionParseFlags exprFlags, bool isAwait);
    std::tuple<ForStatementKind, ir::Expression *, ir::Expression *> ParseForInOf(ir::AstNode *initNode,
                                                                                  ExpressionParseFlags exprFlags,
                                                                                  bool isAwait);
    std::tuple<ir::Expression *, ir::Expression *> ParseForUpdate(bool isAwait);
    std::tuple<ir::Expression *, ir::Statement *> ParseForLoopInitializer();
    ir::SwitchCaseStatement *ParseSwitchCaseStatement(bool *seenDefault);
    ir::CatchClause *ParseCatchClause();
    ir::VariableDeclaration *ParseContextualLet(VariableParsingFlags flags,
                                                StatementParsingFlags stmFlags = StatementParsingFlags::ALLOW_LEXICAL);
    ir::Statement *CreateForStatement(struct ForStatementNodes &&nodes, ForStatementKind forKind,
                                      const lexer::SourcePosition &startLoc, bool isAwait);

    friend class Lexer;
    friend class SavedParserContext;
    friend class ArrowFunctionContext;
    friend class NolintParser;
    friend class util::SourcePositionHelper;
    friend class util::ImportPathManager;

    void LogExpectedToken(lexer::TokenType tokenType);
    void LogUnexpectedToken(lexer::TokenType tokenType);
    void LogUnexpectedToken(lexer::Token const &token);

public:
    void LogError(util::DiagnosticType errorType, std::string_view errorMessage, const lexer::SourcePosition &pos);
    void LogError(const diagnostic::DiagnosticKind &diagnostic,
                  const util::DiagnosticMessageParams &diagnosticParams = {});
    void LogError(const diagnostic::DiagnosticKind &diagnostic, const util::DiagnosticMessageParams &diagnosticParams,
                  const lexer::SourcePosition &pos);
    void LogSyntaxError(std::string_view errorMessage);
    void LogSyntaxError(const util::DiagnosticMessageParams &list);
    void LogSyntaxError(std::string_view errorMessage, const lexer::SourcePosition &pos);
    void LogSyntaxError(const util::DiagnosticMessageParams &list, const lexer::SourcePosition &pos);

private:
    void LogParameterModifierError(ir::ModifierFlags status);
    // Error handling
    ir::Statement *AllocBrokenStatement(const lexer::SourcePosition &pos);
    ir::Statement *AllocBrokenStatement(const lexer::SourceRange &range);
    bool IsBrokenStatement(ir::Statement *st);

    template <typename T, typename... Args>
    T *AllocNode(Args &&...args)
    {
        auto *ret = util::NodeAllocator::ForceSetParent<T>(
            Allocator(), std::forward<Args>(args)...);  // Note: replace with AllocNode
        ES2PANDA_ASSERT(ret != nullptr);
        return ret;
    }

    ir::Identifier *AllocBrokenExpression(const lexer::SourcePosition &pos);
    ir::Identifier *AllocBrokenExpression(const lexer::SourceRange &range);
    ir::TypeNode *AllocBrokenType(const lexer::SourcePosition &pos);
    ir::TypeNode *AllocBrokenType(const lexer::SourceRange &range);

    ArenaAllocator *Allocator() const;

    void ParseIndexSignature();
    void EatTypeAnnotation();
    bool ParsePunctuatorGreaterThan(bool throwError = true);
    util::StringView ParseSymbolIteratorIdentifier() const noexcept;
    ir::Identifier *ValidateIdentifierAndReportErrors(const lexer::Token &token, bool isUserDefinedType,
                                                      TypeAnnotationParsingOptions options,
                                                      const lexer::SourcePosition &tokenStart);
    ir::Identifier *HandleEmptyTokenNameError(const lexer::Token &token, lexer::TokenType tokenType,
                                              const lexer::SourcePosition &tokenStart,
                                              TypeAnnotationParsingOptions options);
    ir::Identifier *ExpectIdentifier(bool isReference = false, bool isUserDefinedType = false,
                                     TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR);
    void ExpectToken(lexer::TokenType tokenType, bool consumeToken = true);

    // ExpressionParser.cpp

    ir::SpreadElement *ParseSpreadElement(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::YieldExpression *ParseYieldExpression();
    ir::ArrowFunctionExpression *ParseArrowFunctionExpressionBody(ArrowFunctionContext *arrowFunctionContext,
                                                                  ArrowFunctionDescriptor *desc,
                                                                  ir::TSTypeParameterDeclaration *typeParamDecl,
                                                                  ir::TypeNode *returnTypeAnnotation);
    ir::Expression *ParseAssignmentExpressionHelper();
    ir::Expression *ParseAssignmentExpression(ir::Expression *lhsExpression,
                                              ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *ParseAssignmentBinaryExpression(lexer::TokenType tokenType, ir::Expression *lhsExpression,
                                                    ExpressionParseFlags flags);
    ir::Expression *ParseAssignmentEqualExpression(lexer::TokenType tokenType, ir::Expression *lhsExpression,
                                                   ExpressionParseFlags flags);
    ir::SequenceExpression *ParseSequenceExpression(ir::Expression *startExpr, bool acceptRest = false);
    ir::FunctionExpression *ParseFunctionExpression(ParserStatus newStatus = ParserStatus::NO_OPTS);
    ir::ArrowFunctionExpression *ParseArrowFunctionExpression(ir::Expression *expr,
                                                              ir::TSTypeParameterDeclaration *typeParamDecl,
                                                              ir::TypeNode *returnTypeAnnotation, bool isAsync);
    ir::CallExpression *ParseCallExpression(ir::Expression *callee, bool isOptionalChain = false);
    ArenaVector<ir::Expression *> ParseCallExpressionArguments(bool &trailingComma, lexer::SourcePosition &endLoc);

    ir::TemplateLiteral *ParseTemplateLiteral();
    ir::Expression *ParseLeftHandSideExpression(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    void ParseNameSpaceImport(ArenaVector<ir::AstNode *> *specifiers);
    void ParseNamedImportSpecifiers(ArenaVector<ir::AstNode *> *specifiers);
    ir::StringLiteral *ParseFromClause(bool requireFrom = true);

    ir::BooleanLiteral *ParseBooleanLiteral();
    ir::NullLiteral *ParseNullLiteral();
    ir::Literal *ParseNumberLiteral();
    ir::CharLiteral *ParseCharLiteral();
    ir::StringLiteral *ParseStringLiteral();
    ir::UndefinedLiteral *ParseUndefinedLiteral();
    ir::SuperExpression *ParseSuperExpression();
    ir::MemberExpression *ParseElementAccess(ir::Expression *primaryExpr, bool isOptional = false);
    ir::MemberExpression *ParsePropertyAccess(ir::Expression *primaryExpr, lexer::SourcePosition periodPos,
                                              bool isOptional = false);
    void CreateAmendedBinaryExpression(ir::Expression *left, ir::Expression *right, lexer::TokenType operatorType);

    // StatementParser
    ArenaVector<ir::Statement *> ParseStatementList(StatementParsingFlags flags = StatementParsingFlags::ALLOW_LEXICAL);
    ir::BlockStatement *ParseBlockStatement();
    ir::EmptyStatement *ParseEmptyStatement();
    ir::Statement *ParseForStatement();
    ir::Statement *ParseIfStatement();
    ir::Statement *ParseFunctionStatementCommon(StatementParsingFlags flags);
    ir::Statement *ParseStatementBasedOnTokenType(StatementParsingFlags flags);
    ir::Statement *ParseVarStatement();
    ir::Statement *ParseLetStatement(StatementParsingFlags flags);
    ir::Statement *ParseBreakStatement();
    ir::Statement *ParseContinueStatement();
    ir::Statement *ParseDoWhileStatement();
    ir::Statement *ParseWhileStatement();
    ir::Statement *ParseSwitchStatement();
    ir::Statement *ParseReturnStatement();
    ir::Statement *ParseExpressionStatement(StatementParsingFlags flags = StatementParsingFlags::NONE);
    ir::Statement *ParseLabelledStatement(const lexer::LexerPosition &pos);
    bool InAmbientContext();

    ir::MethodDefinition *BuildImplicitConstructor(ir::ClassDefinitionModifiers modifiers,
                                                   const lexer::SourcePosition &startLoc, ir::ModifierFlags flags);
    ir::Identifier *ParseNamedImport(lexer::Token *importedToken);
    void ConsumeSemicolon(ir::Statement *statement);
    ir::ExportNamedDeclaration *ParseExportNamedSpecifiers(const lexer::SourcePosition &startLoc);
    ir::Statement *ParseVariableDeclaration(VariableParsingFlags flags = VariableParsingFlags::NO_OPTS);
    void CheckRestrictedBinding();
    void CheckRestrictedBinding(lexer::TokenType keywordType);
    void CheckRestrictedBinding(const util::StringView &ident, const lexer::SourcePosition &pos);

    ir::VariableDeclarator *ParseVariableDeclarator(VariableParsingFlags flags);
    ir::FunctionDeclaration *ParseFunctionDeclaration(bool canBeAnonymous = false,
                                                      ParserStatus newStatus = ParserStatus::NO_OPTS);
    ir::Statement *ParseStructDeclaration(ir::ClassDefinitionModifiers modifiers,
                                          ir::ModifierFlags flags = ir::ModifierFlags::NONE);
    ir::Statement *ParseClassDeclaration(ir::ClassDefinitionModifiers modifiers,
                                         ir::ModifierFlags flags = ir::ModifierFlags::NONE);
    FunctionSignature ParseFunctionSignature(ParserStatus status);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseStatementLiteralIdentHelper(StatementParsingFlags flags = StatementParsingFlags::NONE);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseStatementControlFlowTokenHelper(StatementParsingFlags flags = StatementParsingFlags::NONE);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseStatementPunctuatorsHelper(StatementParsingFlags flags = StatementParsingFlags::NONE);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseStatement(StatementParsingFlags flags = StatementParsingFlags::NONE);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParsePatternElement(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS,
                                        bool allowDefault = true);
    void ParsePatternElementErrorCheck(ExpressionParseFlags flags, bool allowDefault);
    void ParseImportSpecifiers(ArenaVector<ir::AstNode *> *specifiers);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::ObjectExpression *ParseObjectExpression(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    bool ParseArrayExpressionRightBracketHelper(bool containsRest, const lexer::SourcePosition &startLoc);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::ArrayExpression *ParseArrayExpressionImpl(ExpressionParseFlags flags, bool allowOmitted);

    void ParseArrayExpressionErrorCheck(ir::ArrayExpression *arrayExpressionNode, ExpressionParseFlags flags,
                                        bool inPattern);
    ir::ArrowFunctionExpression *ParsePotentialArrowExpression(ir::Expression **returnExpression,
                                                               const lexer::SourcePosition &startLoc);
    bool IsNamedFunctionExpression();
    ir::Identifier *ParsePrimaryExpressionIdent(ExpressionParseFlags flags);
    bool ValidateArrowFunctionRestParameter(ir::SpreadElement *restElement);
    ArenaVector<ir::Expression *> ParseFunctionParams();
    void ValidateClassSetter(ClassElementDescriptor *desc, const ArenaVector<ir::AstNode *> &properties,
                             ir::Expression *propName, ir::ScriptFunction *func);
    void ValidateClassGetter(ClassElementDescriptor *desc, const ArenaVector<ir::AstNode *> &properties,
                             ir::Expression *propName, ir::ScriptFunction *func);
    ir::Statement *ParseConstStatement(StatementParsingFlags flags);
    bool IsModifierKind(const lexer::Token &token);
    void ReportPossibleOutOfBoundaryJumpError(bool allowBreak);
    void ReportIllegalBreakError(const lexer::SourcePosition &startLoc);
    void ReportIllegalContinueError();
    void ReportIfBodyEmptyError(ir::Statement *consequent);
    void ReportMultipleDefaultError();
    void ReportIllegalNewLineErrorAfterThrow();
    void CheckIfStaticConstructor(ir::ModifierFlags flags);
    ir::ClassElement *ParseClassStaticBlock();
    ArrowFunctionDescriptor ConvertToArrowParameter(ir::Expression *expr, bool isAsync);

    using NodeFormatType = std::tuple<bool, char, std::size_t>;
    ir::Statement *ParseThrowStatement();

    using ClassBody = std::tuple<ir::MethodDefinition *, ArenaVector<ir::AstNode *>, lexer::SourceRange>;
    ClassBody ParseClassBody(ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags flags = ir::ModifierFlags::NONE);

    Program *GetProgram() const
    {
        return program_;
    }

    void SetProgram(Program *program)
    {
        program_ = program;
    }

    lexer::Lexer *Lexer() const
    {
        return lexer_;
    }

    void SetLexer(lexer::Lexer *lexer)
    {
        lexer_ = lexer;
    }

    ParserContext &GetContext()
    {
        return context_;
    }

    const ParserContext &GetContext() const
    {
        return context_;
    }

    const auto &GetOptions() const
    {
        return *options_;
    }

    uint32_t &ClassId()
    {
        return classId_;
    }

    bool TryEatTypeKeyword();
    bool ParseList(std::optional<lexer::TokenType> termToken, lexer::NextTokenFlags flags,
                   const std::function<bool(bool &typeKeywordOnSpecifier)> &parseElement,
                   lexer::SourcePosition *sourceEnd = nullptr,
                   ParseListOptions parseListOptions = ParseListOptions::NO_OPT);

    RecursiveContext &RecursiveCtx()
    {
        return recursiveCtx_;
    }

private:
    bool GetCanBeForInOf(ir::Expression *leftNode, ir::AstNode *initNode);
    Program *program_ {nullptr};
    ParserContext context_;
    uint32_t classId_ {};
    lexer::Lexer *lexer_ {};
    const util::Options *options_;
    public_lib::Context *ctx_ {nullptr};
    std::unique_ptr<util::ImportPathManager> importPathManager_;
    RecursiveContext recursiveCtx_;

private:
    ir::TSModuleDeclaration *ParseAmbientExternalModuleDeclaration(const lexer::SourcePosition &startLoc);
    ir::TSModuleBlock *ParseTsModuleBlock();
    ir::TSModuleDeclaration *ParseModuleOrNamespaceDeclaration(const lexer::SourcePosition &startLoc);
    ArenaVector<ir::AstNode *> ParseTypeLiteralOrInterface();
    ArenaVector<ir::AstNode *> ParseTypeLiteralOrInterfaceBody();

    ir::ArrowFunctionExpression *ParseGenericArrowFunction();
    ir::TSTypeAssertion *ParseTypeAssertion();

    ir::TSTypeParameterInstantiation *ParseTypeParameterInstantiation(TypeAnnotationParsingOptions *options);
    ir::AstNode *ParseTypeParameterInstantiationImpl(TypeAnnotationParsingOptions *options);

    ir::TSTypeParameterDeclaration *ParseTypeParameterDeclaration(TypeAnnotationParsingOptions *options);
    ir::AstNode *ParseTypeParameterDeclarationImpl(TypeAnnotationParsingOptions *options);

    ir::Expression *ParseQualifiedName(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *ParseQualifiedReference(ir::Expression *typeName,
                                            ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Statement *ParsePotentialExpressionStatement(StatementParsingFlags flags);
    void ConvertThisKeywordToIdentIfNecessary();
    ir::TSTypeParameterDeclaration *ParseFunctionTypeParameters();

    static bool CheckClassElementInterfaceBody(ir::AstNode *property, ArenaVector<ir::AstNode *> &properties);
    bool IsNamespaceDecl();

    ir::ModifierFlags ParseModifiers();
    ParserStatus ValidateArrowParameter(ir::Expression *expr, bool *seenOptional);

    std::tuple<ir::Expression *, ir::TSTypeParameterInstantiation *> ParseSuperClass();
    ArenaVector<ir::TSClassImplements *> ParseClassImplementClause();

    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseModuleDeclaration(StatementParsingFlags flags = StatementParsingFlags::NONE);
    ArenaVector<ir::TSInterfaceHeritage *> ParseInterfaceExtendsClause();

    bool CurrentIsBasicType()
    {
        return false;
    }
    // NOLINTNEXTLINE(google-default-arguments)
    ir::TSIndexSignature *ParseIndexSignature([[maybe_unused]] const lexer::SourcePosition &startLoc,
                                              [[maybe_unused]] bool isReadonly = false)
    {
        return nullptr;
    }
    ir::AstNode *ParsePropertyOrMethodSignature([[maybe_unused]] const lexer::SourcePosition &startLoc,
                                                [[maybe_unused]] bool isReadonly)
    {
        return nullptr;
    }
    std::tuple<ir::Expression *, bool> ParseInterfacePropertyKey()
    {
        return {nullptr, false};
    }
    ir::TypeNode *ParseClassKeyAnnotation()
    {
        return nullptr;
    }

    using InterfaceId = std::tuple<ir::Identifier *, varbinder::InterfaceDecl *, bool>;
    InterfaceId ParseInterfaceDeclarationId();

    bool AllowInterfaceRedeclaration()
    {
        return false;
    }

private:
    ParserStatus ValidateArrowParameterAssignment(ir::AssignmentExpression *assignmentExpr);
    ParserStatus ValidateArrowParameterArray(ir::ArrayExpression *arrayPattern);
    ParserStatus ValidateArrowParameterObject(ir::ObjectExpression *objectPattern);

    ir::Expression *ParseLiteralIndent(ir::Expression *typeName, ExpressionParseFlags flags,
                                       const lexer::SourcePosition &startLoc);

public:
    Program *GetGlobalProgram() const;

    [[nodiscard]] bool IsValidIdentifierName(const lexer::Token &token) const noexcept;
    void AddDirectImportsToDirectExternalDecls(const std::vector<Program *> &directImportsFromMainSource) const;
    Program *IntroduceStdlibImportProgram(std::string &&importSrc);

public:
    //============================================================================================//
    // Methods to create AST node(s) from the specified string (part of valid -code!)
    // NOTE: ScopeInitPhase, SetParent should be called on created subtree after calling any of these methods,
    //============================================================================================//

    template <typename>
    static constexpr bool STATIC_FALSE = false;

    std::string_view FormattingFileName()
    {
        return GetContext().FormattingFileName();
    }

    ir::TypeNode *CreateFormattedTypeAnnotation(std::string_view const sourceCode);
    ir::TypeNode *CreateFormattedTypeAnnotation(std::string_view sourceCode, std::vector<ir::AstNode *> &args);

#include "parser/parserTemplates.h"

    ir::Expression *CreateExpression(std::string_view sourceCode,
                                     ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *CreateFormattedExpression(std::string_view sourceCode, std::vector<ir::AstNode *> &insertingNodes);

    ir::Expression *CreateFormattedExpression(std::string_view const sourceCode, ArenaVector<ir::Expression *> &args);
    ir::Expression *CreateFormattedExpression(std::string_view const sourceCode, std::vector<ir::Expression *> &args);
    ir::Statement *CreateFormattedStatement(std::string_view sourceCode, std::vector<ir::AstNode *> &insertingNodes);
    ArenaVector<ir::Statement *> CreateStatements(std::string_view sourceCode);
    ArenaVector<ir::Statement *> CreateFormattedStatements(std::string_view sourceCode,
                                                           std::vector<ir::AstNode *> &insertingNodes);
    ir::Statement *ParseTopLevelAnnotation(ir::ModifierFlags memberModifiers);
    ArenaVector<ir::AnnotationUsage *> ParseAnnotations(bool isTopLevelSt);
    ir::Statement *CreateFormattedClassDeclaration(std::string_view sourceCode,
                                                   std::vector<ir::AstNode *> &insertingNodes,
                                                   bool allowStatic = false);
    ir::AstNode *CreateFormattedClassElement(std::string_view sourceCode, std::vector<ir::AstNode *> &insertingNodes,
                                             const ArenaVector<ir::AstNode *> &properties,
                                             ir::ClassDefinitionModifiers modifiers);
    ir::AstNode *CreateFormattedClassFieldDefinition(std::string_view sourceCode,
                                                     std::vector<ir::AstNode *> &insertingNodes);
    ir::AstNode *CreateFormattedClassMethodDefinition(std::string_view sourceCode,
                                                      std::vector<ir::AstNode *> &insertingNodes);
    ir::Statement *CreateFormattedTopLevelStatement(std::string_view sourceCode,
                                                    std::vector<ir::AstNode *> &insertingNodes);
    void ApplyAnnotationsToNode(ir::AstNode *node, ArenaVector<ir::AnnotationUsage *> &&annotations,
                                lexer::SourcePosition pos,
                                TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::NO_OPTS);
    [[nodiscard]] bool IsInitializerBlockStart() const;

    ir::ResolvedImportDeclaration *BuildImportDeclaration(ir::ImportKinds importKind,
                                                          ArenaVector<ir::AstNode *> &&specifiers,
                                                          ir::StringLiteral *pathToResolve, parser::Program *program);

    void ParseSources();
    void ParseInSimultMode();

private:
    void ParseNotParsed(util::ImportPathManager::ParseInfo *notParsedElement);

    NodeFormatType GetFormatPlaceholderType();
    ir::Statement *ParseStatementFormatPlaceholder();
    ir::Expression *ParseExpressionFormatPlaceholder();
    ir::Identifier *ParseIdentifierFormatPlaceholder(std::optional<NodeFormatType> nodeFormat);
    ir::TypeNode *ParseTypeFormatPlaceholder(std::optional<NodeFormatType> nodeFormat = std::nullopt);
    ir::AstNode *ParseTypeParametersFormatPlaceholder();
    void ApplyAnnotationsToArrayType(ir::AstNode *node, ArenaVector<ir::AnnotationUsage *> &&annotations,
                                     lexer::SourcePosition pos);
    void ApplyAnnotationsToSpecificNodeType(ir::AstNode *node, ArenaVector<ir::AnnotationUsage *> &&annotations,
                                            lexer::SourcePosition pos);
    ArenaVector<ir::AstNode *> &ParseAstNodesArrayFormatPlaceholder();
    ArenaVector<ir::Statement *> &ParseStatementsArrayFormatPlaceholder();
    ArenaVector<ir::Expression *> &ParseExpressionsArrayFormatPlaceholder();
    [[nodiscard]] std::unique_ptr<lexer::Lexer> InitFormattedLexer(std::string_view formattedName,
                                                                   std::string_view sourceCode);
    ir::Statement *CreateStatement(std::string_view sourceCode);
    ir::MethodDefinition *CreateConstructorDefinition(ir::ModifierFlags modifiers, std::string_view sourceCode);
    ir::Statement *CreateClassDeclaration(std::string_view sourceCode, bool allowStatic = false);
    ir::AstNode *CreateClassElement(std::string_view sourceCode, const ArenaVector<ir::AstNode *> &properties,
                                    ir::ClassDefinitionModifiers modifiers);
    ir::TypeNode *CreateTypeAnnotation(TypeAnnotationParsingOptions *options, std::string_view sourceCode);
    // NOLINTNEXTLINE(google-default-arguments)
    void ValidateGetterSetter(ir::MethodDefinitionKind methodDefinition, const ir::ScriptFunction *func,
                              bool hasReceiver = false);
    ir::Statement *CreateTopLevelStatement(std::string_view const sourceCode);

    //============================================================================================//
    //  END: Methods to create AST node(s)...
    //============================================================================================//

private:
    void ParseGlobalImpl();
    [[nodiscard]] std::unique_ptr<lexer::Lexer> InitLexer();
    ir::PackageDeclaration *ParsePackageDeclaration();
    void EnsureContainingPackageIsRegistered(ir::PackageDeclaration *packageDecl);
    ArenaVector<ir::Statement *> ParseTopLevelStatements();
    ir::AstNode *HandleAmbientDeclaration(ir::ModifierFlags &memberModifiers,
                                          const std::function<ir::AstNode *(ir::Identifier *)> &parseClassMethod);
    static bool IsClassMethodModifier(lexer::TokenType type) noexcept;

#ifdef USE_FTW
    static int NFTWCallBack(const char *fpath, const struct stat * /*unused*/, int tflag, struct FTW * /*unused*/);
#endif
    ir::ResolvedImportDeclaration *ParseImportPathBuildImport(ArenaVector<ir::AstNode *> &&specifiers, bool requireFrom,
                                                              lexer::SourcePosition startLoc,
                                                              ir::ImportKinds importKind);
    ir::Statement *CreateReExportDeclarationNode(ir::ResolvedImportDeclaration *reExportDeclaration,
                                                 const lexer::SourcePosition &startLoc,
                                                 const ir::ModifierFlags &modifiers);
    void ParseNamedExportSpecifiers(ArenaVector<ir::AstNode *> *specifiers, bool defaultExport);
    void ParseUserSources(std::vector<std::string> userParths);
    ArenaVector<ir::Statement *> ParseTopLevelDeclaration();
    bool IsDefaultImport();
    bool IsDefaultExport();
    void ParseNamedSpecifiesDefaultImport(ArenaVector<ir::ImportDefaultSpecifier *> *resultDefault,
                                          const std::string &fileName);
    void ParseNamedSpecifiersDefaultExport(ArenaVector<ir::ImportSpecifier *> *result,
                                           ArenaVector<ir::ImportDefaultSpecifier *> *resultDefault,
                                           const std::string &fileName);
    bool ParseNamedSpecifiesImport(ArenaVector<ir::ImportSpecifier *> *result,
                                   ArenaVector<ir::ExportSpecifier *> *resultExportDefault);
    SpecifiersInfo ParseNamedSpecifiers(const ir::ImportKinds importKind);
    SpecifiersInfo ParseExportNamedSpecifiers(const ir::ImportKinds exportKind);
    ir::ExportNamedDeclaration *ParseSingleExport(ir::ModifierFlags modifiers);
    ir::ExportNamedDeclaration *ParseSingleExportForAnonymousConst(ir::ModifierFlags modifiers);
    ArenaVector<ir::ResolvedImportDeclaration *> ParseImportDeclarations();
    ir::Statement *ParseImportDeclarationHelper(lexer::SourcePosition startLoc, ArenaVector<ir::AstNode *> &specifiers,
                                                ir::ImportKinds importKind);

    void ParseSource(parser::Program *program);
    ir::Module *ParseGlobalScript(lexer::SourcePosition startLoc, ArenaVector<ir::Statement *> &statements);
    ir::ExpressionStatement *ParseFileHeaderFlag();
    void ParseImportDefaultSpecifier(ArenaVector<ir::AstNode *> *specifiers);
    void *ApplyAnnotationsToClassElement(ir::AstNode *property, ArenaVector<ir::AnnotationUsage *> &&annotations,
                                         lexer::SourcePosition pos);
    ir::MethodDefinition *ParseClassGetterSetterMethod(const ArenaVector<ir::AstNode *> &properties,
                                                       ir::ClassDefinitionModifiers modifiers,
                                                       ir::ModifierFlags memberModifiers, bool isDefault);
    ir::MethodDefinition *ParseInterfaceGetterSetterMethod(const ir::ModifierFlags modifiers);
    ir::Statement *ParseIdentKeyword();
    ir::Statement *ParseTypeDeclaration(bool allowStatic = false);
    ir::Statement *ParseTypeDeclarationAbstractFinal(bool allowStatic, ir::ClassDefinitionModifiers modifiers);
    ir::ModifierFlags ParseClassModifiers();
    ir::ModifierFlags ParseInterfaceMethodModifiers();
    ir::AstNode *ParseInterfaceField();
    void ParseIndexedSignature();
    ir::TypeNode *ParseInterfaceTypeAnnotation(ir::Identifier *name);
    void ParseInterfaceModifiers(ir::ModifierFlags &fieldModifiers, bool &optionalField);
    ir::OverloadDeclaration *ParseInterfaceOverload(ir::ModifierFlags modifiers);
    void ThrowOptionalMethodErrorIfNeeded();
    ir::MethodDefinition *ParseInterfaceMethod(ir::ModifierFlags flags, ir::MethodDefinitionKind methodKind);
    void ReportAccessModifierError(const lexer::Token &token);
    std::tuple<ir::ModifierFlags, bool, bool> ParseClassMemberAccessModifiers();
    void ParseClassFieldModifiers(ir::ModifierFlags &memberModifiers);
    ir::ModifierFlags ParseClassMethodModifierFlag();
    void ParseClassMethodModifiers(ir::ModifierFlags &memberModifiers);
    void ValidateOverloadDeclarationModifiers(ir::ModifierFlags modifiers);
    bool ParseOverloadListElement(ArenaVector<ir::Expression *> &overloads, ir::OverloadDeclaration *overloadDecl);
    void ValidateOverloadList(ArenaVector<ir::Expression *> const &overloadList);
    ir::OverloadDeclaration *ParseClassOverloadDeclaration(ir::ModifierFlags modifiers);
    ir::MethodDefinition *ParseClassMethodDefinition(ir::Identifier *methodName, ir::ModifierFlags modifiers,
                                                     bool isDefault);
    ir::ScriptFunction *ParseFunction(ParserStatus newStatus);
    ir::MethodDefinition *ParseClassMethod(ClassElementDescriptor *desc, const ArenaVector<ir::AstNode *> &properties,
                                           ir::Expression *propName, lexer::SourcePosition *propEnd);
    std::tuple<bool, ir::BlockStatement *, lexer::SourcePosition, bool> ParseFunctionBody(
        const ArenaVector<ir::Expression *> &params, ParserStatus newStatus, ParserStatus contextStatus);
    ir::TypeNode *ParseFunctionReturnType(ParserStatus status);
    ir::Expression *CreateParameterThis(ir::TypeNode *typeAnnotation);
    ir::TypeNode *ConvertToOptionalUnionType(ir::TypeNode *typeAnno);
    void ValidateFieldModifiers(ir::ModifierFlags modifiers, bool optionalField, ir::Expression *initializer,
                                lexer::SourcePosition pos);
    // NOLINTNEXTLINE(google-default-arguments)
    void ParseClassFieldDefinition(ir::Identifier *fieldName, ir::ModifierFlags modifiers,
                                   ArenaVector<ir::AstNode *> *declarations, bool isDefault);
    std::tuple<ir::Expression *, ir::TSTypeParameterInstantiation *> ParseTypeReferencePart(
        TypeAnnotationParsingOptions *options);
    ir::TypeNode *ParseTypeReference(TypeAnnotationParsingOptions *options);
    ir::TypeNode *ParsePrimitiveType(TypeAnnotationParsingOptions *options, ir::PrimitiveKind type);
    ir::TypeNode *ParseUnionType(ir::TypeNode *firstType);
    ir::TypeNode *GetTypeAnnotationOfPrimitiveType(lexer::TokenType tokenType, TypeAnnotationParsingOptions *options);
    ir::TypeNode *ParseFunctionType(TypeAnnotationParsingOptions *options);
    ir::TypeNode *ParseTupleType(TypeAnnotationParsingOptions *options);
    ir::TypeNode *CreateErrorForWrongArrayType(lexer::SourcePosition &startPos);
    ir::TypeNode *ParseTsArrayType(ir::TypeNode *typeNode, TypeAnnotationParsingOptions *options);
    bool ParseTriplePeriod(bool spreadTypePresent);
    ir::TSInterfaceDeclaration *ParseInterfaceBody(ir::Identifier *name, bool isStatic);
    bool IsArrowFunctionExpressionStart();
    bool IsValidTokenTypeOfArrowFunctionStart(lexer::TokenType tokenType);
    bool HandleBracketToken(lexer::TokenType tokenType, ArrowParamState &state);
    bool ProcessArrowParamToken(lexer::TokenType &tokenType, ArrowParamState &state, lexer::NextTokenFlags &flag,
                                bool &skipNextToken, lexer::Lexer *lexer);
    bool EatArrowFunctionParams(lexer::Lexer *lexer);
    bool IsPrimitiveType(const lexer::TokenType &tokenType);
    ir::ArrowFunctionExpression *ParseArrowFunctionExpression();
    void ReportIfVarDeclaration(VariableParsingFlags flags);
    ir::TypeNode *ParsePotentialFunctionalType(TypeAnnotationParsingOptions *options);
    std::pair<ir::TypeNode *, bool> ParseNonNullableType(TypeAnnotationParsingOptions *options);
    void CheckForConditionalTypeError(TypeAnnotationParsingOptions options, lexer::TokenType tokenType);
    std::pair<ir::TypeNode *, bool> GetTypeAnnotationFromToken(TypeAnnotationParsingOptions *options);
    std::pair<ir::TypeNode *, bool> GetTypeAnnotationFromParentheses(TypeAnnotationParsingOptions *options);
    ir::TypeNode *ParseLiteralIdent(TypeAnnotationParsingOptions *options);
    void ParseRightParenthesis(TypeAnnotationParsingOptions *options, ir::TypeNode *&typeAnnotation,
                               lexer::LexerPosition savedPos);
    ir::TypeNode *ParseTypeAnnotationNoPreferParam(TypeAnnotationParsingOptions *options);
    ir::TypeNode *ParseTypeAnnotation(TypeAnnotationParsingOptions *options);
    bool ParseReadonlyInTypeAnnotation();
    ir::TypeNode *ParseMultilineString();
    ir::TSTypeAliasDeclaration *ParseTypeAliasDeclaration();
    bool ValidateForInStatement();
    bool ValidAnnotationValue(ir::Expression *initializer);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParseCoverParenthesizedExpressionAndArrowParameterList(
        ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Statement *ParseTryStatement();
    ir::Statement *ParseDebuggerStatement();
    ir::Statement *ParseDefaultIfSingleExport(ir::ModifierFlags modifiers);
    ir::ExportNamedDeclaration *CreateExportNamedDeclaration(const SpecifiersInfo &specs,
                                                             const ir::ModifierFlags &modifiers,
                                                             const lexer::SourcePosition &startLoc);
    ir::Statement *ParseExport(lexer::SourcePosition startLoc, ir::ModifierFlags modifiers);
    ir::Statement *ParseImportDeclaration(StatementParsingFlags flags);
    ir::Statement *ParseExportDeclaration(StatementParsingFlags flags);
    ir::Expression *ParseVariableDeclaratorKey(VariableParsingFlags flags);
    ir::Statement *ParseAnnotationsInStatement(StatementParsingFlags flags);
    ir::Statement *ParseInitModuleStatement();
    ir::VariableDeclarator *ParseVariableDeclarator(ir::Expression *init, lexer::SourcePosition startLoc,
                                                    VariableParsingFlags flags);
    ir::VariableDeclarator *ParseVariableDeclaratorInitializer(ir::Expression *init, VariableParsingFlags flags,
                                                               const lexer::SourcePosition &startLoc);
    bool IsFieldStartToken(lexer::TokenType t);
    void LookForOptionalMethod(char32_t &nextCp);
    ir::AstNode *ParseTypeLiteralOrInterfaceMember();
    ir::AstNode *ParseAnnotationsInInterfaceBody();
    void ParseNameSpaceSpecifier(ArenaVector<ir::AstNode *> *specifiers, bool isReExport = false);
    void CheckModuleAsModifier();
    bool IsModuleAsModifier();
    bool IsFixedArrayTypeNode(ir::AstNode *node);
    ir::Expression *ParseFunctionParameterExpression(ir::AnnotatedExpression *paramIdent, bool isOptional);
    std::pair<ir::Expression *, std::string> TypeAnnotationValue(ir::TypeNode *typeAnnotation);
    ir::ParameterExpression *ParseFunctionParameterTail(ir::AnnotatedExpression *paramIdent, bool defaultUndefined);
    ir::Expression *ParseFunctionParameterAnnotations();
    ir::Expression *ParseFunctionParameter();
    ir::ThisExpression *ParseThisExpression();
    ir::Expression *ParseFunctionReceiver();
    ir::AnnotatedExpression *GetAnnotatedExpressionFromParam();
    ir::Expression *ResolveArgumentUnaryExpr(ExpressionParseFlags flags);
    ir::Expression *CreateUnaryExpressionFromArgument(ir::Expression *argument, lexer::TokenType operatorType,
                                                      char32_t beginningChar);

    ir::Expression *HandleDeepNesting();
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParseUnaryOrPrefixUpdateExpression(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParsePropertyDefinition(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *ParsePropertyKey(ExpressionParseFlags flags);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParseDefaultPrimaryExpression(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParsePrimaryExpression(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *ParsePrimaryExpressionWithLiterals(ExpressionParseFlags flags);
    ir::Expression *ParsePostPrimaryExpression(ir::Expression *primaryExpr, lexer::SourcePosition startLoc,
                                               bool ignoreCallExpression, bool *isChainExpression);
    ir::Expression *ParsePotentialAsExpression(ir::Expression *primaryExpr);
    bool ValidateLabeledStatement(lexer::TokenType type);
    ir::Expression *ParseCatchParam();
    void ParseCatchParamTypeAnnotation([[maybe_unused]] ir::AnnotatedExpression *param);
    ir::Expression *ParseSuperClassReference();
    ir::Identifier *ParseClassIdent(ir::ClassDefinitionModifiers modifiers);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseClassStatement(StatementParsingFlags flags, ir::ClassDefinitionModifiers modifiers,
                                       ir::ModifierFlags modFlags = ir::ModifierFlags::NONE);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseStructStatement(StatementParsingFlags flags, ir::ClassDefinitionModifiers modifiers,
                                        ir::ModifierFlags modFlags = ir::ModifierFlags::NONE);
    ir::Statement *ParseInterfaceStatement(StatementParsingFlags flags);
    ir::Statement *ParseEnumStatement(StatementParsingFlags flags);
    ir::Statement *ParseTypeAliasStatement();
    ir::AstNode *ParseClassElement(const ArenaVector<ir::AstNode *> &properties, ir::ClassDefinitionModifiers modifiers,
                                   ir::ModifierFlags flags);
    std::tuple<bool, bool, bool> HandleClassElementModifiers(ir::ModifierFlags &memberModifiers);
    void UpdateMemberModifiers(ir::ModifierFlags &memberModifiers, bool &seenStatic);
    ir::ModifierFlags ParseMemberAccessModifiers();
    template <bool IS_USAGE>
    ir::Expression *ParseAnnotationName();
    ir::AnnotationDeclaration *ParseAnnotationDeclaration(
        [[maybe_unused]] ir::ModifierFlags flags = ir::ModifierFlags::NONE);
    ir::AstNode *ParseAnnotationProperty(ir::Identifier *fieldName,
                                         ir::ModifierFlags memberModifiers = ir::ModifierFlags::NONE,
                                         bool needTypeAnnotation = true);
    ArenaVector<ir::AstNode *> ParseAnnotationProperties(ir::ModifierFlags memberModifiers = ir::ModifierFlags::NONE);
    ir::AnnotationUsage *ParseAnnotationUsage();
    bool TryParseAnnotations();
    void TryParseAnnotationsParams();
    bool IsAnnotationUsageStart(lexer::SourcePosition lastTokenEndIndex);
    void ReportGapAfterAtIfAny(lexer::SourcePosition atExclusiveEnd);
    void EatLeadingAtForAnnotation();
    ir::AstNode *ParseInnerTypeDeclaration(ir::ModifierFlags memberModifiers, lexer::LexerPosition savedPos,
                                           bool isStepToken, bool seenStatic);
    ir::AstNode *ParseInnerConstructorDeclaration(ir::ModifierFlags memberModifiers,
                                                  const lexer::SourcePosition &startLoc, bool isDefault);
    ir::AstNode *ParseInnerRest(const ArenaVector<ir::AstNode *> &properties, ir::ClassDefinitionModifiers modifiers,
                                ir::ModifierFlags memberModifiers, const lexer::SourcePosition &startLoc,
                                bool isDefault);
    bool CheckAccessorDeclaration(ir::ModifierFlags memberModifiers);
    ir::AstNode *ParseAmbientSignature(const lexer::SourcePosition &startPosAmbient);
    util::StringView ParseIndexName();
    std::pair<ir::TypeNode *, ir::TypeNode *> ParseIndexTypeAndReturnType();
    void ParseArgumentsNewExpression(ArenaVector<ir::Expression *> &arguments, ir::TypeNode *typeReference);
    ir::Identifier *CreateInvokeIdentifier();
    ir::Expression *ParseNewExpression();
    ir::Expression *ParseAsyncExpression();
    ir::Expression *ParseAwaitExpression();
    ir::Expression *ParseArrayOrDestructuringExpression(const ExpressionParseFlags flags);
    ir::ArrayExpression *ParseArrayExpression(ExpressionParseFlags flags);
    ir::TSTypeParameter *ParseTypeParameter(TypeAnnotationParsingOptions *options);
    bool IsStringEnum();
    ir::TSEnumDeclaration *ParseEnumMembers(ir::Identifier *key, const lexer::SourcePosition &enumStart, bool isConst,
                                            bool isStatic);
    ir::Expression *ParseEnumExpression();
    bool ParseNumberEnumHelper();
    lexer::SourcePosition ParseEnumMember(ArenaVector<ir::AstNode *> &members);
    ir::Statement *ParseInterfaceDeclaration(bool isStatic);
    ir::TypeNode *ParseThisType(TypeAnnotationParsingOptions *options);
    ir::Statement *ParseFunctionStatement(StatementParsingFlags flags);
    ir::OverloadDeclaration *ParseOverloadDeclaration(ir::ModifierFlags modifiers);
    ir::FunctionDeclaration *ParseFunctionDeclaration(bool canBeAnonymous, ir::ModifierFlags modifiers);
    ir::FunctionDeclaration *ParseTopLevelAccessor(ir::ModifierFlags modifiers);
    ir::TypeNode *ParseExtensionFunctionsTypeAnnotation();
    std::tuple<ir::Expression *, ir::TSTypeParameterInstantiation *> ParseClassImplementsElement();
    ir::TypeNode *ParseInterfaceExtendsElement();
    // NOLINTNEXTLINE(google-default-arguments)
    ir::ClassDefinition *ParseClassDefinition(ir::ClassDefinitionModifiers modifiers,
                                              ir::ModifierFlags flags = ir::ModifierFlags::NONE);
    bool CheckInNamespaceContextIsExported();
    ir::Module *ParseNamespaceStatement(ir::ModifierFlags memberModifiers);
    ir::Statement *ParseNamespace(ir::ModifierFlags flags);
    ir::Module *ParseNamespaceImp(ir::ModifierFlags flags);
    ArenaVector<ir::Statement *> ParseNamespaceBlockStatements();
    using NamespaceBody = std::tuple<ir::MethodDefinition *, ArenaVector<ir::AstNode *>, lexer::SourceRange>;
    NamespaceBody ParseNamespaceBody(ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags flags);
    // NOLINTNEXTLINE(google-default-arguments)
    ir::Statement *ParseEnumDeclaration(bool isConst = false, bool isStatic = false);
    ir::Statement *ParsePotentialConstEnum(VariableParsingFlags flags);
    void ValidateInstanceOfExpression(ir::Expression *expr);
    void ValidateRestParameter(ir::Expression *param);
    bool ValidateBreakLabel(util::StringView label);
    bool ValidateContinueLabel(util::StringView label);
    void CheckPredefinedMethods(ir::ScriptFunction const *function, const lexer::SourcePosition &position);
    bool CheckClassElement(ir::AstNode *property, ir::MethodDefinition *&ctor, ArenaVector<ir::AstNode *> &properties);
    void CreateImplicitConstructor(ir::MethodDefinition *&ctor, ArenaVector<ir::AstNode *> &properties,
                                   ir::ClassDefinitionModifiers modifiers, ir::ModifierFlags flags,
                                   const lexer::SourcePosition &startLoc);
    bool ParsePotentialGenericFunctionCall(ir::Expression *primaryExpr, ir::Expression **returnExpression,
                                           const lexer::SourcePosition &startLoc, bool ignoreCallExpression);
    bool ParsePotentialNonNullExpression(ir::Expression **expression, lexer::SourcePosition startLoc);
    std::pair<ir::ModifierFlags, lexer::SourcePosition> ParseMemberModifiers();
    void SkipInvalidType() const;
    bool IsStructKeyword() const;

    bool IsExternal() const
    {
        return util::Helpers::IsStdLib(GetProgram());
    }

    // NOLINTNEXTLINE(google-default-arguments)
    ir::Expression *ParseExpression(ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS);
    ir::Expression *ParseExpressionOrTypeAnnotation(lexer::TokenType type, ExpressionParseFlags flags);
    void ValidateKeywordIn();
    ir::Expression *ParsePotentialExpressionSequence(ir::Expression *expr, ExpressionParseFlags flags);
    ir::Expression *ParseGenericLambdaOrTypeAssertion();
    ir::ModifierFlags ParseTypeVarianceModifier(TypeAnnotationParsingOptions *const options);
    bool IsExportedDeclaration(ir::ModifierFlags memberModifiers);
    ir::Statement *ParseTopLevelDeclStatement(StatementParsingFlags flags);
    ir::Statement *ParseTopLevelStatement();
    void ParseTrailingBlock([[maybe_unused]] ir::CallExpression *callExpr);
    bool IsInOperatorTypeSupported() const
    {
        return false;
    }
    void CheckDeclare();

    void WarnPackageDeprecated();
    void RaisePackageDeprecatedMessage();

    friend class ExternalSourceParser;
    friend class InnerSourceParser;

private:
    std::optional<ir::Expression *> GetPostPrimaryExpression(ir::Expression *returnExpression,
                                                             lexer::SourcePosition startLoc, bool ignoreCallExpression,
                                                             [[maybe_unused]] bool *isChainExpression);
    std::optional<ir::Expression *> ParsePunctuatorLessThan(ir::Expression *returnExpression,
                                                            lexer::SourcePosition startLoc, bool ignoreCallExpression);
    std::vector<ir::AstNode *> insertingNodes_ {};

    bool packageDeprecationWarned_;

private:
    ir::ScriptFunction *ParseFunctionCommon(ParserStatus newStatus = ParserStatus::NO_OPTS);

private:
    void ValidateArrowParameterAssignmentCommon(ir::AssignmentExpression *expr);

private:
    void CheckDeclareCommon();
};

class ExternalSourceParser final {
public:
    explicit ExternalSourceParser(Parser *parser, Program *newProgram);
    NO_COPY_SEMANTIC(ExternalSourceParser);
    NO_MOVE_SEMANTIC(ExternalSourceParser);

    ~ExternalSourceParser();

    void *operator new(size_t) = delete;
    void *operator new[](size_t) = delete;

private:
    Parser *parser_;
    Program *savedProgram_;
    lexer::Lexer *savedLexer_;
    varbinder::GlobalScope *savedTopScope_;
};

class SavedFormattingFileName final {
public:
    SavedFormattingFileName(Parser *parser, std::string_view fname)
        : parser_(parser), savedFname_(parser->FormattingFileName())
    {
        parser->SetFormattingFileName(fname);
    }

    NO_COPY_SEMANTIC(SavedFormattingFileName);
    NO_MOVE_SEMANTIC(SavedFormattingFileName);

    ~SavedFormattingFileName()
    {
        parser_->SetFormattingFileName(savedFname_);
    }

private:
    Parser *parser_;
    std::string_view savedFname_;
};

}  // namespace ark::es2panda::parser

template <>
struct enumbitops::IsAllowedType<ark::es2panda::parser::TypeAnnotationParsingOptions> final : std::true_type {};

template <>
struct enumbitops::IsAllowedType<ark::es2panda::parser::ParseListOptions> final : std::true_type {};

#endif
