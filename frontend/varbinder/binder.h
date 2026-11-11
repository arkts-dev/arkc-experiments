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

#ifndef ES2PANDA_VARBINDER_VARBINDER_H
#define ES2PANDA_VARBINDER_VARBINDER_H

#include "lexer/token/sourceLocation.h"
#include "scope.h"

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::ir {
class AstNode;
class BlockStatement;
class CatchClause;
class ClassDefinition;
class Expression;
class ForUpdateStatement;
class Identifier;
class ScriptFunction;
class Statement;
class VariableDeclarator;
class TSFunctionType;
class ThisExpression;
class MemberExpression;
class ClassStaticBlock;
class TSTypeAliasDeclaration;
class ClassProperty;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

#include "varbinder/recordTable.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/expressions/identifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "parser/parser.h"

namespace ark::es2panda::ir {
class ResolvedImportDeclaration;
class ObjectExpression;
class TypeReference;
class MethodDefinition;
class AnnotationUsage;
class StringLiteral;
class ReExportDeclaration;
class TSEnumDeclaration;
class TSQualifiedName;
class ClassElement;
class ImportSpecifier;
class NewClassInstanceExpression;

}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class Binder;

using AliasesByExportedNames = ArenaMap<util::StringView, std::pair<util::StringView, ir::AstNode const *>>;
using ModulesToExportedNamesWithAliases = ArenaMap<util::StringView, AliasesByExportedNames>;

class Binder final {
public:
    NO_COPY_SEMANTIC(Binder);
    NO_MOVE_SEMANTIC(Binder);
    ~Binder() = default;

    void InitTopScope();

    template <typename T, typename... Args>
    T *AddDecl(const lexer::SourcePosition &pos, Args &&...args);

    template <typename T, typename... Args>
    T *AddTsDecl(const lexer::SourcePosition &pos, Args &&...args);

    template <typename T, typename... Args>
    std::tuple<T *, varbinder::Variable *> NewVarDecl(const lexer::SourcePosition &pos, Args &&...args);

    Variable *AddParamDecl(ir::Expression *param, bool throwRedeclaration = true);

    void SetProgram(parser::Program *program) noexcept
    {
        program_ = program;
    }

    [[nodiscard]] parser::Program *Program() noexcept
    {
        return program_;
    }

    [[nodiscard]] const parser::Program *Program() const
    {
        ES2PANDA_ASSERT(program_);
        return program_;
    }

    [[nodiscard]] public_lib::Context *GetContext() const
    {
        ES2PANDA_ASSERT(context_);
        return context_;
    }

    void SetGenStdLib(bool genStdLib) noexcept
    {
        genStdLib_ = genStdLib;
    }

    [[nodiscard]] bool IsGenStdLib() noexcept
    {
        return genStdLib_;
    }

    [[nodiscard]] Scope *GetScope() const noexcept
    {
        return scope_;
    }

    void ResetAllScopes(GlobalScope *topScope, VariableScope *varScope, Scope *scope) noexcept
    {
        topScope_ = topScope;
        varScope_ = varScope;
        scope_ = scope;
    }

    void ResetTopScope(GlobalScope *topScope)
    {
        ES2PANDA_ASSERT(topScope_ == scope_);
        topScope_ = topScope;
        varScope_ = topScope_;
        scope_ = topScope_;
    }

    void SetTopScope(GlobalScope *topScope) noexcept
    {
        topScope_ = topScope;
    }

    [[nodiscard]] GlobalScope *TopScope() const noexcept
    {
        return topScope_;
    }

    [[nodiscard]] VariableScope *VarScope() const noexcept
    {
        return varScope_;
    }

    void CleanScopes()
    {
        topScope_ = nullptr;
        scope_ = nullptr;
        varScope_ = nullptr;
        functionScopes_.clear();
    }

    void ThrowPrivateFieldMismatch(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowRedeclaration(const lexer::SourcePosition &pos, const util::StringView &name, DeclType declType) const;
    void ThrowLocalRedeclaration(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowUnresolvableType(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowTDZ(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowInvalidCapture(const lexer::SourcePosition &pos, const util::StringView &name) const;

    template <typename T>
    friend class LexicalScope;
    friend class TopScopeContext;

    [[nodiscard]] ArenaAllocator *Allocator() const noexcept
    {
        return allocator_;
    }

    // NOTE(mshimenkov): Used during code gen phase and stores function scopes that serves as the primary scope context
    // to be compiled during code gen. The scope determines whether the current compilation target is:
    // 1. A regular function → compiled with function semantics (parameters, return handling)
    // 2. A global block → compiled as module-level code (static properties, top-level statements)
    [[nodiscard]] ArenaVector<FunctionScope *> &FunctionScopes() noexcept
    {
        return functionScopes_;
    }

    LocalVariable *AddMandatoryParam(const std::string_view &name);

    inline static constexpr std::string_view const FUNCTION_ARGUMENTS = "arguments";
    inline static constexpr std::string_view const MANDATORY_PARAM_FUNC = "=f";
    inline static constexpr std::string_view const MANDATORY_PARAM_NEW_TARGET = "=nt";
    inline static constexpr std::string_view const MANDATORY_PARAM_THIS = "=t";

    inline static constexpr std::uint32_t const MANDATORY_PARAM_FUNC_REG = 0U;
    inline static constexpr std::uint32_t const MANDATORY_PARAMS_NUMBER = 3U;

    inline static constexpr std::string_view const LEXICAL_MANDATORY_PARAM_FUNC = "!f";
    inline static constexpr std::string_view const LEXICAL_MANDATORY_PARAM_NEW_TARGET = "!nt";
    inline static constexpr std::string_view const LEXICAL_MANDATORY_PARAM_THIS = "!t";

    inline static constexpr std::string_view const MAIN = "main";
    inline static constexpr std::string_view const STAR_IMPORT = "*";

    void ResolveReferenceDoWhileHelper(ir::AstNode *childNode);
    void ResolveReferenceWhileHelper(ir::AstNode *childNode);
    void ResolveReference(ir::AstNode *childNode);

private:
    template <size_t N>
    using MandatoryParams = std::array<std::string_view, N>;

    static constexpr MandatoryParams<MANDATORY_PARAMS_NUMBER> FUNCTION_MANDATORY_PARAMS = {
        MANDATORY_PARAM_FUNC, MANDATORY_PARAM_NEW_TARGET, MANDATORY_PARAM_THIS};

    static constexpr MandatoryParams<MANDATORY_PARAMS_NUMBER> ARROW_MANDATORY_PARAMS = {
        MANDATORY_PARAM_FUNC, LEXICAL_MANDATORY_PARAM_NEW_TARGET, LEXICAL_MANDATORY_PARAM_THIS};

    static constexpr MandatoryParams<MANDATORY_PARAMS_NUMBER> CTOR_ARROW_MANDATORY_PARAMS = {
        LEXICAL_MANDATORY_PARAM_FUNC, LEXICAL_MANDATORY_PARAM_NEW_TARGET, LEXICAL_MANDATORY_PARAM_THIS};

    void LookUpMandatoryReferences(const FunctionScope *funcScope, bool needLexicalFuncObj);
    template <size_t N>
    void AddMandatoryParams(const MandatoryParams<N> &params);
    void AddMandatoryParams();
    void LookupReference(const util::StringView &name);
    void InstantiateArguments();
    [[nodiscard]] bool InstantiateArgumentsImpl(Scope **scope, Scope *iter, const ir::AstNode *node);
    void InstantiatePrivateContext(const ir::Identifier *ident) const;
    void BuildVarDeclarator(ir::VariableDeclarator *varDecl);
    void BuildVarDeclaratorId(ir::AstNode *childNode);
    void BuildVarDeclaratorIdFromIdentifier(ir::Identifier *ident);
    void BuildForUpdateLoop(ir::ForUpdateStatement *forUpdateStmt);
    void BuildForInOfLoop(varbinder::LoopScope *loopScope, ir::AstNode *left, ir::Expression *right,
                          ir::Statement *body);
    void BuildCatchClause(ir::CatchClause *catchClauseStmt);
    void BuildTypeAliasDeclaration(ir::TSTypeAliasDeclaration *const typeAliasDecl);
    void ResolveReferences(const ir::AstNode *parent);
    void VisitScriptFunctionWithPotentialTypeParams(ir::ScriptFunction *func);
    void VisitScriptFunction(ir::ScriptFunction *func);
    [[nodiscard]] util::StringView BuildFunctionName(util::StringView name, uint32_t idx);

    void AddCompilableFunctionScope(varbinder::FunctionScope *funcScope);

    void InitializeClassBinding(ir::ClassDefinition *classDef);
    void InitializeClassIdent(ir::ClassDefinition *classDef);

private:
    public_lib::Context *context_ {};
    parser::Program *program_ {};
    ArenaAllocator *allocator_ {};
    GlobalScope *topScope_ {};
    Scope *scope_ {};
    VariableScope *varScope_ {};
    ArenaVector<FunctionScope *> functionScopes_;
    bool genStdLib_ {false};

private:
    void BuildSignatureDeclarationBaseParams(ir::AstNode *typeNode);

public:
    explicit Binder(public_lib::Context *context);

    Binder() = delete;

    [[nodiscard]] ResolveBindingOptions BindingOptions() const noexcept
    {
        return ResolveBindingOptions::BINDINGS;
    }

    [[nodiscard]] RecordTable *GetRecordTable() noexcept
    {
        return recordTable_;
    }

    [[nodiscard]] const RecordTable *GetRecordTable() const noexcept
    {
        return recordTable_;
    }

    void SetRecordTable(RecordTable *table) noexcept
    {
        recordTable_ = table;
    }

    bool CheckRecordTablesConsistency(parser::Program *program = nullptr) const;

    void SetGlobalRecordTable(RecordTable *tbl) noexcept
    {
        globalRecordTable_ = tbl;
    }

    [[nodiscard]] RecordTable *GetGlobalRecordTable() noexcept
    {
        return globalRecordTable_;
    }

    [[nodiscard]] const RecordTable *GetGlobalRecordTable() const noexcept
    {
        return globalRecordTable_;
    }

    [[nodiscard]] ArenaMap<parser::Program *, RecordTable *> &GetExternalRecordTable() noexcept
    {
        return externalRecordTable_;
    }

    [[nodiscard]] const ArenaMap<parser::Program *, RecordTable *> &GetExternalRecordTable() const noexcept
    {
        return externalRecordTable_;
    }

    void CleanScopesAndRecordTables(parser::Program *program)
    {
        this->CleanScopes();
        externalRecordTable_.clear();
        globalRecordTable_->CleanUp();
        reExportImports_.erase(program);
    }

    void HandleCustomNodes(ir::AstNode *childNode);

    void IdentifierAnalysis();
    void BuildClassDefinition(ir::ClassDefinition *classDef);
    void BuildObjectExpression(ir::ObjectExpression *obj);
    void BuildTypeReference(ir::TypeReference *typeRef);
    void BuildClassProperty(const ir::ClassProperty *prop);
    void LookupIdentReference(ir::Identifier *ident);
    [[nodiscard]] bool BuildInternalName(ir::ScriptFunction *scriptFunc);
    void AddCompilableFunction(ir::ScriptFunction *func);

    static bool IsSpecialName(const util::StringView &name);
    void LookupTypeReference(ir::Identifier *ident);
    void LookupTypeArgumentReferences(ir::TypeReference *typeRef);
    void BuildInterfaceDeclaration(ir::TSInterfaceDeclaration *decl);
    void BuildMemberExpression(ir::MemberExpression *memberExpr);
    void BuildMethodDefinition(ir::MethodDefinition *methodDef);
    void BuildOverloadDeclaration(ir::OverloadDeclaration *overloadDef);
    void BuildAnnotationDeclaration(ir::AnnotationDeclaration *annoDecl);
    void BuildAnnotationUsage(ir::AnnotationUsage *annoUsage);
    void BuildImportDeclaration(ir::ResolvedImportDeclaration *decl);
    void ValidateReexportDeclaration(ir::ReExportDeclaration *decl);
    void ValidateReexports();
    Variable *ValidateImportSpecifier(const ir::ImportSpecifier *const specifier,
                                      const ir::ResolvedImportDeclaration *const import);
    void BuildNewClassInstanceExpression(ir::NewClassInstanceExpression *classInstance);
    [[nodiscard]] bool DetectNameConflict(const util::StringView localName, Variable *const var,
                                          Variable *const otherVar, ir::Identifier const *local);
    parser::Program *GetExternalProgram(const ir::ResolvedImportDeclaration *import);

    std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> FindImportDeclInReExports(
        const ir::ResolvedImportDeclaration *const import, const util::StringView &imported);
    std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> FindImportDeclInNamedExports(
        const ir::ResolvedImportDeclaration *const import, const util::StringView &imported);
    std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> FindImportDeclInExports(
        const ir::ResolvedImportDeclaration *const import, const util::StringView &imported);
    void AddImportNamespaceSpecifiersToTopBindings(parser::Program *const importedProgram,
                                                   ir::ImportNamespaceSpecifier *namespaceSpecifier,
                                                   const ir::ResolvedImportDeclaration *import);
    util::StringView GetAdjustedImportedName(ir::ImportSpecifier *const importSpecifier,
                                             const ir::ResolvedImportDeclaration *const import);
    bool AddImportSpecifiersToTopBindings(parser::Program *importedProgram, ir::ImportSpecifier *importSpecifier,
                                          const ir::ResolvedImportDeclaration *import);
    void AddImportDefaultSpecifiersToTopBindings(parser::Program *const importedProgram,
                                                 ir::ImportDefaultSpecifier *importDefaultSpecifier,
                                                 const ir::ResolvedImportDeclaration *import);
    void ValidateImportVariable(const ir::AstNode *node, const ir::AstNode *declNode, const util::StringView &imported,
                                const ir::ResolvedImportDeclaration *import);
    Variable *FindImportSpecifiersVariable(const util::StringView &imported, parser::Program *importedProgram);
    Variable *FindStaticBinding(parser::Program *const importedProgram, const ir::ResolvedImportDeclaration *import);
    Variable *AddImportSpecifierFromReExport(ir::AstNode *importSpecifier,
                                             const ir::ResolvedImportDeclaration *const import,
                                             const util::StringView &imported);
    void AddSpecifiersToTopBindings(ir::AstNode *const specifier, const ir::ResolvedImportDeclaration *const import);

    void ResolveInterfaceDeclaration(ir::TSInterfaceDeclaration *decl);
    void ResolveMethodDefinition(ir::MethodDefinition *methodDef);
    LocalScope *ResolvePropertyReference(ir::ClassProperty *prop, ClassScope *scope);
    void ResolveEnumDeclaration(ir::TSEnumDeclaration *enumDecl);
    void InitializeInterfaceIdent(ir::TSInterfaceDeclaration *decl);
    void BuildExternalProgram(parser::Program *extProgram);
    void BuildProgram();

    void BuildFunctionName(const ir::ScriptFunction *func) const;
    bool BuildInternalNameWithCustomRecordTable(ir::ScriptFunction *scriptFunc, RecordTable *recordTable);
    void AddFunctionThisParam(ir::ScriptFunction *func);

    void ThrowError(const lexer::SourcePosition &pos, const diagnostic::DiagnosticKind &kind) const
    {
        ThrowError(pos, kind, util::DiagnosticMessageParams {});
    }
    void ThrowError(const lexer::SourcePosition &pos, const diagnostic::DiagnosticKind &kind,
                    const util::DiagnosticMessageParams &params) const;
    bool IsGlobalIdentifier(const util::StringView &str) const;

    void SetDefaultImports(ArenaVector<ir::ResolvedImportDeclaration *> defaultImports) noexcept
    {
        defaultImports_ = std::move(defaultImports);
    }
    void AddReExportImport(ir::ReExportDeclaration *reExport) noexcept;

    const auto &ReExportImports() const
    {
        return reExportImports_;
    }

    auto &ReExportImports()
    {
        return reExportImports_;
    }

    [[nodiscard]] const ir::AstNode *DefaultExport() noexcept
    {
        return defaultExport_;
    }

    void SetDefaultExport(ir::AstNode *defaultExport) noexcept
    {
        defaultExport_ = defaultExport;
    }

    void ResolveReferenceForScope(ir::AstNode *node, Scope *scope);
    void ResolveReferencesForScope(ir::AstNode const *parent, Scope *scope);

    void ResolveReferencesForScopeWithContext(ir::AstNode *node, Scope *scope);

    [[nodiscard]] bool AddSelectiveExportAlias(parser::Parser *parser, util::StringView const &path,
                                               util::StringView const &key, ir::Identifier const *valueIdent,
                                               ir::AstNode const *decl) noexcept;

    [[nodiscard]] const ModulesToExportedNamesWithAliases &GetSelectiveExportAliasMultimap() const noexcept
    {
        return *selectiveExportAliasMultimap_;
    }

    [[nodiscard]] ModulesToExportedNamesWithAliases &GetSelectiveExportAliasMultimap() noexcept
    {
        return *selectiveExportAliasMultimap_;
    }

    util::StringView FindNameInAliasMap(const util::StringView &pathAsKey, const util::StringView &aliasName);
    std::pair<util::StringView, const ir::AstNode *> FindNameAndNodeInAliasMap(const util::StringView &pathAsKey,
                                                                               const util::StringView &aliasName);

    void CleanUp()
    {
        topScope_ = nullptr;
        scope_ = nullptr;
        varScope_ = nullptr;
        functionScopes_.clear();

        externalRecordTable_.clear();
        InitImplicitThisParam();
        reexportedNames_.clear();
        reExportImports_.clear();
        defaultExport_ = nullptr;
        globalRecordTable_->CleanUp();
    }

    void CopyTo(Binder *target)
    {
        auto targetImpl = reinterpret_cast<Binder *>(target);

        targetImpl->defaultImports_ = defaultImports_;
        InitImplicitThisParam();
        targetImpl->selectiveExportAliasMultimap_ = selectiveExportAliasMultimap_;

        target->program_ = program_;
        target->allocator_ = allocator_;
        target->context_ = context_;
        target->genStdLib_ = genStdLib_;
    }

private:
    void BuildClassDefinitionImpl(ir::ClassDefinition *classDef);
    void InitImplicitThisParam();
    void HandleStarImport(ir::TSQualifiedName *importName, util::StringView fullPath);
    void InsertForeignBinding(const util::StringView &name, Variable *var);
    void InsertOrAssignForeignBinding(const util::StringView &name, Variable *var);
    void ImportAllForeignBindings(const parser::Program *importedProgram);
    void ThrowRedeclarationError(const lexer::SourcePosition &pos, const Variable *const var,
                                 const Variable *const variable, util::StringView localName);
    void ThrowReexportError(const parser::Program *importedProgram, const ir::ResolvedImportDeclaration *const import);

    // NOTE(dkofanov): #32418.
    RecordTable *globalRecordTable_;
    RecordTable *recordTable_;
    ArenaMap<parser::Program *, RecordTable *> externalRecordTable_;
    ArenaVector<ir::ResolvedImportDeclaration *> defaultImports_;  // 1
    ArenaMap<const parser::Program *, ArenaVector<ir::ReExportDeclaration *>> reExportImports_;
    ArenaSet<util::StringView> reexportedNames_;
    ir::Identifier *thisParam_ {};  // 2
    ir::AstNode *defaultExport_ {};
    ModulesToExportedNamesWithAliases *selectiveExportAliasMultimap_;  // 3

    friend class RecordTableContext;};

class RecordTableContext final {
public:
    RecordTableContext(Binder *varBinder, parser::Program *extProgram)
        : varBinder_(varBinder), savedRecordTable_(varBinder->recordTable_)
    {
        if (extProgram != nullptr &&
            varBinder->externalRecordTable_.find(extProgram) != varBinder->externalRecordTable_.end()) {
            varBinder->recordTable_ = varBinder->externalRecordTable_[extProgram];
        } else if (varBinder->GetGlobalRecordTable()->Program() == extProgram) {
            varBinder->recordTable_ = varBinder->GetGlobalRecordTable();
        }
    }

    NO_COPY_SEMANTIC(RecordTableContext);
    NO_MOVE_SEMANTIC(RecordTableContext);

    ~RecordTableContext()
    {
        varBinder_->recordTable_ = savedRecordTable_;
    }

private:
    Binder *varBinder_;
    RecordTable *savedRecordTable_;
};

template <typename T>
class LexicalScope final {
public:
    template <typename... Args>
    explicit LexicalScope(Binder *varbinder, Args &&...args)
        : LexicalScope(
              varbinder->Allocator()->New<T>(varbinder->Allocator(), varbinder->scope_, std::forward<Args>(args)...),
              varbinder)
    {
    }

    T *GetScope() const
    {
        return scope_;
    }

    ~LexicalScope()
    {
        ES2PANDA_ASSERT(varbinder_);
        varbinder_->scope_ = prevScope_;
        varbinder_->varScope_ = prevVarScope_;
    }

    [[nodiscard]] static LexicalScope<T> Enter(Binder *varbinder, T *scope, bool updateVarScope = true)
    {
        LexicalScope<T> lexScope(scope, varbinder);
        if (!updateVarScope) {
            return lexScope;
        }

        // NOLINTNEXTLINE(readability-braces-around-statements)
        if constexpr (std::is_same_v<T, FunctionParamScope>) {
            varbinder->varScope_ = scope->GetFunctionScope();
            // NOLINTNEXTLINE(readability-braces-around-statements,readability-misleading-indentation)
        } else if constexpr (std::is_same_v<T, FunctionScope>) {
            varbinder->varScope_ = scope;
            // NOLINTNEXTLINE(readability-braces-around-statements,readability-misleading-indentation)
        } else if constexpr (std::is_same_v<T, LoopScope>) {
            if (scope->IsLoopScope()) {
                varbinder->varScope_ = scope;
            }
            // NOLINTNEXTLINE(readability-braces-around-statements,readability-misleading-indentation)
        } else if constexpr (std::is_same_v<T, LoopDeclarationScope>) {
            if (scope->IsLoopDeclarationScope()) {
                varbinder->varScope_ = scope;
            }
        }

        return lexScope;
    }

    DEFAULT_MOVE_SEMANTIC(LexicalScope);

private:
    NO_COPY_SEMANTIC(LexicalScope);

    explicit LexicalScope(T *scope, Binder *varbinder)
        : varbinder_(varbinder), scope_(scope), prevScope_(varbinder->scope_), prevVarScope_(varbinder->varScope_)
    {
        varbinder_->scope_ = scope_;
    }

    Binder *varbinder_ {};
    T *scope_ {};
    Scope *prevScope_ {};
    VariableScope *prevVarScope_ {};
};

template <size_t N>
void Binder::AddMandatoryParams(const MandatoryParams<N> &params)
{
    ES2PANDA_ASSERT(scope_->IsFunctionVariableScope());

    auto scopeCtx = LexicalScope<FunctionParamScope>::Enter(this, scope_->AsFunctionVariableScope()->ParamScope());

    for (auto iter = params.rbegin(); iter != params.rend(); ++iter) {
        AddMandatoryParam(*iter);
    }
}

template <typename T, typename... Args>
T *Binder::AddTsDecl(const lexer::SourcePosition &pos, Args &&...args)
{
    T *decl = Allocator()->New<T>(std::forward<Args>(args)...);

    if (scope_->AddTsDecl(Allocator(), decl) == nullptr) {
        ThrowRedeclaration(pos, decl->Name(), decl->Type());
    }

    return decl;
}

template <typename T, typename... Args>
T *Binder::AddDecl(const lexer::SourcePosition &pos, Args &&...args)
{
    T *decl = Allocator()->New<T>(std::forward<Args>(args)...);

    if (scope_->AddDecl(Allocator(), decl) == nullptr) {
        ThrowRedeclaration(pos, decl->Name(), decl->Type());
    }

    return decl;
}

template <typename T, typename... Args>
std::tuple<T *, varbinder::Variable *> Binder::NewVarDecl(const lexer::SourcePosition &pos, Args &&...args)
{
    T *decl = Allocator()->New<T>(std::forward<Args>(args)...);
    auto *allocator = Allocator();
    varbinder::Variable *var = scope_->AddDecl(allocator, decl);

    if (var == nullptr) {
        ThrowRedeclaration(pos, decl->Name(), decl->Type());
        var = scope_->FindLocal(decl->Name(), ResolveBindingOptions::BINDINGS);
    }

    ES2PANDA_ASSERT(var != nullptr);
    return {decl, var};
}

// NOLINTNEXTLINE(cppcoreguidelines-special-member-functions)
class TopScopeContext final {
public:
    TopScopeContext(Binder *varbinder, GlobalScope *globalScope)
        : varbinder_(varbinder),
          prevTopscope_(varbinder->TopScope()),
          prevScope_(varbinder->GetScope()),
          prevVarScope_(varbinder->VarScope())
    {
        varbinder->topScope_ = globalScope;
        varbinder->scope_ = globalScope;
        varbinder->varScope_ = globalScope;
    }

    ~TopScopeContext()
    {
        varbinder_->topScope_ = prevTopscope_;
        varbinder_->scope_ = prevScope_;
        varbinder_->varScope_ = prevVarScope_;
    }

private:
    Binder *varbinder_ {};
    GlobalScope *prevTopscope_ {};
    Scope *prevScope_ {};
    VariableScope *prevVarScope_ {};
};

class GlobalScopeContext final {
public:
    GlobalScopeContext(Binder *varbinder, parser::Program *extProgram, GlobalScope *globalScope)
        : varbinder_(varbinder), savedProgram_(varbinder->Program()), prevTopscope_(varbinder->TopScope())
    {
        varbinder_->SetProgram(extProgram);
        varbinder_->SetTopScope(globalScope);
    }

    NO_COPY_SEMANTIC(GlobalScopeContext);
    NO_MOVE_SEMANTIC(GlobalScopeContext);

    ~GlobalScopeContext()
    {
        varbinder_->SetProgram(savedProgram_);
        varbinder_->SetTopScope(prevTopscope_);
    }

private:
    Binder *varbinder_ {};
    parser::Program *savedProgram_ {};
    GlobalScope *prevTopscope_ {};
};

}  // namespace ark::es2panda::varbinder
#endif
