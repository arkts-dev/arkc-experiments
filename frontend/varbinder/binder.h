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
#include "varbinder/scope.h"

#include <map>
#include <string_view>
#include <tuple>
#include <type_traits>
#include <utility>

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::ir {
class AnnotationDeclaration;
class AnnotationUsage;
class AstNode;
class CatchClause;
class ClassDefinition;
class ClassProperty;
class Expression;
class ForUpdateStatement;
class Identifier;
class ImportDeclaration;
class ImportDefaultSpecifier;
class ImportSpecifier;
class MemberExpression;
class MethodDefinition;
class NewClassInstanceExpression;
class ObjectExpression;
class ScriptFunction;
class Statement;
class TSEnumDeclaration;
class TSInterfaceDeclaration;
class TSTypeAliasDeclaration;
class TypeReference;
class VariableDeclarator;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class Binder final {
public:
    NO_COPY_SEMANTIC(Binder);
    NO_MOVE_SEMANTIC(Binder);
    ~Binder() = default;

    explicit Binder(public_lib::Context *context);

    void InitTopScope();

    template <typename T, typename... Args>
    T *AddDecl(const lexer::SourcePosition &pos, Args &&...args);

    template <typename T, typename... Args>
    std::tuple<T *, varbinder::Variable *> NewVarDecl(const lexer::SourcePosition &pos, Args &&...args);

    Variable *AddParamDecl(ir::Expression *param);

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

    [[nodiscard]] Scope *GetScope() const noexcept
    {
        return scope_;
    }

    void ResetTopScope(GlobalScope *topScope)
    {
        ES2PANDA_ASSERT(topScope_ == scope_);
        topScope_ = topScope;
        varScope_ = topScope_;
        scope_ = topScope_;
    }

    [[nodiscard]] GlobalScope *TopScope() const noexcept
    {
        return topScope_;
    }

    [[nodiscard]] FunctionScope *VarScope() const noexcept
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

    void ThrowRedeclaration(const lexer::SourcePosition &pos, const util::StringView &name, DeclType declType) const;
    void ThrowLocalRedeclaration(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowUnresolvableType(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowTDZ(const lexer::SourcePosition &pos, const util::StringView &name) const;
    void ThrowInvalidCapture(const lexer::SourcePosition &pos, const util::StringView &name) const;

    template <typename T>
    friend class LexicalScope;
    friend class GlobalScopeContext;
    friend class GlobalScope;

    [[nodiscard]] ArenaAllocator *Allocator() const noexcept
    {
        return allocator_;
    }

    [[nodiscard]] ArenaVector<FunctionScope *> &FunctionScopes() noexcept
    {
        return functionScopes_;
    }

    [[nodiscard]] const ArenaVector<FunctionScope *> &FunctionScopes() const noexcept
    {
        return functionScopes_;
    }

    static constexpr std::string_view MANDATORY_PARAM_THIS = "=t";

    void ResolveReference(ir::AstNode *childNode);

    void IdentifierAnalysis();
    void LookupTypeReference(ir::Identifier *ident);
    bool CanDeferMembers(const Scope *scope) const;
    void BindNamespace(ir::ClassDefinition *ns);
    void BindImportedType(ir::AstNode *declaration, Scope *owner);
    void BindImportedMembers(ir::AstNode *declaration);
    void BindField(ir::ClassProperty *field);
    void BindMethod(ir::MethodDefinition *method);
    void InitMethodBodyScope(ir::ScriptFunction *function);
    void BindMethodBody(ir::ScriptFunction *function);

    // Lifted lambdas already have bound bodies.
    bool RegisterFunction(ir::ScriptFunction *function);
    void BuildFunctionName(const ir::ScriptFunction *func) const;
    LocalVariable *AddFunctionThisParam(ir::ScriptFunction *func);

    parser::Program *GetExternalProgram(const ir::ImportDeclaration *import);
    Variable *FindNamedExport(parser::Program *program, util::StringView name);
    std::map<util::StringView, Variable *> GetNamedExports(parser::Program *program);
    std::vector<std::vector<util::StringView>> WildcardExports(parser::Program *program);
    static Variable *FindDefaultExport(parser::Program *program);

    void ThrowError(const lexer::SourcePosition &pos, const diagnostic::DiagnosticKind &kind) const
    {
        ThrowError(pos, kind, util::DiagnosticMessageParams {});
    }
    void ThrowError(const lexer::SourcePosition &pos, const diagnostic::DiagnosticKind &kind,
                    const util::DiagnosticMessageParams &params) const;

    void ResolveReferencesForScopeWithContext(ir::AstNode *node, Scope *scope);

private:
    void ResolveReferenceDoWhileHelper(ir::AstNode *childNode);
    void ResolveReferenceWhileHelper(ir::AstNode *childNode);
    void BuildVarDeclarator(ir::VariableDeclarator *varDecl);
    void BuildForUpdateLoop(ir::ForUpdateStatement *forUpdateStmt);
    void BuildForInOfLoop(varbinder::LoopScope *loopScope, ir::AstNode *left, ir::Expression *right,
                          ir::Statement *body);
    void BuildCatchClause(ir::CatchClause *catchClauseStmt);
    void BuildTypeAliasDeclaration(ir::TSTypeAliasDeclaration *const typeAliasDecl);
    void ResolveReferences(const ir::AstNode *parent);
    void VisitScriptFunctionWithPotentialTypeParams(ir::ScriptFunction *func);
    void VisitScriptFunction(ir::ScriptFunction *func);
    void ResolveFunctionBody(ir::ScriptFunction *function);
    void HandleCustomNodes(ir::AstNode *childNode);
    void ResolveObjectDeclaration(ir::AstNode *declaration);
    void BuildObjectExpression(ir::ObjectExpression *obj);
    void BuildTypeReference(ir::TypeReference *typeRef);
    void BuildClassProperty(const ir::ClassProperty *prop);
    void LookupIdentReference(ir::Identifier *ident);
    void LookupTypeArgumentReferences(ir::TypeReference *typeRef);
    void BuildMemberExpression(ir::MemberExpression *memberExpr);
    void BuildAnnotationDeclaration(ir::AnnotationDeclaration *annoDecl);
    void BuildAnnotationUsage(ir::AnnotationUsage *annoUsage);
    void BuildNewClassInstanceExpression(ir::NewClassInstanceExpression *classInstance);
    void ResolveInterfaceDeclaration(ir::TSInterfaceDeclaration *decl);
    LocalScope *ResolvePropertyReference(ir::ClassProperty *prop, ClassScope *scope);
    void ResolveEnumDeclaration(ir::TSEnumDeclaration *enumDecl);
    [[nodiscard]] bool DetectNameConflict(util::StringView localName, Variable *var, Variable *otherVar,
                                          const ir::Identifier *local);
    void RegisterRecord(ir::ClassDefinition *definition);
    void RegisterRecord(ir::TSInterfaceDeclaration *declaration);
    void RegisterRecord(ir::AnnotationDeclaration *declaration);
    void BuildMethodDefinition(ir::MethodDefinition *method);
    void ResolveMethodDefinition(ir::MethodDefinition *method);
    void ResolveClassDefinition(ir::ClassDefinition *classDef);
    void InitImplicitThisParam();
    struct ExportLookup;
    void BuildProgram();
    void BuildExternalProgram(parser::Program *extProgram);
    void BindImports(GlobalScope *prelude);
    void BuildImportDeclaration(ir::ImportDeclaration *decl, ExportLookup &lookup);
    void BindImportSpecifier(parser::Program *target, ir::AstNode *specifier, ExportLookup &lookup);
    void BindNamedImport(ir::ImportSpecifier *specifier, const ir::ImportDeclaration *import, Variable *variable,
                         bool explicitExport);
    parser::Program *ResolveProvider(parser::Program *target, const lexer::SourcePosition &position);
    Variable *BindIndexedImport(util::StringView local, util::StringView imported, uint32_t clause);
    void BindDefaultImport(parser::Program *importedProgram, ir::ImportDefaultSpecifier *specifier,
                           const ir::ImportDeclaration *import, ExportLookup &lookup);
    void InstallImport(ir::Identifier *local, Variable *variable);
    void ValidateExports();
    GlobalScope *BuildPrelude();
    void ThrowRedeclarationError(const lexer::SourcePosition &pos, const Variable *const var,
                                 const Variable *const variable, util::StringView localName);

    public_lib::Context *context_ {};
    parser::Program *program_ {};
    ArenaAllocator *allocator_ {};
    GlobalScope *topScope_ {};
    Scope *scope_ {};
    FunctionScope *varScope_ {};
    ArenaVector<FunctionScope *> functionScopes_;
    ir::Identifier *thisParam_ {};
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

        if constexpr (std::is_same_v<T, FunctionParamScope>) {
            varbinder->varScope_ = scope->GetFunctionScope();
        } else if constexpr (std::is_same_v<T, FunctionScope>) {
            varbinder->varScope_ = scope;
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
    FunctionScope *prevVarScope_ {};
};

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

// Binding a declaration can recursively enter another module. Its program,
// lookup root and lexical scopes must change and be restored together.
class GlobalScopeContext final {
public:
    GlobalScopeContext(Binder *binder, parser::Program *program);
    ~GlobalScopeContext();

    NO_COPY_SEMANTIC(GlobalScopeContext);
    NO_MOVE_SEMANTIC(GlobalScopeContext);

private:
    Binder *const binder_;
    parser::Program *const program_;
    GlobalScope *const top_;
    Scope *const scope_;
    FunctionScope *const varScope_;
};

}  // namespace ark::es2panda::varbinder
#endif
