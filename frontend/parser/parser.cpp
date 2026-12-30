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

#include "compiler/metadata/deserialization.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/nullLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/indexSignature.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/lexer.h"
#include "parser.h"
#include "parser/parserStatusContext.h"
#include "program/ImportCache.h"
#include "program/program.h"
#include "public/public.h"
#include "util/arktsconfig.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <string_view>
#include <unordered_set>

namespace ark::es2panda::parser {
class FunctionContext;

using namespace std::literals::string_literals;

Program *Parser::GetGlobalProgram() const
{
    return Context()->parserProgram;
}

bool Parser::IsValidIdentifierName(const lexer::Token &token) const noexcept
{
    return !token.IsPredefinedType() || util::Helpers::IsStdLib(GetProgram());
}

std::unique_ptr<lexer::Lexer> Parser::InitLexer()
{
    ES2PANDA_ASSERT(GetProgram() == GetContext().GetProgram());
    auto lexer = std::make_unique<lexer::Lexer>(&GetContext(), DiagnosticEngine());
    if (GetProgram()->Is<util::ModuleKind::CACHE_DECL>()) {
        lexer->SetDefaultNextTokenFlags(lexer::NextTokenFlags::CHAR_PERCENT_ALLOWED);
    }
    SetLexer(lexer.get());
    return lexer;
}

static void CollectDirectImports(Parser *parser)
{
    std::vector<parser::Program *> directImportsFromMainSource {};
    for (auto directImport : parser->GetImportPathManager()->GetParseQueue()) {
        if (directImport.program == parser->Context()->parserProgram) {
            continue;
        }

        directImportsFromMainSource.emplace_back(directImport.program);
    }
    parser->AddDirectImportsToDirectExternalDecls(directImportsFromMainSource);
}

void Parser::ParseGlobalImpl()
{
    ES2PANDA_ASSERT(GetProgram() != nullptr);
    ES2PANDA_ASSERT(GetProgram() == Context()->parserProgram);

    ParseSource(GetProgram());
    GetImportPathManager()->GetParseQueue().front().isParsed = true;

    ES2PANDA_ASSERT(GetImportPathManager()->GetParseQueue().front().program == GetProgram());

    CollectDirectImports(this);

    ParseSources();
}

ir::ExpressionStatement *Parser::ParseFileHeaderFlag()
{
    if (!Lexer()->IsStaticDirective()) {
        return nullptr;
    }

    auto startLoc = Lexer()->GetToken().Start();
    ir::Expression *fileHeaderFlag = ParseStringLiteral();
    auto *exprStatementNode = AllocNode<ir::ExpressionStatement>(fileHeaderFlag);
    ES2PANDA_ASSERT(exprStatementNode != nullptr);
    exprStatementNode->SetRange({startLoc, fileHeaderFlag->End()});
    ConsumeSemicolon(exprStatementNode);
    return exprStatementNode;
}

ir::Module *Parser::ParseGlobalScript(lexer::SourcePosition startLoc, ArenaVector<ir::Statement *> &statements)
{
    ParseImportDeclarations(statements);
    for (auto *part : GetProgram()->ModuleSources()) {
        ES2PANDA_ASSERT(part->HasModuleDeclaration() && part->ModuleName() == GetProgram()->ModuleName());
        ParseModulePart(part, statements);
    }

    auto topLevelStatements = ParseTopLevelDeclaration();
    statements.insert(statements.end(), topLevelStatements.begin(), topLevelStatements.end());

    auto name = GetProgram()->HasModuleDeclaration() ? GetProgram()->ModuleName() : compiler::Signatures::GLOBAL_CLASS;
    auto ident = AllocNode<ir::Identifier>(util::StringView(name), Allocator());
    auto *etsModule = AllocNode<ir::Module>(Allocator(), std::move(statements), ident,
                                            ir::ModuleFlag::SCRIPT_CLASS_NAME, GetProgram());
    ES2PANDA_ASSERT(etsModule != nullptr);
    etsModule->SetRange({startLoc, Lexer()->GetToken().End()});
    if (InAmbientContext()) {
        etsModule->AddModifiers(ir::ModifierFlags::DECLARE);
    }
    return etsModule;
}

void Parser::AddDirectImportsToDirectExternalDecls(
    const std::vector<parser::Program *> &directImportsFromMainSource) const
{
    // NOTE(dkofanov): For some reason, "directExternalPrograms" are populated only for main program.
    ES2PANDA_ASSERT(GetProgram() == GetGlobalProgram());
    auto &directExtSourcesHolder = GetGlobalProgram()->GetExternalDecls()->Direct();
    for (auto *prog : directImportsFromMainSource) {
        auto key = prog->GetImportInfo().ResolvedSource();
        directExtSourcesHolder.insert({ArenaString {key}, prog});
    }
}

void Parser::ParseInSimultMode()
{
    ES2PANDA_ASSERT(Context()->parserProgram == nullptr);
    ES2PANDA_ASSERT(GetImportPathManager()->GetParseQueue().empty());

    GetImportPathManager()->InitParseQueueForSimult();

    ES2PANDA_ASSERT(Context()->parserProgram != nullptr);

    SetProgram(Context()->parserProgram);
    GetContext().SetProgram(Context()->parserProgram);

    // NOTE(dkofanov): direct-sources to be removed.
    std::vector<parser::Program *> directImportsFromMainSource {};
    for (auto directImport : GetImportPathManager()->GetParseQueue()) {
        ES2PANDA_ASSERT(!directImport.isParsed);
        directImportsFromMainSource.emplace_back(directImport.program);
    }
    ParseSources();
    AddDirectImportsToDirectExternalDecls(directImportsFromMainSource);
}

void Parser::ParseSources()
{
    auto &parseQueue = GetImportPathManager()->GetParseQueue();
    // NOLINTNEXTLINE(modernize-loop-convert)
    for (size_t i = 0; i < parseQueue.size(); i++) {
        if (!parseQueue[i].isParsed) {
            ParseNotParsed(&parseQueue[i]);
        }
    }
}

void Parser::ParseNotParsed(util::ImportPathManager::ParseInfo *notParsedElement)
{
    ES2PANDA_ASSERT(!notParsedElement->isParsed);
    notParsedElement->isParsed = true;

    ES2PANDA_ASSERT(notParsedElement->program != GetGlobalProgram());

    ParseSource(notParsedElement->program);
}

void Parser::ParseModuleParts()
{
    auto *root = GetProgram();
    auto *imports = GetImportPathManager();
    std::unordered_set<std::string> seen;
    do {
        auto const &token = Lexer()->GetToken();
        if (token.Type() != lexer::TokenType::LITERAL_STRING) {
            LogExpectedToken(lexer::TokenType::LITERAL_STRING);
            return;
        }
        auto path = imports->ResolveModulePart(*root, token.String(), token.Start());
        if (!path.empty()) {
            if (!seen.insert(path).second) {
                LogError(diagnostic::DUPLICATE_MODULE_PART, {token.String()}, token.Start());
            } else if (auto *part = imports->LoadModulePart(path)) {
                root->AddModuleSource(part);
            }
        }
        Lexer()->NextToken();
    } while (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COMMA));
}

void Parser::ParseModuleHeader()
{
    auto *program = GetProgram();
    const auto start = Lexer()->GetToken().Start();
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_PACKAGE)) {
        LogError(diagnostic::UNSUPPORTED_PACKAGE_DECLARATION, {}, start);
        ParseQualifiedName();
        Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON);
        return;
    }
    if (!Lexer()->TryEatTokenType(lexer::TokenType::KEYW_MODULE)) {
        if ((program == GetGlobalProgram() || program->IsBuiltSimultaneously()) && !GetOptions().IsGenStdlib() &&
            GetOptions().IsWarnImplicitModuleName()) {
            LogError(diagnostic::IMPLICIT_MODULE_NAME, {program->ModuleName(), program->FileNameWithExtension()},
                     start);
        }
        return;
    }

    auto header = Lexer()->ScanModuleHeader();
    if (header.part) {
        LogError(diagnostic::MODULE_PART_AS_ROOT, {header.name}, start);
    } else if (!header.name.empty()) {
        program->SetDeclaredModuleName(header.name);
        if (!Lexer()->GetToken().NewLine() && Lexer()->TryEatTokenFromKeywordType(lexer::TokenType::KEYW_WITH)) {
            ParseModuleParts();
        }
    }
    ConsumeHeaderTerminator();
}

void Parser::ConsumeHeaderTerminator()
{
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON) && !Lexer()->GetToken().NewLine() &&
        Lexer()->GetToken().Type() != lexer::TokenType::EOS) {
        LogUnexpectedToken(Lexer()->GetToken());
    }
}

void Parser::ParseModulePart(Program *part, ArenaVector<ir::Statement *> &statements)
{
    auto source = ExternalSourceParser(this, part);
    auto lexer = InitLexer();
    Lexer()->NextToken();
    ParseFileHeaderFlag();
    const auto start = Lexer()->GetToken().Start();
    auto header =
        Lexer()->TryEatTokenType(lexer::TokenType::KEYW_MODULE) ? Lexer()->ScanModuleHeader() : lexer::ModuleHeader {};
    if (!header.part || header.name != part->ModuleName()) {
        LogError(diagnostic::MODULE_PART_HEADER, {part->ModuleName()}, start);
        return;
    }
    ConsumeHeaderTerminator();
    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_IMPORT) {
        LogError(diagnostic::MODULE_PART_IMPORT, {}, Lexer()->GetToken().Start());
        return;
    }
    auto body = ParseTopLevelDeclaration();
    statements.insert(statements.end(), body.begin(), body.end());
}

void Parser::ParseSource(Program *program)
{
    auto source = ExternalSourceParser(this, program);
    auto lexer = InitLexer();
    auto start = Lexer()->GetToken().Start();
    Lexer()->NextToken();

    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    auto *directive = ParseFileHeaderFlag();
    ParseModuleHeader();
    if (directive != nullptr && !program->HasModuleDeclaration()) {
        statements.push_back(directive);
    }
    program->SetAst(ParseGlobalScript(start, statements));

    auto *imports = GetImportPathManager();
    if (program->HasModuleDeclaration() && !program->IsDeclarationModule() &&
        imports->ModuleForFile(program->GetImportInfo().ResolvedSource()) == nullptr &&
        imports->FindModule(program->ModuleName()) != nullptr) {
        LogError(diagnostic::MODULE_OUTSIDE_PROJECT, {program->ModuleName()}, program->Ast()->Start());
    }
    imports->RegisterModule(program);
}

ir::Statement *Parser::ParseIdentKeyword()
{
    const auto token = Lexer()->GetToken();
    ES2PANDA_ASSERT(token.Type() == lexer::TokenType::LITERAL_IDENT);
    switch (token.KeywordType()) {
        case lexer::TokenType::KEYW_STRUCT: {
            return ParseTypeDeclaration(false);
        }
        case lexer::TokenType::KEYW_TYPE: {
            return ParseTypeAliasDeclaration();
        }
        default: {
            break;
        }
    }
    return nullptr;
}

ir::ScriptFunction *Parser::ParseFunction(ParserStatus newStatus)
{
    FunctionContext functionContext(this, newStatus | ParserStatus::FUNCTION);
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    auto [signature, throwMarker] = ParseFunctionSignature(newStatus);

    ir::AstNode *body = nullptr;
    lexer::SourcePosition endLoc = Lexer()->GetToken().Start();
    bool isOverload = false;
    bool isArrow = (newStatus & ParserStatus::ARROW_FUNCTION) != 0;

    if ((newStatus & ParserStatus::ASYNC_FUNCTION) != 0) {
        functionContext.AddFlag(ir::ScriptFunctionFlags::ASYNC);
    }

    if (isArrow) {
        ExpectToken(lexer::TokenType::PUNCTUATOR_ARROW);
        functionContext.AddFlag(ir::ScriptFunctionFlags::ARROW);
    }

    auto &contextStatus = GetContext().Status();
    contextStatus |= ParserStatus::ALLOW_SUPER;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        std::tie(std::ignore, body, endLoc, isOverload) =
            ParseFunctionBody(signature.Params(), newStatus, contextStatus);
    } else if (isArrow) {
        body = ParseExpression();
        endLoc = body->AsExpression()->End();
        functionContext.AddFlag(ir::ScriptFunctionFlags::EXPRESSION);
    }
    contextStatus ^= ParserStatus::ALLOW_SUPER;

    if ((GetContext().Status() & ParserStatus::FUNCTION_HAS_RETURN_STATEMENT) != 0) {
        functionContext.AddFlag(ir::ScriptFunctionFlags::HAS_RETURN);
        GetContext().Status() ^= ParserStatus::FUNCTION_HAS_RETURN_STATEMENT;
    }
    if ((GetContext().Status() & ParserStatus::FUNCTION_HAS_THROW_STATEMENT) != 0) {
        functionContext.AddFlag(ir::ScriptFunctionFlags::HAS_THROW);
        GetContext().Status() ^= ParserStatus::FUNCTION_HAS_THROW_STATEMENT;
    }

    functionContext.AddFlag(throwMarker);

    bool isDeclare = InAmbientContext();
    if (isDeclare && signature.ReturnType() != nullptr) {
        // Note: if the return type annotation is null, the error handler will set later.
        endLoc = signature.ReturnType()->Range().end;
    }

    // clang-format off
    ir::ModifierFlags mFlags = isDeclare ? ir::ModifierFlags::DECLARE : ir::ModifierFlags::NONE;
    ir::ScriptFunctionFlags funcFlags =
        isDeclare ? (functionContext.Flags() | ir::ScriptFunctionFlags::EXTERNAL) : functionContext.Flags();
    auto *funcNode = AllocNode<ir::ScriptFunction>(
        Allocator(), ir::ScriptFunction::ScriptFunctionData {body, std::move(signature), funcFlags, mFlags});
    ES2PANDA_ASSERT(funcNode != nullptr);
    funcNode->SetRange({startLoc, endLoc});
    // clang-format on

    return funcNode;
}

std::tuple<bool, ir::BlockStatement *, lexer::SourcePosition, bool> Parser::ParseFunctionBody(
    // CC-OFFNXT(G.FMT.06-CPP) project code style
    [[maybe_unused]] const ArenaVector<ir::Expression *> &params, [[maybe_unused]] ParserStatus newStatus,
    [[maybe_unused]] ParserStatus contextStatus)
{
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        LogError(diagnostic::TOKEN_MISMATCH, {"{", TokenToString(Lexer()->GetToken().Type())});
        return {false, nullptr, Lexer()->GetToken().End(), false};
    }

    if (InAmbientContext()) {
        LogError(diagnostic::IMPLEMENTATION_IN_AMBIENT_CONTEXT, {}, Lexer()->GetToken().Start());
    }

    ir::BlockStatement *body = ParseBlockStatement();
    ES2PANDA_ASSERT(body != nullptr);

    return {true, body, body->End(), false};
}

ir::AstNode *Parser::ParseInnerTypeDeclaration(ir::ModifierFlags memberModifiers, lexer::LexerPosition savedPos,
                                               bool isStepToken, bool seenStatic)
{
    if ((GetContext().Status() & ParserStatus::IN_NAMESPACE) == 0) {
        LogError(diagnostic::EXPECTED_CLASS_MEMBER);
    }

    // remove saved_pos nolint
    Lexer()->Rewind(savedPos);
    if (isStepToken) {
        Lexer()->NextToken();
    }

    Lexer()->GetToken().SetTokenType(Lexer()->GetToken().KeywordType());
    ir::AstNode *typeDecl = ParseTypeDeclaration(true);
    if (typeDecl == nullptr) {
        return nullptr;
    }
    memberModifiers &= (ir::ModifierFlags::PUBLIC | ir::ModifierFlags::PROTECTED | ir::ModifierFlags::PRIVATE);
    typeDecl->AddModifiers(memberModifiers);

    if (!seenStatic) {
        if (typeDecl->IsClassDeclaration()) {
            typeDecl->AsClassDeclaration()->Definition()->AsClassDefinition()->SetInnerModifier();
        } else if (typeDecl->IsStructDeclaration()) {
            typeDecl->AsStructDeclaration()->Definition()->AsClassDefinition()->SetInnerModifier();
        }
    }

    return typeDecl;
}

ir::AstNode *Parser::ParseInnerConstructorDeclaration(ir::ModifierFlags memberModifiers,
                                                      const lexer::SourcePosition &startLoc, bool isDefault)
{
    constexpr auto allowed = ir::ModifierFlags::ACCESS | ir::ModifierFlags::DECLARE | ir::ModifierFlags::NATIVE;
    if ((memberModifiers & ~allowed) != 0) {
        LogError(diagnostic::INVALID_CONSTRUCTOR_MODIFIER, {}, startLoc);
        // Preserve the parsed body form for recovery. A constructor always has an instance receiver.
        memberModifiers &= ~ir::ModifierFlags::STATIC;
    }

    lexer::Token constructorToken = Lexer()->GetToken();
    Lexer()->TryEatTokenType(lexer::TokenType::KEYW_CONSTRUCTOR);
    memberModifiers |= ir::ModifierFlags::CONSTRUCTOR;

    ir::Identifier *memberName = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT) {
        memberName = ExpectIdentifier(false, true);
    } else {
        memberName = AllocNode<ir::Identifier>(constructorToken.Ident(), Allocator());
        memberName->SetRange(constructorToken.Loc());
    }

    auto *classMethod = ParseClassMethodDefinition(memberName, memberModifiers, isDefault);
    ES2PANDA_ASSERT(classMethod != nullptr);
    classMethod->SetStart(startLoc);

    return classMethod;
}

ir::Identifier *Parser::CreateInvokeIdentifier()
{
    util::StringView tokenName = util::StringView {compiler::Signatures::STATIC_INVOKE_METHOD};
    auto ident = AllocNode<ir::Identifier>(tokenName, Allocator());
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetRange({Lexer()->GetToken().Start(), Lexer()->GetToken().End()});
    return ident;
}

bool Parser::CheckAccessorDeclaration(ir::ModifierFlags memberModifiers)
{
    if (Lexer()->GetToken().KeywordType() != lexer::TokenType::KEYW_GET &&
        Lexer()->GetToken().KeywordType() != lexer::TokenType::KEYW_SET) {
        return false;
    }

    ir::ModifierFlags methodModifiersNotAccessorModifiers = ir::ModifierFlags::ASYNC;
    if ((memberModifiers & methodModifiersNotAccessorModifiers) != 0) {
        LogError(diagnostic::ASYNC_ACCESSOR);
    }

    auto pos = Lexer()->Save();
    Lexer()->NextToken();
    bool const isAccessor = Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT;
    Lexer()->Rewind(pos);
    return isAccessor;
}

ir::AstNode *Parser::ParseInnerRest(const ArenaVector<ir::AstNode *> &properties, ir::ModifierFlags memberModifiers,
                                    const lexer::SourcePosition &startLoc, bool isDefault)
{
    if (CheckAccessorDeclaration(memberModifiers)) {
        return ParseClassGetterSetterMethod(properties, memberModifiers, isDefault);
    }

    auto parseClassMethod = [&memberModifiers, isDefault, this](ir::Identifier *methodName) {
        auto *classMethod = ParseClassMethodDefinition(methodName, memberModifiers, isDefault);
        ES2PANDA_ASSERT(classMethod != nullptr);
        classMethod->SetStart(methodName->Start());
        return classMethod;
    };

    if (InAmbientContext()) {
        if (auto *property = HandleAmbientDeclaration(memberModifiers, parseClassMethod); property != nullptr) {
            return property;
        }
    }

    auto *memberName = ExpectIdentifier(false, false, TypeAnnotationParsingOptions::NO_OPTS);  // don't report error
    if (memberName == nullptr) {
        auto tokenType = Lexer()->GetToken().Type();
        if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_NEW) ||
            Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
            LogError(diagnostic::UNSUPPORTED_OBJECT_TYPE_SIGNATURE,
                     {tokenType == lexer::TokenType::KEYW_NEW ? "Constructor" : "Call"});
            auto *ident = AllocNode<ir::Identifier>("dummy", Allocator());
            parseClassMethod(ident);
            return AllocBrokenStatement(Lexer()->GetToken().Loc());
        }  // log error here
        LogUnexpectedToken(Lexer()->GetToken());
        const auto &rangeToken = Lexer()->GetToken().Loc();
        Lexer()->NextToken();
        return AllocBrokenStatement(rangeToken);
    }
    if (memberName->IsErrorPlaceHolder()) {
        return AllocBrokenStatement(startLoc);
    }
    ThrowOptionalMethodErrorIfNeeded();

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS ||
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN) {
        return parseClassMethod(memberName);
    }

    ArenaVector<ir::AstNode *> fieldDeclarations(Allocator()->Adapter());
    auto *placeholder = AllocNode<ir::TSInterfaceBody>(std::move(fieldDeclarations));
    ES2PANDA_ASSERT(placeholder != nullptr);
    ParseClassFieldDefinition(memberName, memberModifiers, placeholder->BodyPtr(), isDefault);
    return placeholder;
}

ir::Statement *Parser::ParseTypeDeclarationAbstractFinal(bool allowStatic, ir::ClassDefinitionModifiers modifiers)
{
    auto flags = ParseClassModifiers();
    if (allowStatic && (flags & ir::ModifierFlags::STATIC) == 0U) {
        modifiers |= ir::ClassDefinitionModifiers::INNER;
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_CLASS) {
        return ParseClassDeclaration(modifiers, flags);
    }

    if (IsStructKeyword()) {
        return ParseStructDeclaration(modifiers, flags);
    }

    LogUnexpectedToken(Lexer()->GetToken());
    return AllocBrokenStatement(Lexer()->GetToken().Loc());
}

ir::Statement *Parser::ParseTypeDeclaration(bool allowStatic)
{
    auto savedPos = Lexer()->Save();

    auto modifiers = ir::ClassDefinitionModifiers::ID_REQUIRED | ir::ClassDefinitionModifiers::CLASS_DECL;

    auto tokenType = Lexer()->GetToken().Type();
    switch (tokenType) {
        case lexer::TokenType::KEYW_STATIC:
            if (!allowStatic) {
                LogUnexpectedToken(Lexer()->GetToken());
            }

            Lexer()->NextToken();

            if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_INTERFACE) {
                return ParseInterfaceDeclaration(true);
            }

            if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
                Lexer()->Rewind(savedPos);
                return ParseClassStaticBlock();
            }

            Lexer()->Rewind(savedPos);
            [[fallthrough]];
        case lexer::TokenType::KEYW_ABSTRACT:
        case lexer::TokenType::KEYW_FINAL:
            return ParseTypeDeclarationAbstractFinal(allowStatic, modifiers);
        case lexer::TokenType::KEYW_ENUM:
            return ParseEnumDeclaration();
        case lexer::TokenType::KEYW_INTERFACE:
            return ParseInterfaceDeclaration(false);
        case lexer::TokenType::KEYW_CLASS:
            return ParseClassDeclaration(modifiers);
        case lexer::TokenType::KEYW_STRUCT:
            return ParseStructDeclaration(modifiers);
        case lexer::TokenType::LITERAL_IDENT:
            if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_STRUCT) {
                return ParseStructDeclaration(modifiers);
            }
            [[fallthrough]];
        default:
            const auto &tokenNow = Lexer()->GetToken();
            LogUnexpectedToken(tokenNow);
            return AllocBrokenStatement(tokenNow.Loc());
    }
}

ir::TSTypeAliasDeclaration *Parser::ParseTypeAliasDeclaration()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_TYPE);

    const auto start = Lexer()->Save();
    lexer::SourcePosition typeStart = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat type keyword

    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
        Lexer()->Rewind(start);
        return nullptr;
    }

    if (Lexer()->GetToken().IsReservedTypeName() && !util::Helpers::IsStdLib(GetProgram())) {
        LogError(diagnostic::INVALID_TYPE_ALIAS_NAME, {TokenToString(Lexer()->GetToken().KeywordType())});
    }

    auto *id = ParseDeclaredTypeName(true);

    auto *typeAliasDecl = AllocNode<ir::TSTypeAliasDeclaration>(Allocator(), id);
    ES2PANDA_ASSERT(typeAliasDecl != nullptr);

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN) {
        auto options =
            TypeAnnotationParsingOptions::REPORT_ERROR | TypeAnnotationParsingOptions::ALLOW_DECLARATION_SITE_VARIANCE;
        ir::TSTypeParameterDeclaration *params = ParseTypeParameterDeclaration(&options);
        typeAliasDecl->SetTypeParameters(params);
        params->SetParent(typeAliasDecl);
    }

    ExpectToken(lexer::TokenType::PUNCTUATOR_SUBSTITUTION);

    if (Lexer()->TryEatTokenFromKeywordType(lexer::TokenType::KEYW_NEW)) {
        LogError(diagnostic::UNSUPPORTED_CONSTRUCTOR_TYPE, {}, typeStart);
        typeAliasDecl->SetTsTypeAnnotation(AllocBrokenType(typeStart));
    }

    TypeAnnotationParsingOptions options =
        TypeAnnotationParsingOptions::REPORT_ERROR | TypeAnnotationParsingOptions::TYPE_ALIAS_CONTEXT;
    ir::TypeNode *typeAnnotation = ParseTypeAnnotation(&options);
    if (typeAnnotation == nullptr) {
        return nullptr;
    }
    if (typeAliasDecl->TypeAnnotation() == nullptr) {
        typeAliasDecl->SetTsTypeAnnotation(typeAnnotation);
    }
    typeAnnotation->SetParent(typeAliasDecl);
    typeAliasDecl->SetRange({typeStart, typeAnnotation->End()});
    ConsumeSemicolon(typeAliasDecl);
    return typeAliasDecl;
}

void Parser::ValidateRestParameter(ir::Expression *param)
{
    if (!param->IsParameterExpression()) {
        return;
    }
    if (!param->AsParameterExpression()->IsRestParameter()) {
        return;
    }
    GetContext().Status() |= ParserStatus::HAS_COMPLEX_PARAM;
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS) {
        // rest_parameter_04.ets
        LogError(diagnostic::REST_ELEMENT_NOT_LAST);
        const auto pos = Lexer()->Save();
        Lexer()->NextToken();
        if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS) {
            // ...a: int, b: int)
            Lexer()->Rewind(pos);
            Lexer()->GetToken().SetTokenType(lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS);
        }
        // typo happened, just skip the token
        // ...a: int,)
    }
}

std::tuple<ir::Expression *, ir::TSTypeParameterInstantiation *> Parser::ParseTypeReferencePart(
    TypeAnnotationParsingOptions *options)
{
    ExpressionParseFlags flags = ExpressionParseFlags::NO_OPTS;

    if (((*options) & TypeAnnotationParsingOptions::POTENTIAL_NEW_ARRAY) != 0) {
        flags |= ExpressionParseFlags::POTENTIAL_NEW_ARRAY;
    }

    auto *typeName = ParseQualifiedName(flags);
    ir::TSTypeParameterInstantiation *typeParamInst = nullptr;
    // In a type alias or a heritage clause '<' cannot start a comparison.
    constexpr auto typeOnly =
        TypeAnnotationParsingOptions::TYPE_ALIAS_CONTEXT | TypeAnnotationParsingOptions::HERITAGE_CLAUSE;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT ||
        (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LESS_THAN &&
         ((*options & typeOnly) != 0 || Lexer()->HasMatchingGreaterThan()))) {
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT) {
            Lexer()->BackwardToken(lexer::TokenType::PUNCTUATOR_LESS_THAN, 1);
        }
        *options |= TypeAnnotationParsingOptions::ALLOW_WILDCARD;
        typeParamInst = ParseTypeParameterInstantiation(options);
        *options &= ~(TypeAnnotationParsingOptions::ALLOW_WILDCARD);
        // A malformed argument list is not an omitted argument list.
        if (typeParamInst == nullptr && (*options & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
            return {nullptr, nullptr};
        }
    }

    return {typeName, typeParamInst};
}

ir::TypeNode *Parser::ParseTypeReference(TypeAnnotationParsingOptions *options)
{
    auto startPos = Lexer()->GetToken().Start();
    ir::TypeReferencePart *typeRefPart = nullptr;

    while (true) {
        auto partPos = Lexer()->GetToken().Start();
        auto [typeName, typeParams] = ParseTypeReferencePart(options);
        if (typeName == nullptr) {
            typeName = AllocBrokenExpression(partPos);
        } else if (typeRefPart == nullptr && typeName->IsIdentifier()) {
            auto const name = typeName->AsIdentifier()->Name();
            if (name.Is("any") || name.Is("unknown")) {
                LogError(diagnostic::UNSUPPORTED_ANY_OR_UNKNOWN, {}, partPos);
                typeName = AllocBrokenExpression(typeName->Range());
            }
        }

        typeRefPart = AllocNode<ir::TypeReferencePart>(typeName, typeParams, typeRefPart, Allocator());
        ES2PANDA_ASSERT(typeRefPart != nullptr);
        auto endPos = typeParams == nullptr ? typeName->End() : typeParams->End();
        typeRefPart->SetRange({partPos, endPos});

        if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_PERIOD)) {
            if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_IS) {
                auto isPos = Lexer()->GetToken().Start();
                Lexer()->NextToken();  // eat 'is'
                Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT);
                LogError(diagnostic::UNSUPPORTED_TYPE_PREDICATE, {}, isPos);
                return AllocBrokenType({partPos, Lexer()->GetToken().End()});
            }
            break;
        }
    }

    auto *typeReference = AllocNode<ir::TypeReference>(typeRefPart, Allocator());
    ES2PANDA_ASSERT(typeReference != nullptr);
    typeReference->SetRange({startPos, typeRefPart->End()});
    return typeReference;
}

ir::TypeNode *Parser::ParseLiteralIdent(TypeAnnotationParsingOptions *options)
{
    if (Lexer()->GetToken().IsPredefinedType()) {
        return GetTypeAnnotationOfPrimitiveType(Lexer()->GetToken().KeywordType(), options);
    }

    return ParseTypeReference(options);
}

void Parser::ParseRightParenthesis(TypeAnnotationParsingOptions *options, ir::TypeNode *&typeAnnotation,
                                   lexer::LexerPosition savedPos)
{
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS)) {
        if (((*options) & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
            LogExpectedToken(lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS);
            Lexer()->NextToken();  // eat ')'
            return;
        }

        Lexer()->Rewind(savedPos);
        typeAnnotation = nullptr;
    }
}

void Parser::ReportIfVarDeclaration(VariableParsingFlags flags)
{
    if ((flags & VariableParsingFlags::VAR) != 0) {
        LogError(diagnostic::UNSUPPORTED_VAR);
    }
}

ir::Statement *Parser::ParseDefaultIfSingleExport(ir::ModifierFlags modifiers)
{
    auto tokenType = Lexer()->GetToken().Type();
    if (tokenType != lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        return ParseSingleExport(modifiers);
    }
    auto savePos = Lexer()->Save();
    Lexer()->NextToken();
    auto isSelectiveExport = Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT) &&
                             (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_COMMA ||
                              Lexer()->GetToken().Type() == lexer::TokenType::KEYW_AS ||
                              Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE);
    Lexer()->Rewind(savePos);
    return !isSelectiveExport ? ParseSingleExport(modifiers) : nullptr;
}

ir::ExportNamedDeclaration *Parser::CreateExportNamedDeclaration(const ExportSpecifiers &specs,
                                                                 const ir::ModifierFlags &modifiers,
                                                                 const lexer::SourcePosition &startLoc)
{
    ArenaVector<ir::ExportSpecifier *> exports(Allocator()->Adapter());
    auto endLoc = startLoc;
    for (auto spec : specs.named) {
        auto exportSpec = AllocNode<ir::ExportSpecifier>(spec->Local(), spec->Imported());
        exportSpec->SetRange(spec->Range());
        exports.emplace_back(exportSpec);
        endLoc = endLoc.index < spec->End().index ? spec->End() : endLoc;
    }

    if (specs.defaults.size() > 1 || ((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U &&
                                      specs.defaults.size() + specs.named.size() > 1)) {
        LogError(diagnostic::MULTIPLE_DEFAULT_EXPORT_SPECIFIERS, {}, startLoc);
    }
    for (auto spec : specs.defaults) {
        exports.emplace_back(spec);
        endLoc = endLoc.index < spec->End().index ? spec->End() : endLoc;
    }

    auto result = AllocNode<ir::ExportNamedDeclaration>(Allocator(), static_cast<ir::StringLiteral *>(nullptr),
                                                        std::move(exports));
    ES2PANDA_ASSERT(result != nullptr);
    result->AddModifiers(modifiers);
    result->SetRange({startLoc, endLoc});
    return result;
}

ir::Statement *Parser::ParseExport(lexer::SourcePosition startLoc, ir::ModifierFlags modifiers)
{
    if (auto *invalid = RejectOverloadList()) {
        return invalid;
    }

    // export a constant variable anonymously, as export default new A()
    if ((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U &&
        Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_MULTIPLY &&
        Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
        auto exportedExpression = ParseDefaultIfSingleExport(modifiers);
        if (exportedExpression != nullptr) {
            return exportedExpression;
        }
    }

    ArenaVector<ir::AstNode *> specifiers(Allocator()->Adapter());

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
        ParseNameSpaceSpecifier(&specifiers, true);
        // export * as xxx from yyy, the xxx should have export flag to pass the following check.
        specifiers[0]->AddModifiers(ir::ModifierFlags::EXPORT);
    } else if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        ir::ExportKinds exportKind =
            (modifiers & ir::ModifierFlags::EXPORT_TYPE) != 0U ? ir::ExportKinds::TYPES : ir::ExportKinds::ALL;
        auto specs = ParseExportNamedSpecifiers(exportKind, startLoc);

        if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_FROM) {
            if (!specs.defaults.empty()) {
                LogError(diagnostic::TOKEN_MISMATCH, {"identifier", "default"}, specs.defaults[0]->Start());
            }
            specifiers = util::Helpers::ConvertVector<ir::AstNode>(specs.named);
        } else {
            return CreateExportNamedDeclaration(specs, modifiers, startLoc);
        }
    } else {
        return ParseSingleExport(modifiers);
    }
    if ((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0) {
        LogError(diagnostic::DEFAULT_IN_REEXPORT);
    }
    if (GetProgram()->IsModulePart()) {
        LogError(diagnostic::MODULE_PART_IMPORT, {}, startLoc);
        SkipInvalidImport();
        return AllocBrokenStatement(startLoc);
    }
    auto *source = ParseImportPathBuildImport(std::move(specifiers), true, startLoc, ir::ImportKinds::ALL);
    auto *reExport = AllocNode<ir::ReExportDeclaration>(source);
    reExport->AddModifiers(modifiers);
    reExport->SetRange(source->Range());
    return reExport;
}

ir::ResolvedImportDeclaration *Parser::ParseImportPathBuildImport(ArenaVector<ir::AstNode *> &&specifiers,
                                                                  bool requireFrom, lexer::SourcePosition startLoc,
                                                                  ir::ImportKinds importKind)
{
    bool const missingFrom = requireFrom && !Lexer()->TryEatTokenKeyword(lexer::TokenType::KEYW_FROM);
    if (missingFrom) {
        LogError(diagnostic::EXPECTED_TOKEN, {"from"});
    }
    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_STRING) {
        if (!missingFrom) {
            LogError(diagnostic::EXPECTED_STRING_LITERAL);
        }
        auto *source = AllocNode<ir::StringLiteral>(ERROR_LITERAL);
        source->SetRange(Lexer()->GetToken().Loc());
        auto *decl = AllocNode<ir::ResolvedImportDeclaration>(source, util::ImportInfo {}, std::move(specifiers), importKind);
        decl->SetRange({startLoc, source->End()});
        SkipInvalidImport();
        return decl;
    }

    auto pathToResolve = Lexer()->GetToken().Ident();
    auto *importPathStringLiteral = AllocNode<ir::StringLiteral>(pathToResolve);
    ES2PANDA_ASSERT(importPathStringLiteral != nullptr);
    importPathStringLiteral->SetRange(Lexer()->GetToken().Loc());
    Lexer()->NextToken();
    auto *const importDeclaration = BuildImportDeclaration(importKind, std::move(specifiers), importPathStringLiteral,
                                                           const_cast<parser::Program *>(GetContext().GetProgram()));
    ES2PANDA_ASSERT(importDeclaration != nullptr);
    importDeclaration->SetRange({startLoc, importPathStringLiteral->End()});
    if (Lexer()->GetToken().Ident().Is("assert")) {
        LogError(diagnostic::UNSUPPORTED_IMPORT_ASSERTION);
        return importDeclaration;
    }
    ConsumeSemicolon(importDeclaration);
    return importDeclaration;
}

ir::ResolvedImportDeclaration *Parser::BuildImportDeclaration(ir::ImportKinds importKind,
                                                              ArenaVector<ir::AstNode *> &&specifiers,
                                                              ir::StringLiteral *pathToResolve,
                                                              parser::Program *program)
{
    auto importedProg = GetImportPathManager()->GatherImportInfo(program, pathToResolve);
    if (importedProg != nullptr) {
        return AllocNode<ir::ResolvedImportDeclaration>(pathToResolve, importedProg->GetImportInfo(),
                                                        std::move(specifiers), importKind);
    }
    return AllocNode<ir::ResolvedImportDeclaration>(pathToResolve, std::move(specifiers), importKind);
}

void Parser::ParseImportDeclarations(ArenaVector<ir::Statement *> &statements)
{
    while (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_IMPORT) {
        auto start = Lexer()->GetToken().Start();
        Lexer()->NextToken();  // eat import
        const auto kind = TryEatTypeKeyword() ? ir::ImportKinds::TYPES : ir::ImportKinds::ALL;
        ArenaVector<ir::AstNode *> specifiers(Allocator()->Adapter());
        ParseImportSpecifiers(&specifiers, kind);
        if (!specifiers.empty()) {
            statements.push_back(ParseImportPathBuildImport(std::move(specifiers), true, start, kind));
        }
    }
}

ir::ExportNamedDeclaration *Parser::ParseSingleExportForAnonymousConst(ir::ModifierFlags modifiers)
{
    ir::Expression *constantExpression = ParseExpression();

    auto *exported = AllocNode<ir::Identifier>(compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, Allocator());
    ES2PANDA_ASSERT(exported != nullptr);
    exported->SetRange(constantExpression->Range());

    ArenaVector<ir::ExportSpecifier *> exports(Allocator()->Adapter());
    auto *exportSpecifier = AllocNode<ir::ExportSpecifier>(exported, exported->Clone(Allocator(), nullptr));
    exportSpecifier->SetConstantExpression(constantExpression);
    exportSpecifier->SetDefault();
    exportSpecifier->SetRange(constantExpression->Range());
    exports.push_back(exportSpecifier);

    auto result = AllocNode<ir::ExportNamedDeclaration>(Allocator(), static_cast<ir::StringLiteral *>(nullptr),
                                                        std::move(exports));
    ES2PANDA_ASSERT(result != nullptr);
    result->SetRange(constantExpression->Range());
    result->AddModifiers(modifiers);
    ConsumeSemicolon(result);

    return result;
}

ir::ExportNamedDeclaration *Parser::ParseSingleExport(ir::ModifierFlags modifiers)
{
    lexer::Token token = Lexer()->GetToken();
    if (((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0) && token.Type() != lexer::TokenType::LITERAL_IDENT) {
        return ParseSingleExportForAnonymousConst(modifiers);
    }

    if (token.KeywordType() == lexer::TokenType::KEYW_AS) {
        LogError(diagnostic::UNSUPPORTED_EXPORT_AS_NAMESPACE, {}, token.Start());
        return nullptr;
    }
    if (token.Type() != lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::EXPORT_OF_NON_DECLARATION, {}, token.Start());
        return nullptr;
    }
    auto *exported = AllocNode<ir::Identifier>(token.Ident(), Allocator());
    exported->SetRange(Lexer()->GetToken().Loc());

    Lexer()->NextToken();  // eat exported variable name

    auto *specifier = AllocNode<ir::ExportSpecifier>(exported, ParseNamedExport(&token));
    specifier->SetRange(exported->Range());
    specifier->AddModifiers(modifiers);

    ArenaVector<ir::ExportSpecifier *> exports(Allocator()->Adapter());
    exports.emplace_back(specifier);

    auto result = AllocNode<ir::ExportNamedDeclaration>(Allocator(), static_cast<ir::StringLiteral *>(nullptr),
                                                        std::move(exports));
    result->SetRange(exported->Range());
    result->AddModifiers(modifiers);
    ConsumeSemicolon(result);

    return result;
}

bool Parser::IsPrimitiveType(const lexer::TokenType &tokenType)
{
    switch (tokenType) {
        case lexer::TokenType::KEYW_BIGINT:
        case lexer::TokenType::KEYW_BOOLEAN:
        case lexer::TokenType::KEYW_BYTE:
        case lexer::TokenType::KEYW_CHAR:
        case lexer::TokenType::KEYW_DOUBLE:
        case lexer::TokenType::KEYW_FLOAT:
        case lexer::TokenType::KEYW_INT:
        case lexer::TokenType::KEYW_LONG:
        case lexer::TokenType::KEYW_SHORT:
        case lexer::TokenType::KEYW_VOID:
        case lexer::TokenType::KEYW_ANY:
            return true;
        default:
            return false;
    }
}

bool Parser::ParseDefaultExportAlias(ArenaVector<ir::ImportSpecifier *> *result)
{
    auto start = Lexer()->GetToken().Loc();
    Lexer()->NextToken();
    auto *imported = AllocNode<ir::Identifier>(compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, Allocator());
    imported->SetRange(start);
    ir::Identifier *local;
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS)) {
        if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPECTED_IDENTIFIER);
            return false;
        }
        if ((GetContext().Status() & ParserStatus::IN_NAMESPACE) != 0) {
            LogError(diagnostic::NAMESPACE_EXPORT_ALIAS);
            Lexer()->NextToken();
            return true;
        }
        local = ParseNamedImport(&Lexer()->GetToken());
        Lexer()->NextToken();
    } else if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::EXPECTED_AS);
        Lexer()->NextToken();
        return false;
    } else {
        local = imported->Clone(Allocator(), nullptr);
    }
    auto *specifier = AllocNode<ir::ImportSpecifier>(imported, local);
    specifier->SetRange({imported->Start(), local->End()});
    result->emplace_back(specifier);
    return true;
}

bool Parser::ParseExportSpecifier(ArenaVector<ir::ImportSpecifier *> *result,
                                  ArenaVector<ir::ExportSpecifier *> *resultExportDefault)
{
    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
        auto *expression = ParseUnaryOrPrefixUpdateExpression();
        if (expression->IsBrokenExpression()) {
            return false;
        }
        if (!Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS)) {
            LogError(diagnostic::EXPECTED_AS);
            return false;
        }
        if (!Lexer()->TryEatTokenType(lexer::TokenType::KEYW_DEFAULT)) {
            LogError(diagnostic::EXPECTED_TOKEN, {"default"});
            Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT);
            return false;
        }
        auto *name = AllocNode<ir::Identifier>(compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, Allocator());
        name->SetRange(expression->Range());
        auto *spec = AllocNode<ir::ExportSpecifier>(name, name->Clone(Allocator(), nullptr));
        spec->SetRange(expression->Range());
        spec->SetConstantExpression(expression);
        spec->SetDefault();
        resultExportDefault->emplace_back(spec);
        return true;
    }

    lexer::Token importedToken = Lexer()->GetToken();
    auto *imported = ExpectIdentifier();

    ir::Identifier *local = nullptr;
    CheckModuleAsModifier();
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS)) {
        if ((GetContext().Status() & ParserStatus::IN_NAMESPACE) != 0) {
            LogError(diagnostic::NAMESPACE_EXPORT_ALIAS);
            return Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT) ||
                   Lexer()->TryEatTokenType(lexer::TokenType::KEYW_DEFAULT);
        }
        if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_DEFAULT) {
            auto *exportedAnonyConst = AllocNode<ir::ExportSpecifier>(imported, imported->Clone(Allocator(), nullptr));
            exportedAnonyConst->SetDefault();
            exportedAnonyConst->SetRange({Lexer()->GetToken().Start(), Lexer()->GetToken().End()});
            Lexer()->NextToken();
            resultExportDefault->emplace_back(exportedAnonyConst);
            return true;
        }
        if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPECTED_IDENTIFIER);
            return false;
        }
        local = ParseNamedImport(&Lexer()->GetToken());
        Lexer()->NextToken();
    } else {
        local = ParseNamedImport(&importedToken);
    }

    auto *specifier = AllocNode<ir::ImportSpecifier>(imported, local);
    ES2PANDA_ASSERT(specifier != nullptr);
    specifier->SetRange({imported->Start(), local->End()});

    result->emplace_back(specifier);
    return true;
}

void Parser::ParseNamedImportSpecifiers(ArenaVector<ir::AstNode *> *specifiers, ir::ImportKinds kind)
{
    auto const start = Lexer()->GetToken().Start();
    auto const count = specifiers->size();
    Lexer()->NextToken();  // eat '{'
    lexer::SourcePosition end;
    const bool valid = ParseList(
        lexer::TokenType::PUNCTUATOR_RIGHT_BRACE, lexer::NextTokenFlags::KEYWORD_TO_IDENT,
        [this, specifiers, kind](bool &typeOnly) {
            if (typeOnly && kind == ir::ImportKinds::TYPES) {
                LogError(diagnostic::REDUNDANT_TYPE_KEYWORD);
            }
            typeOnly = false;
            auto token = Lexer()->GetToken();
            if (token.Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
                LogError(diagnostic::ASTERISK_IN_NAMED_IMPORT_OR_EXPORT);
                Lexer()->NextToken();
                if (Lexer()->TryEatTokenKeyword(lexer::TokenType::KEYW_AS)) {
                    Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT);
                }
                return false;
            }
            bool const isDefault = token.KeywordType() == lexer::TokenType::KEYW_DEFAULT;
            if (!isDefault && token.Type() != lexer::TokenType::LITERAL_IDENT) {
                LogUnexpectedToken(token.Type());
                return false;
            }
            Lexer()->NextToken();
            bool const alias = Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS);
            if (isDefault && !alias) {
                LogError(diagnostic::EXPECTED_AS);
                return false;
            }
            if (alias && Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
                LogError(diagnostic::EXPECTED_IDENTIFIER);
                auto const type = Lexer()->GetToken().Type();
                if (type != lexer::TokenType::PUNCTUATOR_RIGHT_BRACE && type != lexer::TokenType::PUNCTUATOR_COMMA &&
                    type != lexer::TokenType::EOS) {
                    Lexer()->NextToken();
                }
                return false;
            }
            auto *local = ParseNamedImport(alias ? &Lexer()->GetToken() : &token);
            if (alias) {
                Lexer()->NextToken();
            }
            if (isDefault) {
                auto *specifier = AllocNode<ir::ImportDefaultSpecifier>(local);
                specifier->SetRange(local->Range());
                specifiers->push_back(specifier);
                return true;
            }
            auto *imported = AllocNode<ir::Identifier>(token.Ident(), Allocator());
            imported->SetRange(token.Loc());
            auto *specifier = AllocNode<ir::ImportSpecifier>(imported, local);
            specifier->SetRange({imported->Start(), local->End()});
            specifiers->push_back(specifier);
            return true;
        },
        &end, ParseListOptions::ALLOW_TRAILING_SEP | ParseListOptions::ALLOW_TYPE_KEYWORD);
    if (!valid && Lexer()->GetToken().KeywordType() != lexer::TokenType::KEYW_FROM) {
        while (!Lexer()->GetToken().NewLine() && Lexer()->GetToken().Type() != lexer::TokenType::EOS &&
               Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_SEMI_COLON &&
               Lexer()->GetToken().KeywordType() != lexer::TokenType::KEYW_FROM &&
               !Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE)) {
            Lexer()->NextToken();
        }
    }
    if (specifiers->size() == count) {
        specifiers->push_back(AllocBrokenExpression({start, end}));
        if (valid) {
            LogError(diagnostic::EMPTY_IMPORT_SPECIFIER_LIST);
        }
    }
}

ExportSpecifiers Parser::ParseExportNamedSpecifiers(const ir::ExportKinds exportKind, const lexer::SourcePosition &start)
{
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_LEFT_BRACE)) {
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
        Lexer()->NextToken();
    }

    ArenaVector<ir::ImportSpecifier *> result(Allocator()->Adapter());
    ArenaVector<ir::ExportSpecifier *> resultExportDefault(Allocator()->Adapter());

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE) {
        LogError(diagnostic::EMPTY_EXPORT_SPECIFIER_LIST, {}, start);
    }
    ParseList(
        lexer::TokenType::PUNCTUATOR_RIGHT_BRACE, lexer::NextTokenFlags::KEYWORD_TO_IDENT,
        [this, &result, &resultExportDefault, exportKind](bool &typeKeywordOnSpecifier) {
            if (typeKeywordOnSpecifier && exportKind == ir::ExportKinds::TYPES) {
                LogError(diagnostic::REDUNDANT_TYPE_KEYWORD);
            }
            if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
                LogError(diagnostic::ASTERISK_IN_NAMED_IMPORT_OR_EXPORT);
            }

            typeKeywordOnSpecifier = false;
            if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_DEFAULT) {
                return ParseDefaultExportAlias(&result);
            }
            return ParseExportSpecifier(&result, &resultExportDefault);
        },
        nullptr, ParseListOptions::ALLOW_TRAILING_SEP | ParseListOptions::ALLOW_TYPE_KEYWORD);
    return {std::move(result), std::move(resultExportDefault)};
}

void Parser::ParseNameSpaceSpecifier(ArenaVector<ir::AstNode *> *specifiers, bool isReExport)
{
    auto const start = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat '*'

    auto const &token = Lexer()->GetToken();
    const bool bare = token.KeywordType() == lexer::TokenType::KEYW_FROM ||
                      token.Type() == lexer::TokenType::PUNCTUATOR_COMMA;
    ir::Identifier *local;
    auto end = token.End();
    if (bare) {
        if (!isReExport) {
            LogError(diagnostic::EXPECTED_TOKEN, {"as"});
        }
        local = AllocNode<ir::Identifier>(util::StringView(""), Allocator());
    } else {
        // The lexer already diagnosed an escaped keyword.
        if (token.Type() == lexer::TokenType::LITERAL_IDENT && token.Ident().Is("as")) {
            Lexer()->NextToken();
        } else if (!Lexer()->TryEatTokenKeyword(lexer::TokenType::KEYW_AS)) {
            LogError(diagnostic::TOKEN_MISMATCH, {"as", TokenToString(token.Type())});
            if (!isReExport) {
                SkipInvalidImport();
                specifiers->clear();
                return;
            }
        }
        if (!isReExport && token.Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPECTED_IDENTIFIER);
            SkipInvalidImport();
            specifiers->clear();
            return;
        }
        local = ParseNamedImport(&Lexer()->GetToken());
        end = local->End();
        Lexer()->NextToken();
    }
    auto *specifier = AllocNode<ir::ImportNamespaceSpecifier>(local);
    specifier->SetRange({start, end});
    specifiers->push_back(specifier);
}

void Parser::ParseImportSpecifiers(ArenaVector<ir::AstNode *> *specifiers, ir::ImportKinds kind)
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
        ParseNameSpaceSpecifier(specifiers);
        return;
    }
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        ParseNamedImportSpecifiers(specifiers, kind);
        return;
    }
    if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_STRING) {
        LogError(diagnostic::UNSUPPORTED_SIDE_EFFECT_IMPORT);
        Lexer()->NextToken();
        Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON);
        return;
    }
    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::EXPECTED_IDENTIFIER);
        SkipInvalidImport();
        return;
    }

    auto *local = ParseNamedImport(&Lexer()->GetToken());
    Lexer()->NextToken();
    auto *specifier = AllocNode<ir::ImportDefaultSpecifier>(local);
    specifier->SetRange(local->Range());
    specifiers->push_back(specifier);

    bool const comma = Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COMMA);
    auto const next = Lexer()->GetToken().Type();
    if (next == lexer::TokenType::PUNCTUATOR_MULTIPLY || next == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        if (!comma) {
            LogError(diagnostic::EXPECTED_TOKEN, {","});
        }
        if (next == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
            ParseNameSpaceSpecifier(specifiers);
        } else {
            ParseNamedImportSpecifiers(specifiers, kind);
        }
    } else if (comma) {
        LogError(diagnostic::EXPECTED_ALTERNATIVE_TOKENS, {"*", "{"});
    } else if (next == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        LogError(diagnostic::UNSUPPORTED_IMPORT_ASSIGNMENT);
        specifiers->clear();
        SkipInvalidImport();
    }
}

void Parser::SkipInvalidImport()
{
    const auto nested = ParserStatus::FUNCTION | ParserStatus::IN_CLASS_BODY | ParserStatus::IN_NAMESPACE;
    while (!Lexer()->GetToken().NewLine() && Lexer()->GetToken().Type() != lexer::TokenType::EOS &&
           Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_SEMI_COLON) {
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE &&
            (context_.Status() & nested) != 0U) {
            return;
        }
        Lexer()->NextToken();
    }
    Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON);
}

void Parser::CheckModuleAsModifier()
{
    if ((Lexer()->GetToken().Flags() & lexer::TokenFlags::HAS_ESCAPE) != 0U) {
        LogError(diagnostic::ESCAPE_IN_AS_KEYWORD);
    }
}

ir::AnnotatedExpression *Parser::GetAnnotatedExpressionFromParam()
{
    ir::AnnotatedExpression *parameter = nullptr;

    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::LITERAL_IDENT: {
            parameter = AllocNode<ir::Identifier>(Lexer()->GetToken().Ident(), Allocator());
            ES2PANDA_ASSERT(parameter != nullptr);

            parameter->SetRange(Lexer()->GetToken().Loc());

            break;
        }

        case lexer::TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD: {
            const auto startLoc = Lexer()->GetToken().Start();
            Lexer()->NextToken();

            if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
                LogExpectedToken(lexer::TokenType::LITERAL_IDENT);
            }

            auto *const restIdent = AllocNode<ir::Identifier>(Lexer()->GetToken().Ident(), Allocator());
            ES2PANDA_ASSERT(restIdent != nullptr);
            restIdent->SetRange(Lexer()->GetToken().Loc());

            parameter = AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, Allocator(), restIdent);
            ES2PANDA_ASSERT(parameter != nullptr);
            parameter->SetRange({startLoc, Lexer()->GetToken().End()});
            break;
        }

        default: {
            LogError(diagnostic::EXPECTED_IDENTIFIER);
            return AllocBrokenExpression(Lexer()->GetToken().Loc());
        }
    }

    Lexer()->NextToken();
    return parameter;
}

ir::Expression *Parser::ParseFunctionParameterAnnotations()
{
    EatLeadingAtForAnnotation();

    auto annotations = ParseAnnotations(false);
    auto savePos = Lexer()->GetToken().Start();
    ir::Expression *result = ParseFunctionParameter();
    if (result != nullptr && !result->IsBrokenExpression()) {
        ApplyAnnotationsToNode(result, std::move(annotations), savePos);
    }
    return result;
}

ir::Expression *Parser::ParseFunctionReceiver()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::KEYW_THIS);
    auto thisLoc = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat 'this';
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON)) {
        LogError(diagnostic::MISSING_RECEIVER_TYPE);
        return AllocBrokenExpression(Lexer()->GetToken().Loc());
    }

    TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
    ir::TypeNode *typeAnnotation = ParseTypeAnnotation(&options);

    if (!GetContext().AllowReceiver()) {
        LogError(diagnostic::RECEIVER_NOT_ALLOWED, {}, thisLoc);
        return AllocBrokenExpression(thisLoc);
    }

    if (typeAnnotation->IsBrokenTypeNode()) {
        return AllocBrokenExpression(thisLoc);
    }

    return CreateParameterThis(typeAnnotation);
}

void Parser::SkipInvalidType() const
{
    int openParenthesisCount = 1;
    int openBraceCount = 0;
    while (Lexer()->GetToken().Type() != lexer::TokenType::EOS &&
           !(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_COMMA && openBraceCount == 0)) {
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
            openBraceCount++;
        }
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE) {
            openBraceCount--;
        }
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
            openParenthesisCount++;
        }
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS) {
            openParenthesisCount--;
        }
        if (openParenthesisCount == 0) {
            break;
        }
        Lexer()->NextToken();
    }
}

bool Parser::IsFixedArrayTypeNode(ir::AstNode *node)
{
    return node->IsTypeReference() &&
           node->AsTypeReference()->BaseName()->Name() == compiler::Signatures::FIXED_ARRAY_TYPE_NAME;
}

ir::ThisExpression *Parser::ParseThisExpression()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::KEYW_THIS);

    auto *thisExprNode = AllocNode<ir::ThisExpression>();
    ES2PANDA_ASSERT(thisExprNode != nullptr);
    thisExprNode->SetRange(Lexer()->GetToken().Loc());

    Lexer()->NextToken();
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_QUESTION_DOT) {
        LogError(diagnostic::UNSUPPORTED_OPTIONAL_CHAIN_ON_THIS);
    }
    return thisExprNode;
}

ir::Expression *Parser::ParseFunctionParameter()
{
    RejectDeclareModifier();
    switch (Lexer()->GetToken().Type()) {
        case lexer::TokenType::KEYW_PRIVATE:
        case lexer::TokenType::KEYW_PUBLIC:
        case lexer::TokenType::KEYW_PROTECTED:
            LogError(diagnostic::PARAMETER_PROPERTY);
            Lexer()->NextToken();
            [[fallthrough]];
        default:
            break;
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_AT) {
        return ParseFunctionParameterAnnotations();
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_THIS) {
        return ParseFunctionReceiver();
    }

    auto *const paramIdent = GetAnnotatedExpressionFromParam();

    bool isOptional = false;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_QUESTION_MARK) {
        isOptional = true;
        if (paramIdent->IsRestElement()) {
            LogError(diagnostic::OPTIONAL_OR_DEFAULTED_REST_PARAMETER);
        }
        Lexer()->NextToken();  // eat '?'
    }

    const bool isArrow = (GetContext().Status() & ParserStatus::ARROW_FUNCTION) != 0;

    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON)) {
        TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
        ir::TypeNode *typeAnnotation = ParseTypeAnnotation(&options);
        ES2PANDA_ASSERT(typeAnnotation != nullptr);
        if (typeAnnotation->IsBrokenTypeNode()) {
            // the compiler can't process "declare class A { static foo(x: {key: string}[]):void; }" correctly
            // and resolve "{key: string}" as function body, so skip invalid types
            SkipInvalidType();
        }
        paramIdent->SetTypeAnnotation(typeAnnotation);
        paramIdent->SetEnd(typeAnnotation->End());
    }

    if ((!isArrow || isOptional) && paramIdent->TypeAnnotation() == nullptr) {
        LogError(diagnostic::MISSING_PARAMETER_TYPE);
        paramIdent->SetTsTypeAnnotation(AllocBrokenType(Lexer()->GetToken().Loc()));
    }

    return ParseFunctionParameterExpression(paramIdent, isOptional);
}

ir::Expression *Parser::CreateParameterThis(ir::TypeNode *typeAnnotation)
{
    auto *paramIdent = AllocNode<ir::Identifier>(varbinder::Binder::MANDATORY_PARAM_THIS, Allocator());
    ES2PANDA_ASSERT(paramIdent != nullptr);
    paramIdent->SetRange(Lexer()->GetToken().Loc());

    paramIdent->SetTypeAnnotation(typeAnnotation);

    auto *paramExpression = AllocNode<ir::ParameterExpression>(paramIdent, false, Allocator());
    ES2PANDA_ASSERT(paramExpression != nullptr);
    paramExpression->SetRange({paramIdent->Start(), paramIdent->End()});

    return paramExpression;
}

ir::Expression *Parser::ParseVariableDeclaratorKey(VariableParsingFlags flags)
{
    ir::Expression *init = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_COLON) {
        if ((flags & VariableParsingFlags::DEFAULT_EXPORT) != 0U) {
            // A declaration of an anonymous default has no source-level binding.
            init = AllocNode<ir::Identifier>(compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, Allocator());
            init->SetRange(Lexer()->GetToken().Loc());
        } else {
            LogError(diagnostic::EXPECTED_IDENTIFIER_GOT_TOKEN, {":"});
            init = AllocBrokenExpression(Lexer()->GetToken().Loc());
        }
    } else if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        init = ParseArrayOrDestructuringExpression(ExpressionParseFlags::MUST_BE_PATTERN);
    } else {
        init = ExpectIdentifier();
    }
    ES2PANDA_ASSERT(init != nullptr);
    ir::TypeNode *typeAnnotation = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_QUESTION_MARK) {
        Lexer()->NextToken();  // eat '?'
        if ((flags & VariableParsingFlags::IN_FOR) != 0U &&
            Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_OF) {
            LogError(diagnostic::OPTIONAL_FOR_OF_VARIABLE);
        } else {
            init->AddModifiers(ir::ModifierFlags::OPTIONAL);
            LogError(diagnostic::OPTIONAL_VARIABLE);
        }
    }

    if (auto const tokenType = Lexer()->GetToken().Type(); tokenType == lexer::TokenType::PUNCTUATOR_COLON) {
        Lexer()->NextToken();  // eat ':'
        TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
        typeAnnotation = ParseTypeAnnotation(&options);
    } else if (InAmbientContext() && init->IsIdentifier() && !init->IsBrokenExpression()) {
        LogError(diagnostic::MISSING_TYPE_ANNOTATION, {init->AsIdentifier()->Name()}, init->Start());
    }

    if (init->IsAnnotatedExpression() && typeAnnotation != nullptr) {
        init->AsAnnotatedExpression()->SetTypeAnnotation(typeAnnotation);
    }
    return init;
}

ir::VariableDeclarator *Parser::ParseVariableDeclaratorInitializer(ir::Expression *init, VariableParsingFlags flags,
                                                                   const lexer::SourcePosition &startLoc)
{
    Lexer()->NextToken();

    ir::Expression *initializer = ParseExpression();
    lexer::SourcePosition endLoc = initializer->End();

    if (InAmbientContext() && !init->IsBrokenExpression()) {
        auto name = init->AsIdentifier()->Name();
        if (name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
            name = util::StringView("default");
        }
        LogError(diagnostic::AMBIENT_INITIALIZER, {name}, initializer->Start());
    }

    auto *declarator = AllocNode<ir::VariableDeclarator>(GetFlag(flags), init, initializer);
    declarator->SetRange({startLoc, endLoc});

    return declarator;
}

ir::VariableDeclarator *Parser::ParseVariableDeclarator(ir::Expression *init, lexer::SourcePosition startLoc,
                                                        VariableParsingFlags flags)
{
    if (init->IsDestructuring() && InAmbientContext()) {
        LogError(diagnostic::AMBIENT_DESTRUCTURING, {}, startLoc);
        if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION)) {
            ParseExpression();
        }
        return nullptr;
    }
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        return ParseVariableDeclaratorInitializer(init, flags, startLoc);
    }

    bool const iterationBinding = (flags & VariableParsingFlags::IN_FOR) != 0U && Lexer()->GetToken().IsForInOf();
    if (init->IsDestructuring()) {
        LogError(diagnostic::MISSING_DESTRUCTURING_INITIALIZER, {}, startLoc);
    } else if (!init->IsBrokenExpression() && !InAmbientContext() && !iterationBinding) {
        bool const hasType = init->AsIdentifier()->TypeAnnotation() != nullptr;
        if ((flags & VariableParsingFlags::CONST) != 0U) {
            // The standard library initializes typed module constants in a shared static block.
            bool const local = GetContext().IsFunctionOrParam() ||
                               (GetContext().Status() & ParserStatus::STATIC_BLOCK) != 0 ||
                               (flags & VariableParsingFlags::IN_FOR) != 0U;
            if (local || !hasType || !util::Helpers::IsStdLib(GetProgram())) {
                LogError(diagnostic::CONST_WITHOUT_INITIALIZER, {}, startLoc);
            }
        } else if (!hasType) {
            LogError(diagnostic::MISSING_VARIABLE_TYPE_OR_INITIALIZER, {}, startLoc);
        }
    }

    lexer::SourcePosition endLoc = init->End();
    auto declarator = AllocNode<ir::VariableDeclarator>(GetFlag(flags), init);
    declarator->SetRange({startLoc, endLoc});

    // NOTE (psiket)  Transfer the OPTIONAL flag from the init to the declarator?
    return declarator;
}

ir::Expression *Parser::ParseCatchParam()
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS, false);
        return nullptr;
    }
    ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS);
    ir::AnnotatedExpression *param = nullptr;

    bool checkRestrictedBinding = true;
    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
        // tryCatchMissingParam.ets
        LogError(diagnostic::EXPECTED_IDENTIFIER);
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS) {
            checkRestrictedBinding = false;
        } else {
            Lexer()->GetToken().SetTokenType(lexer::TokenType::LITERAL_IDENT);
            Lexer()->GetToken().SetTokenStr(ERROR_LITERAL);
        }
    }
    if (!checkRestrictedBinding) {
        ExpectToken(lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS);
        return nullptr;
    }

    CheckRestrictedBinding();
    param = ExpectIdentifier();
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_COLON) {
        LogError(diagnostic::CATCH_PARAMETER_TYPE);
        Lexer()->NextToken();
        auto options = TypeAnnotationParsingOptions::REPORT_ERROR;
        ParseTypeAnnotation(&options);
    }
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        LogError(diagnostic::CATCH_PARAMETER_INITIALIZER);
        Lexer()->NextToken();
        ParseExpression();
    }
    ExpectToken(lexer::TokenType::PUNCTUATOR_RIGHT_PARENTHESIS);
    return param;
}

ir::Statement *Parser::ParseImportDeclaration([[maybe_unused]] StatementParsingFlags flags)
{
    bool isError = false;
    if ((flags & StatementParsingFlags::GLOBAL) == 0) {
        LogError(diagnostic::MISPLACED_IMPORT);
        isError = true;
    }

    char32_t nextChar = Lexer()->Lookahead();
    if (nextChar == lexer::LEX_CHAR_LEFT_PAREN || nextChar == lexer::LEX_CHAR_DOT) {
        return ParseExpressionStatement();
    }

    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat import

    ArenaVector<ir::AstNode *> specifiers(Allocator()->Adapter());

    ir::ResolvedImportDeclaration *importDeclaration {};
    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_STRING) {
        ParseImportSpecifiers(&specifiers, ir::ImportKinds::ALL);
        if (specifiers.empty()) {
            return AllocBrokenStatement(startLoc);
        }
        importDeclaration = ParseImportPathBuildImport(std::move(specifiers), true, startLoc, ir::ImportKinds::ALL);
    } else {
        importDeclaration = ParseImportPathBuildImport(std::move(specifiers), false, startLoc, ir::ImportKinds::ALL);
    }

    return isError ? AllocBrokenStatement(startLoc) : importDeclaration;
}

ir::Statement *Parser::ParseExportDeclaration([[maybe_unused]] StatementParsingFlags flags)
{
    LogUnexpectedToken(lexer::TokenType::KEYW_EXPORT);
    return AllocBrokenStatement(Lexer()->GetToken().Loc());
}

ir::Expression *Parser::ParseInstanceofType()
{
    TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR |
                                           TypeAnnotationParsingOptions::ANNOTATION_NOT_ALLOW |
                                           TypeAnnotationParsingOptions::INSTANCEOF;
    if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_NULL) {
        auto *typeAnnotation = AllocNode<ir::NullLiteral>();
        ES2PANDA_ASSERT(typeAnnotation != nullptr);
        typeAnnotation->SetRange(Lexer()->GetToken().Loc());
        Lexer()->NextToken();
        return typeAnnotation;
    }

    return ParseTypeAnnotation(&options);
}

bool Parser::ParsePotentialGenericFunctionCall(ir::Expression *primaryExpr, ir::Expression **returnExpression,
                                               [[maybe_unused]] const lexer::SourcePosition &startLoc,
                                               bool ignoreCallExpression)
{
    if (Lexer()->Lookahead() == lexer::LEX_CHAR_LESS_THAN ||
        (!primaryExpr->IsIdentifier() && !primaryExpr->IsMemberExpression() && !primaryExpr->IsIntrinsicNode())) {
        return true;
    }

    const auto savedPos = Lexer()->Save();
    const auto diagnostics = DiagnosticEngine().Save();

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT) {
        Lexer()->BackwardToken(lexer::TokenType::PUNCTUATOR_LESS_THAN, 1);
    }

    TypeAnnotationParsingOptions options =
        TypeAnnotationParsingOptions::ALLOW_WILDCARD | TypeAnnotationParsingOptions::IGNORE_FUNCTION_TYPE;
    ir::TSTypeParameterInstantiation *typeParams = ParseTypeParameterInstantiation(&options);

    if (typeParams == nullptr || Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_PERIOD) {
        Lexer()->Rewind(savedPos);
        DiagnosticEngine().Rollback(diagnostics);
        return true;
    }

    // unexpected_token_49,ets, 50, 51
    if (Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
        *returnExpression = AllocNode<ir::GenericInstantiatedNode>(primaryExpr, typeParams);
        // NOLINTNEXTLINE(clang-analyzer-core.CallAndMessage)
        (*returnExpression)->SetRange({startLoc, Lexer()->GetToken().Start()});
        return false;
    }

    if (!ignoreCallExpression) {
        *returnExpression = ParseCallExpression(*returnExpression, false);
        (*returnExpression)->AsCallExpression()->SetTypeParams(typeParams);
        return false;
    }

    Lexer()->Rewind(savedPos);
    DiagnosticEngine().Rollback(diagnostics);
    return true;
}

ir::ModifierFlags Parser::ParseTypeVarianceModifier(TypeAnnotationParsingOptions *const options)
{
    if ((*options & TypeAnnotationParsingOptions::ALLOW_WILDCARD) == 0 &&
        (*options & TypeAnnotationParsingOptions::ALLOW_DECLARATION_SITE_VARIANCE) == 0) {
        LogError(diagnostic::VARIANCE_NOT_ALLOWED);
    }

    switch (Lexer()->GetToken().KeywordType()) {
        case lexer::TokenType::KEYW_IN: {
            Lexer()->NextToken();
            return ir::ModifierFlags::IN;
        }
        case lexer::TokenType::KEYW_OUT: {
            Lexer()->NextToken();
            return ir::ModifierFlags::OUT;
        }
        default: {
            return ir::ModifierFlags::NONE;
        }
    }
}

ir::AstNode *Parser::ParseAmbientSignature(const lexer::SourcePosition &startPos)
{
    auto const indexName = ParseIndexName();
    auto [typeAnno, returnType] = ParseIndexTypeAndReturnType();

    if (typeAnno == nullptr || returnType == nullptr || returnType->IsBrokenTypeNode()) {
        return AllocBrokenStatement({startPos, Lexer()->GetToken().End()});
    }

    auto *signature = AllocNode<ir::IndexSignature>(indexName, typeAnno, returnType);
    ES2PANDA_ASSERT(signature != nullptr);
    signature->SetRange({startPos, Lexer()->GetToken().End()});
    return signature;
}

util::StringView Parser::ParseIndexName()
{
    if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
        LogUnexpectedToken(Lexer()->GetToken());
        while (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
            switch (Lexer()->GetToken().Type()) {
                case lexer::TokenType::PUNCTUATOR_COLON:
                case lexer::TokenType::PUNCTUATOR_RIGHT_SQUARE_BRACKET:
                case lexer::TokenType::PUNCTUATOR_RIGHT_BRACE:
                case lexer::TokenType::EOS:
                    return ERROR_LITERAL;
                default:
                    Lexer()->NextToken();
            }
        }
    }
    auto const indexName = Lexer()->GetToken().Ident();
    Lexer()->NextToken();
    return indexName;
}

std::pair<ir::TypeNode *, ir::TypeNode *> Parser::ParseIndexTypeAndReturnType()
{
    using TT = lexer::TokenType;
    auto *lexer = Lexer();
    ir::TypeNode *indexType = nullptr;
    auto const hasColon = lexer->TryEatTokenType(TT::PUNCTUATOR_COLON);
    auto const &token = lexer->GetToken();
    if (!hasColon || token.Type() == TT::PUNCTUATOR_RIGHT_SQUARE_BRACKET) {
        LogError(diagnostic::MISSING_INDEX_TYPE_ANNOTATION);
    }
    if (token.Type() != TT::PUNCTUATOR_RIGHT_SQUARE_BRACKET) {
        if (token.KeywordType() == TT::KEYW_NUMBER || token.KeywordType() == TT::KEYW_STRING ||
            token.KeywordType() == TT::KEYW_INT) {
            auto options = TypeAnnotationParsingOptions::NO_OPTS;
            indexType = ParseTypeAnnotation(&options);
        } else {
            if (hasColon) {
                LogError(diagnostic::INVALID_INDEX_SIGNATURE_KEY_TYPE, {token.ToString()});
            }
            if (token.Type() != TT::PUNCTUATOR_COLON && token.Type() != TT::PUNCTUATOR_RIGHT_BRACE &&
                token.Type() != TT::EOS) {
                lexer->NextToken();
            }
        }
    }

    if (!lexer->TryEatTokenType(TT::PUNCTUATOR_RIGHT_SQUARE_BRACKET)) {
        LogError(diagnostic::MISSING_INDEX_SIGNATURE_BRACKET);
    }
    if (!lexer->TryEatTokenType(TT::PUNCTUATOR_COLON)) {
        LogError(diagnostic::MISSING_INDEX_RESULT_TYPE);
        return {};
    }
    if (token.Type() == TT::PUNCTUATOR_RIGHT_BRACE || token.Type() == TT::PUNCTUATOR_SEMI_COLON ||
        token.Type() == TT::EOS) {
        LogError(diagnostic::INVALID_INDEX_SIGNATURE_TYPE);
        return {};
    }
    auto options = TypeAnnotationParsingOptions::RETURN_TYPE | TypeAnnotationParsingOptions::REPORT_ERROR;
    return {indexType, ParseTypeAnnotation(&options)};
}

ir::TSTypeParameter *Parser::ParseTypeParameter([[maybe_unused]] TypeAnnotationParsingOptions *options)
{
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();
    ArenaVector<ir::AnnotationUsage *> annotations {Allocator()->Adapter()};
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_AT) {
        EatLeadingAtForAnnotation();
        annotations = ParseAnnotations(false);
    }

    const auto varianceModifier = [this, options] {
        switch (Lexer()->GetToken().KeywordType()) {
            case lexer::TokenType::KEYW_IN:
            case lexer::TokenType::KEYW_OUT:
                return ParseTypeVarianceModifier(options);
            default:
                return ir::ModifierFlags::NONE;
        }
    }();

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_AT) {
        EatLeadingAtForAnnotation();
        auto moreAnnos = ParseAnnotations(false);
        for (auto *anno : moreAnnos) {
            annotations.push_back(anno);
        }
    }
    auto saveLoc = Lexer()->GetToken().Start();
    auto *paramIdent = ExpectIdentifier(false, false, *options | TypeAnnotationParsingOptions::REPORT_ERROR);

    ir::TypeNode *constraint = nullptr;
    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_EXTENDS) {
        Lexer()->NextToken();
        TypeAnnotationParsingOptions newOptions = TypeAnnotationParsingOptions::REPORT_ERROR;
        constraint = ParseTypeAnnotation(&newOptions);
    }

    ir::TypeNode *defaultType = nullptr;

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        Lexer()->NextToken();  // eat '='
        defaultType = ParseTypeAnnotation(options);
    }

    auto *typeParam =
        AllocNode<ir::TSTypeParameter>(paramIdent, constraint, defaultType, varianceModifier, Allocator());

    ES2PANDA_ASSERT(typeParam != nullptr);
    ApplyAnnotationsToNode(typeParam, std::move(annotations), saveLoc);
    typeParam->SetRange({startLoc, Lexer()->GetToken().End()});
    return typeParam;
}

ir::Identifier *Parser::ParseDeclaredTypeName(bool isAlias)
{
    if (!isAlias && Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        // The body still belongs to this declaration.
        LogError(diagnostic::EXPECTED_NAME, {"type"});
        return AllocBrokenExpression(Lexer()->GetToken().Start());
    }
    auto *id = ExpectIdentifier(false, !isAlias);
    auto const name = id->Name();
    if (name == compiler::Signatures::FIXED_ARRAY_TYPE_NAME || name == compiler::Signatures::VALUE_ARRAY_TYPE_NAME ||
        name.Is("unknown")) {
        LogError(diagnostic::RESERVED_TYPE_OR_VARIABLE_NAME, {name}, id->Start());
        return AllocBrokenExpression(id->Range());
    }
    return id;
}

bool Parser::IsStructKeyword() const
{
    return (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT &&
            Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_STRUCT);
}

ir::FunctionDeclaration *Parser::ParseFunctionDeclaration(bool canBeAnonymous, ir::ModifierFlags modifiers)
{
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();

    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::KEYW_FUNCTION);
    Lexer()->NextToken();
    auto newStatus = ParserStatus::NEED_RETURN_TYPE | ParserStatus::ALLOW_SUPER;

    if ((modifiers & ir::ModifierFlags::ASYNC) != 0) {
        newStatus |= ParserStatus::ASYNC_FUNCTION;
    }

    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_MULTIPLY)) {
        LogError(diagnostic::UNSUPPORTED_GENERATOR);
        newStatus |= ParserStatus::GENERATOR_FUNCTION;
    }

    ir::Identifier *funcIdentNode = nullptr;

    const auto &name = Lexer()->GetToken();
    if (name.Type() == lexer::TokenType::LITERAL_IDENT || (!canBeAnonymous && (name.IsKeyword() || name.IsLiteral()))) {
        funcIdentNode = ExpectIdentifier();
    } else if (!canBeAnonymous) {
        LogError(diagnostic::EXPECTED_IDENTIFIER);
        funcIdentNode = AllocBrokenExpression(Lexer()->GetToken().Loc());
    }

    if (funcIdentNode != nullptr) {
        CheckRestrictedBinding(funcIdentNode->Name(), funcIdentNode->Start());
    }

    ir::ScriptFunction *func =
        ParseFunction(newStatus | ParserStatus::FUNCTION_DECLARATION | ParserStatus::ALLOW_RECEIVER);
    ES2PANDA_ASSERT(func != nullptr);
    if (funcIdentNode != nullptr) {  // Error processing.
        func->SetIdent(funcIdentNode);
    }

    auto *funcDecl = AllocNode<ir::FunctionDeclaration>(Allocator(), func);
    if (func->IsOverload() && Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_SEMI_COLON) {
        Lexer()->NextToken();
    }

    ES2PANDA_ASSERT(funcDecl != nullptr);
    funcDecl->SetRange(func->Range());
    func->AddModifiers(modifiers);
    func->SetStart(startLoc);
    return funcDecl;
}

// NOLINTNEXTLINE(google-default-arguments)
void Parser::ValidateGetterSetter(ir::MethodDefinitionKind methodDefinition, const ir::ScriptFunction *func,
                                  bool hasReceiver)
{
    const auto &params = func->Params();
    const size_t receiverOffset = hasReceiver ? 1 : 0;
    if (methodDefinition == ir::MethodDefinitionKind::SET) {
        if (func->ReturnTypeAnnotation() != nullptr) {
            LogError(diagnostic::SETTER_RETURN_TYPE, {}, func->Start());
        }
        if (params.size() != 1 + receiverOffset) {
            LogError(hasReceiver ? diagnostic::EXTENSION_SETTER_PARAMETER_COUNT : diagnostic::SETTER_PARAMETER_COUNT,
                     {}, func->Start());
            return;
        }
        // For , the param type must be ParameterExpression.
        // Otherwise it has been logged error before, no need continue check.
        if (!params[0 + receiverOffset]->IsParameterExpression()) {
            ES2PANDA_ASSERT(DiagnosticEngine().IsAnyError());
            return;
        }
        auto setterParam = params[0 + receiverOffset]->AsParameterExpression();
        if (setterParam->IsOptional()) {
            LogError(diagnostic::OPTIONAL_SETTER_PARAMETER, {}, params[0 + receiverOffset]->Start());
        } else if (setterParam->Spread() != nullptr) {
            LogError(diagnostic::REST_SETTER_PARAMETER, {}, params[0 + receiverOffset]->Start());
        }
    } else if (methodDefinition == ir::MethodDefinitionKind::GET) {
        if (params.size() != receiverOffset) {
            LogError(hasReceiver ? diagnostic::EXTENSION_GETTER_PARAMETER_COUNT : diagnostic::GETTER_WITH_PARAMETERS,
                     {}, func->Start());
        }
    }
}

ir::FunctionDeclaration *Parser::ParseTopLevelAccessor(ir::ModifierFlags modifiers)
{
    ES2PANDA_ASSERT(Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_GET ||
                    Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_SET);

    bool isGetter = Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_GET;
    lexer::SourcePosition startLoc = Lexer()->GetToken().Start();

    Lexer()->NextToken();
    auto newStatus = ParserStatus::ALLOW_SUPER | ParserStatus::FUNCTION_DECLARATION | ParserStatus::ALLOW_RECEIVER;

    ir::Identifier *funcIdentNode = ExpectIdentifier();
    ES2PANDA_ASSERT(funcIdentNode != nullptr);
    CheckRestrictedBinding(funcIdentNode->Name(), funcIdentNode->Start());

    ir::ScriptFunction *func =
        isGetter ? ParseFunction(newStatus | ParserStatus::NEED_RETURN_TYPE) : ParseFunction(newStatus);
    ES2PANDA_ASSERT(func != nullptr);
    func->SetStart(startLoc);

    auto const &params = func->Params();
    bool hasReceiver = !params.empty() && params[0]->IsParameterExpression() &&
                       params[0]->AsParameterExpression()->Ident()->IsReceiver();

    if (isGetter) {
        func->AddFlag(ir::ScriptFunctionFlags::GETTER);
    } else {
        func->AddFlag(ir::ScriptFunctionFlags::SETTER);
    }

    ValidateGetterSetter(isGetter ? ir::MethodDefinitionKind::GET : ir::MethodDefinitionKind::SET, func, hasReceiver);

    func->SetIdent(funcIdentNode);

    auto *funcDecl = AllocNode<ir::FunctionDeclaration>(Allocator(), func);
    ES2PANDA_ASSERT(funcDecl != nullptr);
    funcDecl->SetRange(func->Range());
    func->AddModifiers(modifiers);
    return funcDecl;
}

//================================================================================================//
//  ExternalSourceParser class
//================================================================================================//

ExternalSourceParser::ExternalSourceParser(Parser *parser, Program *newProgram)
    : parser_(parser),
      savedProgram_(parser_->GetProgram()),
      savedLexer_(parser_->Lexer()),
      savedTopScope_(parser_->GetProgram()->Binder()->TopScope())
{
    parser_->SetProgram(newProgram);
    parser_->GetContext().SetProgram(newProgram);
}

ExternalSourceParser::~ExternalSourceParser()
{
    parser_->SetLexer(savedLexer_);
    parser_->SetProgram(savedProgram_);
    parser_->GetContext().SetProgram(savedProgram_);
    parser_->GetProgram()->Binder()->ResetTopScope(savedTopScope_);
}

// Keep the fragment text in the arena. Identifiers can refer to it after the lexer is gone.
class Parser::Fragment final {
public:
    Fragment(Parser *parser, std::string_view source)
        : parser_(parser),
          saved_(parser->Lexer()),
          lexer_(&parser->GetContext(), util::UString(source, parser->Allocator()).View().Utf8(),
                 parser->DiagnosticEngine())
    {
        parser_->SetLexer(&lexer_);
    }

    NO_COPY_SEMANTIC(Fragment);
    NO_MOVE_SEMANTIC(Fragment);

    ~Fragment()
    {
        parser_->SetLexer(saved_);
    }

private:
    Parser *parser_;
    lexer::Lexer *saved_;
    lexer::Lexer lexer_;
};

ir::TypeNode *Parser::ParseTypeFragment(std::string_view source)
{
    Fragment fragment(this, source);
    Lexer()->NextToken();
    auto options = TypeAnnotationParsingOptions::NO_OPTS;
    return ParseTypeAnnotation(&options);
}

ir::Expression *Parser::ParseExpressionFragment(std::string_view source)
{
    Fragment fragment(this, source);
    Lexer()->NextToken();
    return ParseExpression();
}

ir::MethodDefinition *Parser::ParseMethodFragment(std::string_view source)
{
    Fragment fragment(this, source);
    auto savedCtx = SavedStatusContext<ParserStatus::IN_CLASS_BODY>(&GetContext());
    Lexer()->NextToken(lexer::NextTokenFlags::KEYWORD_TO_IDENT);
    auto *member = ParseClassElement(ArenaVector<ir::AstNode *> {Allocator()->Adapter()}, ir::ModifierFlags::NONE);
    return member != nullptr && member->IsMethodDefinition() ? member->AsMethodDefinition() : nullptr;
}

}  // namespace ark::es2panda::parser
