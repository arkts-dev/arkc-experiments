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
#include "ir/astNodeHelpers.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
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
#include "ir/statements/classDeclaration.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/indexSignature.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/lexer.h"
#include "libarkbase/utils/small_vector.h"
#include "parser.h"
#include "parser/parserStatusContext.h"
#include "program/ImportCache.h"
#include "schemaMetadataGenerated.h"
#include "util/errorRecovery.h"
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
        std::ignore = Lexer()->ScanModuleName();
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
        if (!Lexer()->GetToken().NewLine() && Lexer()->TryEatContextualKeyword(lexer::TokenType::KEYW_WITH)) {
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
    auto *compiled = program->GetImportInfo().Interface();
    if (compiled != nullptr && !Context()->IsCompilationInput(program)) {
        nextDeclaration_ = 0;
        auto &pending = program->InitDeclarations().pending;
        const auto *members = compiled->entry->members();
        pending.reserve(members->size());
        for (uint32_t i = 0; i < members->size(); ++i) {
            auto *entry = members->Get(i);
            pending.emplace(entry->name()->string_view(), CompiledDeclarations::Range {
                entry->start(), entry->end(), entry->subtree_end() == 0 ? 0U : i + 1U,
                entry->exported(), entry->record(), entry->default_export()});
        }
    }
    program->SetAst(ParseGlobalScript(start, statements));
    if (auto *declarations = program->Declarations()) {
        auto *clauses = compiled->entry->clauses();
        if (nextDeclaration_ != compiled->entry->members()->size() ||
            (clauses != nullptr && declarations->requests.size() != clauses->size())) {
            LogError(diagnostic::INVALID_BINARY_METADATA, {program->GetImportInfo().LibraryPath()}, start);
        }
    }

    auto *imports = GetImportPathManager();
    if (program->HasModuleDeclaration() && !program->IsDeclarationModule() &&
        imports->ModuleForFile(program->GetImportInfo().ResolvedSource()) == nullptr &&
        imports->FindModule(program->ModuleName()) != nullptr) {
        LogError(diagnostic::MODULE_OUTSIDE_PROJECT, {program->ModuleName()}, program->Ast()->Start());
    }
    imports->RegisterModule(program);
}

// The producer fixed the names and overloads. Only the module request
// needs the client's path mapping and source/declaration selection.
bool Parser::ParseIndexedRequest()
{
    auto *program = GetProgram();
    auto *declarations = program->Declarations();
    auto kind = Lexer()->GetToken().Type();
    if (declarations == nullptr || (kind != lexer::TokenType::KEYW_EXPORT && kind != lexer::TokenType::KEYW_IMPORT)) {
        return false;
    }
    const auto *clauses = program->GetImportInfo().Interface()->entry->clauses();
    auto &requests = declarations->requests;
    if (clauses == nullptr || requests.size() == clauses->size()) {
        return false;
    }
    auto *clause = clauses->Get(requests.size());
    if (clause->start() != Lexer()->GetToken().Start().index) {
        return false;
    }
    Lexer()->Reset(clause->request());
    Lexer()->NextToken();
    auto *source = ParseModuleRequest();
    if (source == nullptr || !Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON)) {
        LogError(diagnostic::INVALID_BINARY_METADATA, {program->GetImportInfo().LibraryPath()});
        requests.push_back({source, nullptr});
    } else {
        requests.push_back({source, GetImportPathManager()->ResolveImport(program, *source)});
    }
    return true;
}

bool Parser::SkipIndexedDeclaration()
{
    auto *program = GetProgram();
    if (program->Declarations() == nullptr) {
        return false;
    }
    const auto *members = program->GetImportInfo().Interface()->entry->members();
    if (nextDeclaration_ == members->size()) {
        return false;
    }
    auto *entry = members->Get(nextDeclaration_);
    if (entry->start() != Lexer()->GetToken().Start().index) {
        return false;
    }
    nextDeclaration_ = entry->subtree_end() == 0 ? nextDeclaration_ + 1 : entry->subtree_end();
    Lexer()->Reset(entry->end());
    Lexer()->NextToken();
    return true;
}

ir::Statement *Parser::ParseIdentKeyword()
{
    if (StartsLiteralClass()) {
        return ParseTypeDeclaration(false);
    }
    const auto token = Lexer()->GetToken();
    ES2PANDA_ASSERT(token.Type() == lexer::TokenType::LITERAL_IDENT);
    switch (token.KeywordType()) {
        case lexer::TokenType::KEYW_STRUCT:
            return StartsNamedDeclaration(lexer::TokenType::KEYW_STRUCT) ? ParseTypeDeclaration(false) : nullptr;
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
        memberName = ExpectIdentifier();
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

    const auto next = PeekToken();
    const bool isAccessor = next.Type() == lexer::TokenType::LITERAL_IDENT || next.IsKeyword();
    if (isAccessor && (memberModifiers & ir::ModifierFlags::ASYNC) != 0) {
        LogError(diagnostic::ASYNC_ACCESSOR);
    }
    return isAccessor;
}

ir::AstNode *Parser::ParseInnerRest(const ArenaVector<ir::AstNode *> &properties, ir::ModifierFlags memberModifiers,
                                    const lexer::SourcePosition &startLoc, bool isDefault)
{
    if (CheckAccessorDeclaration(memberModifiers)) {
        auto *method = ParseClassGetterSetterMethod(properties, memberModifiers, isDefault);
        if (method->Id()->IsErrorPlaceHolder()) {
            return AllocBrokenStatement(method->Range());
        }
        return method;
    }

    auto parseClassMethod = [&memberModifiers, isDefault, this](ir::Identifier *methodName) {
        auto *classMethod = ParseClassMethodDefinition(methodName, memberModifiers, isDefault);
        ES2PANDA_ASSERT(classMethod != nullptr);
        classMethod->SetStart(methodName->Start());
        return classMethod;
    };

    if (InAmbientContext()) {
        if (auto *property = TryParseAmbientSignature(memberModifiers, isDefault); property != nullptr) {
            return property;
        }
    }

    auto const &token = Lexer()->GetToken();
    auto const next = Lexer()->Lookahead();
    ir::Identifier *memberName;
    if (token.Type() == lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        memberName = ParseBracketedMemberName();
        if (memberName->IsErrorPlaceHolder()) {
            return AllocBrokenStatement(memberName->Range());
        }
    } else if (token.Type() == lexer::TokenType::LITERAL_IDENT ||
               (token.IsKeyword() && (next == lexer::LEX_CHAR_COLON ||
                                      (next == lexer::LEX_CHAR_LEFT_PAREN && token.Type() != lexer::TokenType::KEYW_NEW)))) {
        memberName = ExpectIdentifier();
    } else if (token.Type() == lexer::TokenType::KEYW_NEW ||
               token.Type() == lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
        const bool construct = Lexer()->TryEatTokenType(lexer::TokenType::KEYW_NEW);
        LogError(diagnostic::UNSUPPORTED_OBJECT_TYPE_SIGNATURE, {construct ? "Constructor" : "Call"});
        parseClassMethod(AllocBrokenExpression(token.Loc()));
        return AllocBrokenStatement(Lexer()->GetToken().Loc());
    } else {
        LogUnexpectedToken(token);
        auto range = token.Loc();
        Lexer()->NextToken();
        return AllocBrokenStatement(range);
    }
    if (memberName->IsErrorPlaceHolder() && Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_COLON &&
        Lexer()->GetToken().Type() != lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS) {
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

ir::Statement *Parser::ParseModifiedClass(bool allowStatic, ir::ClassDefinitionModifiers modifiers)
{
    auto flags = ParseClassModifiers();
    if (allowStatic && (flags & ir::ModifierFlags::STATIC) == 0U) {
        modifiers |= ir::ClassDefinitionModifiers::INNER;
    }

    if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_CLASS) {
        return ParseClassDeclaration(modifiers, flags);
    }

    if (StartsNamedDeclaration(lexer::TokenType::KEYW_STRUCT)) {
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
            return ParseModifiedClass(allowStatic, modifiers);
        case lexer::TokenType::KEYW_ENUM:
            return ParseEnumDeclaration();
        case lexer::TokenType::KEYW_INTERFACE:
            return ParseInterfaceDeclaration(false);
        case lexer::TokenType::KEYW_CLASS:
            return ParseClassDeclaration(modifiers);
        case lexer::TokenType::KEYW_STRUCT:
            return ParseStructDeclaration(modifiers);
        case lexer::TokenType::LITERAL_IDENT:
            if (StartsLiteralClass()) {
                return ParseModifiedClass(allowStatic, modifiers);
            }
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

bool Parser::IsTypeAliasName()
{
    const auto &name = Lexer()->GetToken();
    if (name.Type() == lexer::TokenType::LITERAL_IDENT) {
        if (!name.NewLine()) {
            return true;
        }
        const auto after = PeekToken().Type();
        return after == lexer::TokenType::PUNCTUATOR_SUBSTITUTION || after == lexer::TokenType::PUNCTUATOR_LESS_THAN;
    }
    // Recover at the alias name so a reserved word gets just the identifier diagnostic.
    return name.IsKeyword() && PeekToken().Type() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION;
}

ir::TSTypeAliasDeclaration *Parser::ParseTypeAliasDeclaration()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_TYPE);

    const auto start = Lexer()->Save();
    lexer::SourcePosition typeStart = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // eat type keyword

    if (!IsTypeAliasName()) {
        Lexer()->Rewind(start);
        return nullptr;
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

    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_NEW)) {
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
    if (!param->IsParameterExpression() || !param->AsParameterExpression()->IsRestParameter()) {
        return;
    }
    using TT = lexer::TokenType;
    const auto kind = Lexer()->GetToken().Type();
    if (kind == TT::PUNCTUATOR_RIGHT_PARENTHESIS) {
        return;
    }
    LogError(diagnostic::REST_ELEMENT_NOT_LAST);
    // ParseList owns the comma and the rest of the signature.
    if (kind == TT::PUNCTUATOR_COMMA) {
        return;
    }
    if (PeekToken().Type() == TT::PUNCTUATOR_RIGHT_PARENTHESIS) {
        Lexer()->NextToken();
    } else {
        Lexer()->GetToken().SetTokenType(TT::PUNCTUATOR_RIGHT_PARENTHESIS);
    }
}

bool Parser::StartsTypeArguments(TypeAnnotationParsingOptions options)
{
    using TT = lexer::TokenType;
    if (Lexer()->GetToken().Type() == TT::PUNCTUATOR_LEFT_SHIFT) {
        Lexer()->BackwardToken(TT::PUNCTUATOR_LESS_THAN, 1);
        return true;
    }
    // In a type alias or a heritage clause '<' cannot start a comparison.
    constexpr auto typeOnly =
        TypeAnnotationParsingOptions::TYPE_ALIAS_CONTEXT | TypeAnnotationParsingOptions::HERITAGE_CLAUSE;
    return Lexer()->GetToken().Type() == TT::PUNCTUATOR_LESS_THAN &&
           ((options & typeOnly) != 0 || Lexer()->HasMatchingGreaterThan());
}

ir::TypeReference *Parser::ParseTypeName(TypeAnnotationParsingOptions *options)
{
    auto start = Lexer()->GetToken().Start();
    auto component = [this](const char *kind) {
        if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPECTED_NAME, {kind});
            return AllocBrokenExpression(Lexer()->GetToken().Loc());
        }
        auto *id = AllocNode<ir::Identifier>(Lexer()->GetToken().Ident(), Allocator());
        ES2PANDA_ASSERT(id != nullptr);
        id->SetRange(Lexer()->GetToken().Loc());
        Lexer()->NextToken();
        return id;
    };
    SmallVector<ir::Identifier *, 4U> qualifiers;
    auto *target = component("type");
    while (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_PERIOD)) {
        qualifiers.push_back(target);
        target = component("qualified");
    }

    ir::TSTypeParameterInstantiation *typeParamInst = nullptr;
    if (StartsTypeArguments(*options)) {
        auto argumentOptions = *options | TypeAnnotationParsingOptions::ALLOW_WILDCARD;
        typeParamInst = ParseTypeParameterInstantiation(&argumentOptions);
        // A malformed argument list is not an omitted argument list.
        if (typeParamInst == nullptr && (*options & TypeAnnotationParsingOptions::REPORT_ERROR) != 0) {
            target = AllocBrokenExpression(start);
            qualifiers.clear();
        }
    }

    auto *reference =
        AllocNode<ir::TypeReference>(target, typeParamInst, Allocator(), ir::TypeReference::QualifierList(qualifiers));
    ES2PANDA_ASSERT(reference != nullptr);
    reference->SetRange({start, typeParamInst == nullptr ? target->End() : typeParamInst->End()});
    return reference;
}

ir::TypeNode *Parser::ParseTypeReference(TypeAnnotationParsingOptions *options)
{
    auto *reference = ParseTypeName(options);
    // Arguments apply to the complete name. Consume an invalid suffix for
    // recovery without binding it as a new lexical name.
    while (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_PERIOD)) {
        auto suffix = Lexer()->GetToken().Start();
        std::ignore = ParseTypeName(options);
        LogError(diagnostic::INVALID_TYPE_REFERENCE, {}, suffix);
    }
    if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_IS && !Lexer()->GetToken().NewLine()) {
        auto isPos = Lexer()->GetToken().Start();
        Lexer()->NextToken();
        Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT);
        LogError(diagnostic::UNSUPPORTED_TYPE_PREDICATE, {}, isPos);
        return AllocBrokenType({reference->Start(), Lexer()->GetToken().End()});
    }
    return reference;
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

bool Parser::IsSelectiveExport()
{
    ES2PANDA_ASSERT(Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
    auto savePos = Lexer()->Save();
    Lexer()->NextToken();
    auto isSelectiveExport = Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT) &&
                             (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_COMMA ||
                              Lexer()->GetToken().Type() == lexer::TokenType::KEYW_AS ||
                              Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE);
    Lexer()->Rewind(savePos);
    return isSelectiveExport;
}

static void SetSpecifierRange(ir::AstNode *spec, const lexer::SourceRange &range,
                              const std::optional<lexer::SourcePosition> &typeStart)
{
    if (typeStart) {
        spec->AddModifiers(ir::ModifierFlags::TYPE_ONLY);
    }
    spec->SetRange({typeStart.value_or(range.start), range.end});
}

ir::ExportNamedDeclaration *Parser::CreateExportNamedDeclaration(const ExportSpecifiers &specs,
                                                                 const ir::ModifierFlags &modifiers,
                                                                 const lexer::SourcePosition &startLoc)
{
    ArenaVector<ir::ExportSpecifier *> exports(Allocator()->Adapter());
    exports.reserve(specs.size());
    size_t defaults = 0;
    for (const auto &item : specs) {
        if (auto *def = std::get_if<DefaultExport>(&item)) {
            ++defaults;
            exports.push_back(def->spec);
        } else {
            const auto &[name, alias, typeStart] = std::get<ExportName>(item);
            auto *spec = AllocNode<ir::ExportSpecifier>(name, alias);
            SetSpecifierRange(spec, {name->Start(), spec->Exported()->End()}, typeStart);
            exports.push_back(spec);
        }
    }
    if (defaults > 1 || ((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U && specs.size() > 1)) {
        LogError(diagnostic::MULTIPLE_DEFAULT_EXPORT_SPECIFIERS, {}, startLoc);
    }
    auto endLoc = exports.empty() ? startLoc : exports.back()->End();
    auto result = AllocNode<ir::ExportNamedDeclaration>(std::move(exports));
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

    // A default expression can start with an object literal.
    if ((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U &&
        Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE && !IsSelectiveExport()) {
        return ParseSingleExport(modifiers);
    }

    ArenaVector<ir::AstNode *> specifiers(Allocator()->Adapter());

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
        ParseNamespaceSpecifier(&specifiers, true);
        // export * as xxx from yyy, the xxx should have export flag to pass the following check.
        specifiers[0]->AddModifiers(ir::ModifierFlags::EXPORT);
    } else if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        const bool typeOnly = (modifiers & ir::ModifierFlags::TYPE_ONLY) != 0U;
        auto specs = ParseExportNamedSpecifiers(typeOnly, startLoc);

        if (Lexer()->GetToken().KeywordType() != lexer::TokenType::KEYW_FROM) {
            return CreateExportNamedDeclaration(specs, modifiers, startLoc);
        }
        specifiers.reserve(specs.size());
        for (const auto &item : specs) {
            if (auto *def = std::get_if<DefaultExport>(&item)) {
                LogError(diagnostic::TOKEN_MISMATCH, {"identifier", "default"}, def->keyword);
                continue;
            }
            const auto &[name, alias, typeStart] = std::get<ExportName>(item);
            auto *spec = AllocNode<ir::ImportSpecifier>(name, alias);
            SetSpecifierRange(spec, {name->Start(), spec->Local()->End()}, typeStart);
            specifiers.push_back(spec);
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
    auto *source = ParseImportRequest(std::move(specifiers), startLoc, ir::ImportKinds::ALL);
    auto *reExport = AllocNode<ir::ReExportDeclaration>(source);
    reExport->AddModifiers(modifiers);
    reExport->SetRange(source->Range());
    return reExport;
}

ir::AstNode *Parser::ParseModuleRequest()
{
    const auto &token = Lexer()->GetToken();
    if (token.Type() == lexer::TokenType::LITERAL_STRING) {
        return ParseStringLiteral();
    }
    if (token.Type() != lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::EXPECTED_MODULE_REQUEST);
        return nullptr;
    }

    auto range = token.Loc();
    auto name = Lexer()->ScanModuleName(&range.end);
    if (name.empty()) {
        return nullptr;
    }
    if (!token.NewLine() && token.Type() == lexer::TokenType::PUNCTUATOR_DIVIDE) {
        LogError(diagnostic::UNQUOTED_IMPORT_PATH);
        return nullptr;
    }
    auto *request = AllocNode<ir::ModuleName>(util::UString(name, Allocator()).View());
    request->SetRange(range);
    return request;
}

ir::ImportDeclaration *Parser::ParseImportRequest(ArenaVector<ir::AstNode *> &&specifiers, lexer::SourcePosition start,
                                                  ir::ImportKinds kind)
{
    const bool hasRequest =
        kind == ir::ImportKinds::MODULE || Lexer()->TryEatContextualKeyword(lexer::TokenType::KEYW_FROM);
    if (!hasRequest) {
        LogError(diagnostic::EXPECTED_TOKEN, {"from"});
    }
    auto loc = Lexer()->GetToken().Loc();
    auto *source = hasRequest ? ParseModuleRequest() : nullptr;
    if (source == nullptr) {
        auto *error = AllocNode<ir::StringLiteral>(ERROR_LITERAL);
        error->SetRange(loc);
        auto *decl = AllocNode<ir::ImportDeclaration>(error, nullptr, std::move(specifiers), kind);
        decl->SetRange({start, loc.end});
        SkipInvalidImport();
        return decl;
    }

    auto *importDeclaration = BuildImportDeclaration(kind, std::move(specifiers), source, GetProgram());
    ES2PANDA_ASSERT(importDeclaration != nullptr);
    importDeclaration->SetRange({start, source->End()});
    const auto &token = Lexer()->GetToken();
    if (!token.NewLine() && token.Type() == lexer::TokenType::LITERAL_IDENT && token.Ident().Is("assert") &&
        Lexer()->Lookahead() == lexer::LEX_CHAR_LEFT_BRACE) {
        LogError(diagnostic::UNSUPPORTED_IMPORT_ASSERTION);
        SkipInvalidImport();
        return importDeclaration;
    }
    if (kind == ir::ImportKinds::MODULE && !token.NewLine() && token.Type() == lexer::TokenType::KEYW_AS) {
        LogUnexpectedToken(Lexer()->GetToken());
        SkipInvalidImport();
        return importDeclaration;
    }
    ConsumeSemicolon(importDeclaration);
    return importDeclaration;
}

ir::ImportDeclaration *Parser::BuildImportDeclaration(ir::ImportKinds importKind,
                                                      ArenaVector<ir::AstNode *> &&specifiers,
                                                      ir::AstNode *source, parser::Program *program)
{
    auto *target = GetImportPathManager()->ResolveImport(program, *source);
    return AllocNode<ir::ImportDeclaration>(source, target, std::move(specifiers), importKind);
}

bool Parser::IsImportTypeModifier()
{
    using TT = lexer::TokenType;
    if (Lexer()->GetToken().KeywordType() != TT::KEYW_TYPE) {
        return false;
    }

    auto next = PeekToken();
    if (next.KeywordType() != TT::KEYW_FROM) {
        return next.Type() == TT::LITERAL_IDENT || next.Type() == TT::PUNCTUATOR_MULTIPLY ||
               next.Type() == TT::PUNCTUATOR_LEFT_BRACE;
    }

    // 'import type from M' binds type. To bind from instead, it must be
    // followed by a comma or a second from introducing the request.
    auto after = PeekToken(2);
    if (after.KeywordType() != TT::KEYW_FROM) {
        return after.Type() == TT::PUNCTUATOR_COMMA;
    }
    auto request = PeekToken(3);
    return request.Type() == TT::LITERAL_IDENT || request.Type() == TT::LITERAL_STRING;
}

ir::ImportDeclaration *Parser::ParseImportClause()
{
    auto start = Lexer()->GetToken().Start();
    Lexer()->NextToken();  // import
    ArenaVector<ir::AstNode *> specifiers(Allocator()->Adapter());
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_MODULE)) {
        return ParseImportRequest(std::move(specifiers), start, ir::ImportKinds::MODULE);
    }
    auto kind = ir::ImportKinds::ALL;
    if (IsImportTypeModifier()) {
        Lexer()->NextToken();
        kind = ir::ImportKinds::TYPES;
    }
    ParseImportSpecifiers(&specifiers, kind);
    return specifiers.empty() ? nullptr : ParseImportRequest(std::move(specifiers), start, kind);
}

void Parser::ParseImportDeclarations(ArenaVector<ir::Statement *> &statements)
{
    while (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_IMPORT) {
        if (ParseIndexedRequest()) {
            continue;
        }
        if (auto *import = ParseImportClause()) {
            statements.push_back(import);
        }
    }
}

ir::ExportNamedDeclaration *Parser::ParseSingleExport(ir::ModifierFlags modifiers)
{
    auto token = Lexer()->GetToken();
    if (token.KeywordType() == lexer::TokenType::KEYW_AS) {
        LogError(diagnostic::UNSUPPORTED_EXPORT_AS_NAMESPACE, {}, token.Start());
        return nullptr;
    }

    ir::ExportSpecifier *spec = nullptr;
    if ((modifiers & ir::ModifierFlags::DEFAULT_EXPORT) != 0U) {
        auto *value = ParseExpression();
        // A bare identifier forwards a binding. A call, selector or grouped
        // expression evaluates a value even if it starts with that identifier.
        if (token.Type() == lexer::TokenType::LITERAL_IDENT && value->IsIdentifier()) {
            spec = AllocNode<ir::ExportSpecifier>(value->AsIdentifier());
        } else {
            spec = AllocNode<ir::ExportSpecifier>(value);
        }
        spec->SetRange(value->Range());
    } else {
        if (token.Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPORT_OF_NON_DECLARATION, {}, token.Start());
            return nullptr;
        }
        auto *local = ParseModuleBinding(token);
        Lexer()->NextToken();
        spec = AllocNode<ir::ExportSpecifier>(local);
        spec->SetRange(local->Range());
    }
    spec->AddModifiers(modifiers);
    ArenaVector<ir::ExportSpecifier *> exports(Allocator()->Adapter());
    exports.push_back(spec);
    auto *result = AllocNode<ir::ExportNamedDeclaration>(std::move(exports));
    result->SetRange(spec->Range());
    result->AddModifiers(modifiers);
    ConsumeSemicolon(result);
    return result;
}

bool Parser::ParseDefaultExportAlias(ExportSpecifiers &result, std::optional<lexer::SourcePosition> typeStart)
{
    auto start = Lexer()->GetToken().Loc();
    Lexer()->NextToken();
    auto *imported = AllocNode<ir::Identifier>(compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, Allocator());
    imported->SetRange(start);
    ir::Identifier *alias = nullptr;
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
        alias = ParseModuleBinding(Lexer()->GetToken());
        Lexer()->NextToken();
    } else if (Lexer()->GetToken().Type() == lexer::TokenType::LITERAL_IDENT) {
        LogError(diagnostic::EXPECTED_AS);
        Lexer()->NextToken();
        return false;
    }
    result.emplace_back(ExportName {imported, alias, typeStart});
    return true;
}

bool Parser::ParseExportSpecifier(ExportSpecifiers &result, std::optional<lexer::SourcePosition> typeStart)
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
        if (Lexer()->GetToken().Type() != lexer::TokenType::KEYW_DEFAULT) {
            LogError(diagnostic::EXPECTED_TOKEN, {"default"});
            Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT);
            return false;
        }
        auto *spec = AllocNode<ir::ExportSpecifier>(expression);
        SetSpecifierRange(spec, {expression->Start(), Lexer()->GetToken().End()}, typeStart);
        result.emplace_back(DefaultExport {spec, Lexer()->GetToken().Start()});
        Lexer()->NextToken();
        return true;
    }

    auto *name = ExpectIdentifier();
    ir::Identifier *alias = nullptr;
    if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS)) {
        if ((GetContext().Status() & ParserStatus::IN_NAMESPACE) != 0) {
            LogError(diagnostic::NAMESPACE_EXPORT_ALIAS);
            return Lexer()->TryEatTokenType(lexer::TokenType::LITERAL_IDENT) ||
                   Lexer()->TryEatTokenType(lexer::TokenType::KEYW_DEFAULT);
        }
        if (Lexer()->GetToken().Type() == lexer::TokenType::KEYW_DEFAULT) {
            auto *spec = AllocNode<ir::ExportSpecifier>(name);
            spec->AddModifiers(ir::ModifierFlags::DEFAULT_EXPORT);
            SetSpecifierRange(spec, {name->Start(), Lexer()->GetToken().End()}, typeStart);
            result.emplace_back(DefaultExport {spec, Lexer()->GetToken().Start()});
            Lexer()->NextToken();
            return true;
        }
        if (Lexer()->GetToken().Type() != lexer::TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPECTED_IDENTIFIER);
            return false;
        }
        alias = ParseModuleBinding(Lexer()->GetToken());
        Lexer()->NextToken();
    }
    result.emplace_back(ExportName {name, alias, typeStart});
    return true;
}

std::optional<lexer::SourcePosition> Parser::ParseSpecifierModifier(bool typeOnly)
{
    using TT = lexer::TokenType;
    if (Lexer()->GetToken().KeywordType() != TT::KEYW_TYPE) {
        return std::nullopt;
    }
    // '{ type }' and '{ type as T }' select a declaration called type.
    auto next = PeekToken().Type();
    if (next != TT::LITERAL_IDENT && next != TT::KEYW_DEFAULT) {
        return std::nullopt;
    }
    if (typeOnly) {
        LogError(diagnostic::REDUNDANT_TYPE_KEYWORD);
    }
    auto start = Lexer()->GetToken().Start();
    Lexer()->NextToken();
    return start;
}

void Parser::ParseNamedImportSpecifiers(ArenaVector<ir::AstNode *> *specifiers, ir::ImportKinds kind)
{
    auto const start = Lexer()->GetToken().Start();
    auto const count = specifiers->size();
    Lexer()->NextToken();  // eat '{'
    lexer::SourcePosition end;
    const bool valid = ParseList(
        lexer::TokenType::PUNCTUATOR_RIGHT_BRACE,
        [this, specifiers, kind]() {
            auto typeStart = ParseSpecifierModifier(kind == ir::ImportKinds::TYPES);
            auto token = Lexer()->GetToken();
            if (token.Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
                LogError(diagnostic::ASTERISK_IN_NAMED_IMPORT_OR_EXPORT);
                Lexer()->NextToken();
                if (Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS)) {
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
            auto *local = ParseModuleBinding(alias ? Lexer()->GetToken() : token);
            if (alias) {
                Lexer()->NextToken();
            }
            if (isDefault) {
                auto *specifier = AllocNode<ir::ImportDefaultSpecifier>(local);
                SetSpecifierRange(specifier, {token.Start(), local->End()}, typeStart);
                specifiers->push_back(specifier);
                return true;
            }
            auto *imported = local;
            if (alias) {
                imported = AllocNode<ir::Identifier>(token.Ident(), Allocator());
                imported->SetRange(token.Loc());
            }
            auto *specifier = AllocNode<ir::ImportSpecifier>(imported, alias ? local : nullptr);
            SetSpecifierRange(specifier, {imported->Start(), local->End()}, typeStart);
            specifiers->push_back(specifier);
            return true;
        },
        &end);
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

ExportSpecifiers Parser::ParseExportNamedSpecifiers(bool typeOnly, const lexer::SourcePosition &start)
{
    if (!Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_LEFT_BRACE)) {
        LogExpectedToken(lexer::TokenType::PUNCTUATOR_LEFT_BRACE);
        Lexer()->NextToken();
    }

    ExportSpecifiers result;

    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_RIGHT_BRACE) {
        LogError(diagnostic::EMPTY_EXPORT_SPECIFIER_LIST, {}, start);
    }
    ParseList(lexer::TokenType::PUNCTUATOR_RIGHT_BRACE, [this, &result, typeOnly]() {
        auto typeStart = ParseSpecifierModifier(typeOnly);
        if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_MULTIPLY) {
            LogError(diagnostic::ASTERISK_IN_NAMED_IMPORT_OR_EXPORT);
        }

        if (Lexer()->GetToken().KeywordType() == lexer::TokenType::KEYW_DEFAULT) {
            return ParseDefaultExportAlias(result, typeStart);
        }
        return ParseExportSpecifier(result, typeStart);
    });
    return result;
}

void Parser::ParseNamespaceSpecifier(ArenaVector<ir::AstNode *> *specifiers, bool isReExport)
{
    auto const start = Lexer()->GetToken().Start();
    auto end = Lexer()->GetToken().End();
    Lexer()->NextToken();  // eat '*'

    auto const &token = Lexer()->GetToken();
    const bool bare = token.KeywordType() == lexer::TokenType::KEYW_FROM ||
                      token.Type() == lexer::TokenType::PUNCTUATOR_COMMA;
    ir::Identifier *local = nullptr;
    if (bare) {
        if (!isReExport) {
            LogError(diagnostic::EXPECTED_TOKEN, {"as"});
        }
    } else {
        // The lexer already diagnosed an escaped keyword.
        if (token.Type() == lexer::TokenType::LITERAL_IDENT && token.Ident().Is("as")) {
            Lexer()->NextToken();
        } else if (!Lexer()->TryEatTokenType(lexer::TokenType::KEYW_AS)) {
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
        local = ParseModuleBinding(Lexer()->GetToken());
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
        ParseNamespaceSpecifier(specifiers);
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

    auto *local = ParseModuleBinding(Lexer()->GetToken());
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
            ParseNamespaceSpecifier(specifiers);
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
    const auto range = Lexer()->GetToken().Loc();
    const auto thisLoc = range.start;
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

    auto *ident = AllocNode<ir::Identifier>(varbinder::Binder::MANDATORY_PARAM_THIS, Allocator());
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetRange(range);
    auto *param =
        AllocNode<ir::ParameterExpression>(ident, typeAnnotation, ir::ParameterExpression::Kind::REQUIRED, Allocator());
    ES2PANDA_ASSERT(param != nullptr);
    return param;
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
            if (Lexer()->Lookahead() != lexer::LEX_CHAR_COLON) {
                LogError(diagnostic::PARAMETER_PROPERTY);
                Lexer()->NextToken();
            }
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

    const auto start = Lexer()->GetToken().Start();
    const bool rest = Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD);
    const auto &token = Lexer()->GetToken();
    ir::Identifier *name = nullptr;
    if (!rest && token.Type() != lexer::TokenType::LITERAL_IDENT && !token.IsKeyword() &&
        token.Type() != lexer::TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET) {
        LogError(diagnostic::EXPECTED_IDENTIFIER);
        name = AllocBrokenExpression(token.Loc());
    } else {
        name = ExpectIdentifier();
    }
    ES2PANDA_ASSERT(name != nullptr);
    const bool optional = Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_QUESTION_MARK;
    if (optional) {
        if (rest) {
            LogError(diagnostic::OPTIONAL_OR_DEFAULTED_REST_PARAMETER);
        }
        Lexer()->NextToken();
    }

    ir::TypeNode *annotation = nullptr;
    const bool isArrow = (GetContext().Status() & ParserStatus::ARROW_FUNCTION) != 0;

    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON)) {
        TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
        annotation = ParseTypeAnnotation(&options);
        ES2PANDA_ASSERT(annotation != nullptr);
        if (annotation->IsBrokenTypeNode()) {
            // Recover at the next parameter instead of treating a type literal as the body.
            SkipInvalidType();
        }
    } else if (!isArrow || optional) {
        LogError(diagnostic::MISSING_PARAMETER_TYPE);
        annotation = AllocBrokenType(Lexer()->GetToken().Loc());
    }

    ir::Expression *initializer = nullptr;
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION)) {
        if (rest) {
            LogError(diagnostic::OPTIONAL_OR_DEFAULTED_REST_PARAMETER);
        }
        if (optional) {
            LogError(diagnostic::OPTIONAL_PARAMETER_WITH_INITIALIZER, {}, start);
        }
        initializer = ParseParameterInitializer();
        if (rest) {
            return AllocBrokenExpression(Lexer()->GetToken().Loc());
        }
        if (annotation == nullptr) {
            LogError(diagnostic::MISSING_PARAMETER_TYPE, {}, start);
        }
    }

    using Kind = ir::ParameterExpression::Kind;
    auto kind = optional || initializer != nullptr ? Kind::OPTIONAL : Kind::REQUIRED;
    auto *param =
        AllocNode<ir::ParameterExpression>(name, annotation, rest ? Kind::REST : kind, Allocator(), initializer);
    ES2PANDA_ASSERT(param != nullptr);
    param->SetStart(start);
    return param;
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

    return init;
}

ir::VariableDeclarator *Parser::ParseVariableDeclarator(VariableParsingFlags flags)
{
    const auto start = Lexer()->GetToken().Start();
    auto *binding = ParseVariableDeclaratorKey(flags);
    if (binding == nullptr) {
        return nullptr;
    }
    ir::TypeNode *type = nullptr;
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_COLON)) {
        TypeAnnotationParsingOptions options = TypeAnnotationParsingOptions::REPORT_ERROR;
        type = ParseTypeAnnotation(&options);
    } else if (InAmbientContext() && binding->IsIdentifier() && !binding->IsBrokenExpression()) {
        LogError(diagnostic::MISSING_TYPE_ANNOTATION, {binding->AsIdentifier()->Name()}, binding->Start());
    }
    if (binding->IsDestructuring() && InAmbientContext()) {
        LogError(diagnostic::AMBIENT_DESTRUCTURING, {}, start);
        if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION)) {
            ParseExpression();
        }
        return nullptr;
    }

    ir::Expression *initializer = nullptr;
    auto end = type != nullptr ? type->End() : binding->End();
    if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SUBSTITUTION)) {
        initializer = ParseExpression();
        end = initializer->End();
        if (InAmbientContext() && !binding->IsBrokenExpression()) {
            auto name = binding->AsIdentifier()->Name();
            if (name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                name = util::StringView("default");
            }
            LogError(diagnostic::AMBIENT_INITIALIZER, {name}, initializer->Start());
        }
    } else {
        CheckVariableWithoutInitializer(binding, type, flags);
    }

    auto *declarator = AllocNode<ir::VariableDeclarator>(binding, initializer, type);
    declarator->SetRange({start, end});
    return declarator;
}

void Parser::CheckVariableWithoutInitializer(const ir::Expression *init, const ir::TypeNode *type,
                                             VariableParsingFlags flags)
{
    const auto startLoc = init->Start();
    bool const iterationBinding = (flags & VariableParsingFlags::IN_FOR) != 0U && Lexer()->GetToken().IsForInOf();
    if (init->IsDestructuring()) {
        LogError(diagnostic::MISSING_DESTRUCTURING_INITIALIZER, {}, startLoc);
    } else if (!init->IsBrokenExpression() && !InAmbientContext() && !iterationBinding) {
        bool const hasType = type != nullptr;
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
}

ir::Expression *Parser::ParseCatchParam()
{
    if (Lexer()->GetToken().Type() == lexer::TokenType::PUNCTUATOR_LEFT_BRACE) {
        ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS, false);
        return nullptr;
    }
    ExpectToken(lexer::TokenType::PUNCTUATOR_LEFT_PARENTHESIS);
    ir::Identifier *param = nullptr;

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

    auto start = Lexer()->GetToken().Start();
    auto *decl = ParseImportClause();
    return isError || decl == nullptr ? AllocBrokenStatement(start) : decl;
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

    if (typeAnno == nullptr || typeAnno->IsBrokenTypeNode() || returnType == nullptr ||
        returnType->IsBrokenTypeNode()) {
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
        auto options = TypeAnnotationParsingOptions::REPORT_ERROR;
        indexType = ParseTypeAnnotation(&options);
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
            case lexer::TokenType::KEYW_OUT: {
                // In <out>, <out extends T> and <out = T> the name is out.
                auto next = PeekToken().Type();
                if (next != lexer::TokenType::LITERAL_IDENT && next != lexer::TokenType::PUNCTUATOR_AT) {
                    return ir::ModifierFlags::NONE;
                }
                [[fallthrough]];
            }
            case lexer::TokenType::KEYW_IN:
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
    auto *paramIdent = ExpectIdentifier();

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
    return ExpectIdentifier();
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
    }

    ir::Identifier *funcIdentNode = nullptr;

    const auto &name = Lexer()->GetToken();
    if (name.Type() == lexer::TokenType::LITERAL_IDENT || (!canBeAnonymous && (name.IsKeyword() || name.IsLiteral()))) {
        funcIdentNode = ExpectIdentifier();
    } else if (!canBeAnonymous) {
        LogError(diagnostic::EXPECTED_IDENTIFIER);
        funcIdentNode = AllocBrokenExpression(Lexer()->GetToken().Loc());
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
        } else if (setterParam->IsRestParameter()) {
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

// Parse a new declaration tree against the original file and position table.
// The active source parser and its binder scope are independent of this unit.
class Parser::DeclarationParser final {
public:
    DeclarationParser(Parser *parser, Program *program, ParserStatus status)
        : parser_(parser), context_(parser->context_), program_(parser->program_), lexer_(parser->lexer_)
    {
        parser->program_ = program;
        parser->context_ = ParserContext(program, status);
        input_ = parser->InitLexer();
    }

    ~DeclarationParser()
    {
        parser_->context_ = context_;
        parser_->program_ = program_;
        parser_->lexer_ = lexer_;
    }

private:
    Parser *parser_;
    ParserContext context_;
    Program *program_;
    lexer::Lexer *lexer_;
    std::unique_ptr<lexer::Lexer> input_;
};

static const ir::Identifier *DeclaredName(const ir::Statement *statement)
{
    if (statement->IsModule() && statement->AsModule()->IsNamespace()) {
        return statement->AsModule()->Ident();
    }
    if (statement->IsTSEnumDeclaration()) {
        return statement->AsTSEnumDeclaration()->Key();
    }
    if (statement->IsAnnotationDeclaration()) {
        return statement->AsAnnotationDeclaration()->GetBaseName();
    }
    if (statement->IsClassDeclaration()) {
        return statement->AsClassDeclaration()->Definition()->Ident();
    }
    if (statement->IsTSInterfaceDeclaration()) {
        return statement->AsTSInterfaceDeclaration()->Id();
    }
    if (statement->IsTSTypeAliasDeclaration()) {
        return statement->AsTSTypeAliasDeclaration()->Id();
    }
    if (statement->IsFunctionDeclaration()) {
        return statement->AsFunctionDeclaration()->Function()->Id();
    }
    if (statement->IsVariableDeclaration()) {
        auto const &items = statement->AsVariableDeclaration()->Declarators();
        if (items.size() == 1 && items.front()->Id()->IsIdentifier()) {
            return items.front()->Id()->AsIdentifier();
        }
    }
    return nullptr;
}

ir::Module *Parser::ParseDeclarationUnit(Program *program, std::string_view name, bool inNamespace)
{
    auto &pending = program->Declarations()->pending;
    auto [first, end] = pending.equal_range(name);
    if (first == end) {
        return nullptr;
    }
    std::vector<CompiledDeclarations::Range> ranges;
    for (auto it = first; it != end; ++it) {
        ranges.push_back(it->second);
    }
    pending.erase(first, end);
    std::sort(ranges.begin(), ranges.end(), [](const auto &a, const auto &b) { return a.start < b.start; });
    DeclarationParser parse(this, program, inNamespace ? ParserStatus::IN_NAMESPACE : ParserStatus::NO_OPTS);
    auto local = inNamespace ? name.substr(name.rfind('.') + 1U) : name;
    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    const auto *members = program->GetImportInfo().Interface()->entry->members();
    for (const auto &range : ranges) {
        nextDeclaration_ = range.firstChild == 0 ? members->size() : range.firstChild;
        Lexer()->Reset(range.start);
        Lexer()->NextToken();
        while (Lexer()->GetToken().Start().index < range.end && Lexer()->GetToken().Type() != lexer::TokenType::EOS) {
            util::ErrorRecursionGuard guard(Lexer());
            if (Lexer()->TryEatTokenType(lexer::TokenType::PUNCTUATOR_SEMI_COLON)) {
                continue;
            }
            auto *statement = ParseTopLevelStatement();
            auto *id = statement == nullptr ? nullptr : DeclaredName(statement);
            if (id == nullptr || id->Name().Utf8() != local || ir::IsExported(statement) != range.exported ||
                ir::IsDefaultExported(statement) != range.defaultExport ||
                statement->IsModule() != (range.firstChild != 0) ||
                (statement->IsModule() || statement->IsClassDeclaration() || statement->IsTSInterfaceDeclaration() ||
                 statement->IsTSEnumDeclaration() || statement->IsAnnotationDeclaration()) != range.record ||
                statement->End().index > range.end) {
                LogError(diagnostic::INVALID_BINARY_METADATA, {program->GetImportInfo().LibraryPath()});
                return nullptr;
            }
            statements.emplace_back(statement);
        }
        if (range.firstChild != 0 && nextDeclaration_ != members->Get(range.firstChild - 1U)->subtree_end()) {
            LogError(diagnostic::INVALID_BINARY_METADATA, {program->GetImportInfo().LibraryPath()});
            return nullptr;
        }
    }
    if (statements.empty()) {
        LogError(diagnostic::INVALID_BINARY_METADATA, {program->GetImportInfo().LibraryPath()});
        return nullptr;
    }
    auto range = lexer::SourceRange {statements.front()->Start(), statements.back()->End()};
    auto *ident = AllocNode<ir::Identifier>(util::StringView(program->ModuleName()), Allocator());
    auto *unit = AllocNode<ir::Module>(Allocator(), std::move(statements), ident,
                                       ir::ModuleFlag::SCRIPT_CLASS_NAME, program);
    unit->SetRange(range);
    unit->AddModifiers(ir::ModifierFlags::DECLARE);
    program->Declarations()->units.push_back(unit);
    return unit;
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
    Lexer()->NextToken();
    auto *member = ParseClassElement(ArenaVector<ir::AstNode *> {Allocator()->Adapter()}, ir::ModifierFlags::NONE);
    return member != nullptr && member->IsMethodDefinition() ? member->AsMethodDefinition() : nullptr;
}

}  // namespace ark::es2panda::parser
