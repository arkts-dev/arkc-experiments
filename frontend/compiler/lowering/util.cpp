/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#include "util/helpers.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/module.h"
#include "ir/expressions/functionExpression.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/expression.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/opaqueTypeNode.h"
#include "util.h"

#include "checker/checkerContext.h"
#include "checker/types/globalTypesHolder.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "ir/expressions/identifier.h"
#include "checker/checker.h"
#include "checker/semanticAnalyzer.h"
#include "parser/program/program.h"
#include "util/ustring.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

bool HasGlobalClassParent(const ir::AstNode *node)
{
    auto parentClass = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::CLASS_DEFINITION);
    return parentClass != nullptr && parentClass->AsClassDefinition()->IsGlobal();
}

varbinder::Scope *NearestScope(const ir::AstNode *ast)
{
    while (ast != nullptr && !ast->IsScopeBearer()) {
        ast = ast->Parent();
    }

    return ast == nullptr ? nullptr : ast->Scope();
}

// Returns ArenaVector of ClassScopes from `findFrom` scope to common one with `base` scope, except GLOBAL_CLASS_NAME
std::vector<varbinder::ClassScope *> DiffClassScopes(varbinder::Scope *base, varbinder::Scope *findFrom)
{
    ES2PANDA_ASSERT(base != nullptr && findFrom != nullptr);

    auto result = std::vector<varbinder::ClassScope *> {};
    auto baseScopes = std::set<varbinder::Scope *> {};

    for (varbinder::Scope *currentScope = base; currentScope != nullptr && !currentScope->IsGlobalScope();
         currentScope = currentScope->Parent()) {
        baseScopes.insert(currentScope);
    }

    for (varbinder::Scope *currentScope = findFrom;
         baseScopes.find(currentScope) == baseScopes.end() && !currentScope->IsGlobalScope();
         currentScope = currentScope->Parent()) {
        if (currentScope->IsClassScope() && currentScope->AsClassScope()->Node() != nullptr &&
            currentScope->AsClassScope()->Node()->IsClassDefinition() &&
            !currentScope->AsClassScope()->Node()->AsClassDefinition()->IsGlobal()) {
            result.push_back(currentScope->AsClassScope());
        }
    }

    return result;
}

checker::ObjectType const *ContainingClass(const ir::AstNode *ast)
{
    ast = util::Helpers::FindAncestorGivenByType(ast, ir::AstNodeType::CLASS_DEFINITION);
    return ast == nullptr || ast->AsClassDefinition()->TsType() == nullptr
               ? nullptr
               : ast->AsClassDefinition()->TsType()->AsObjectType();
}

ir::Identifier *Gensym(public_lib::Context *context)
{
    util::UString const s = GenName(context);
    return context->Allocator()->New<ir::Identifier>(s.View(), context->Allocator());
}

std::string GenNameString(public_lib::Context *context)
{
    return std::string(GENSYM_CORE) + std::to_string(context->Names().NextTemporary());
}

util::UString GenName(public_lib::Context *context)
{
    return util::UString {GenNameString(context), context->Allocator()};
}

void SetSourceRangesRecursively(ir::AstNode *node, const lexer::SourceRange &range)
{
    ES2PANDA_ASSERT(node != nullptr);
    node->SetRange(range);
    node->IterateRecursively([](ir::AstNode *n) { n->SetRange(n->Parent()->Range()); });
}

bool IsSyntheticIdentifier(const ir::AstNode *node) noexcept
{
    return node->IsIdentifier() && node->AsIdentifier()->Name().StartsWith(compiler::GENSYM_CORE);
}

ir::AstNode *RefineSourceRanges(ir::AstNode *node)
{
    auto const isInvalidRange = [](lexer::SourceRange const &range) {
        return (range.start.index == 0 && range.start.line == 0 && range.end.index == 0 && range.end.line == 0) ||
               (range.end.index < range.start.index);
    };

    auto const isDummyLoc = [isInvalidRange](lexer::SourceRange const &range, ir::AstNode *ast) {
        return isInvalidRange(range) || (range.start.index < ast->Parent()->Start().index) ||
               (range.end.index > ast->Parent()->End().index) ||
               (ast->IsMethodDefinition() && !ast->AsMethodDefinition()->Overloads().empty());
    };

    auto const refine = [isDummyLoc, isInvalidRange](ir::AstNode *ast) {
        if (ast->Parent() != nullptr && isDummyLoc(ast->Range(), ast) && !isInvalidRange(ast->Parent()->Range())) {
            ast->SetRange(ast->Parent()->Range());
        }
    };

    refine(node);
    node->IterateRecursively(refine);
    return node;
}

// Function to clear expression node types and identifier node variables (for correct re-binding and re-checking)
void ClearTypesVariablesAndScopes(ir::AstNode *node) noexcept
{
    std::function<void(ir::AstNode *)> doNode = [&](ir::AstNode *nn) {
        if (nn->IsOpaqueTypeNode()) {
            return;
        }
        if (nn->IsScopeBearer()) {
            nn->ClearScope();
        }
        if (nn->IsTyped() && !(nn->IsExpression() && nn->AsExpression()->IsTypeNode())) {
            nn->AsTyped()->SetTsType(nullptr);
        }
        if (nn->IsIdentifier()) {
            nn->AsIdentifier()->SetVariable(nullptr);
        }
        if (!nn->IsTypeReference() && !nn->IsLabelledStatement()) {
            nn->Iterate([&](ir::AstNode *child) { doNode(child); });
        }
    };

    doNode(node);
}

ArenaSet<varbinder::Variable *> FindCaptured(ArenaAllocator *allocator, ir::AstNode *scopeBearer) noexcept
{
    auto result = ArenaSet<varbinder::Variable *> {allocator->Adapter()};
    auto scopes = ArenaSet<varbinder::Scope *> {allocator->Adapter()};
    scopeBearer->IterateRecursivelyPreorder([&result, &scopes](ir::AstNode *ast) {
        if (ast->IsScopeBearer() && ast->Scope() != nullptr) {
            scopes.insert(ast->Scope());
            if (ast->Scope()->IsFunctionScope()) {
                scopes.insert(ast->Scope()->AsFunctionScope()->ParamScope());
            } else if (ast->IsForUpdateStatement() || ast->IsForInStatement() || ast->IsForOfStatement() ||
                       ast->IsCatchClause()) {
                // NOTE(gogabr) LoopScope _does not_ currently respond to IsLoopScope().
                // For now, this is the way to reach LoopDeclarationScope.
                scopes.insert(ast->Scope()->Parent());
            }
        }
        if (ast->IsIdentifier() && !ast->Parent()->IsLabelledStatement()) {
            auto *var = ast->AsIdentifier()->Variable();
            if (var == nullptr || !var->HasFlag(varbinder::VariableFlags::LOCAL)) {
                return;
            }
            auto *sc = var->GetScope();
            if (sc != nullptr && !sc->IsClassScope() && !sc->IsGlobalScope() && scopes.count(var->GetScope()) == 0) {
                result.insert(var);
            }
        }
    });
    return result;
}

static void ResetGlobalClass(parser::Program *prog)
{
    for (auto *statement : prog->Ast()->Statements()) {
        if (statement->IsClassDeclaration() && statement->AsClassDeclaration()->Definition()->IsGlobal()) {
            prog->SetGlobalClass(statement->AsClassDeclaration()->Definition());
            break;
        }
    }
}

static bool IsGeneratedForUtilityType(ir::AstNode const *ast)
{
    if (ast->IsClassDeclaration()) {
        auto &name = ast->AsClassDeclaration()->Definition()->Ident()->Name();
        return name.StartsWith(checker::PARTIAL_CLASS_PREFIX);
    }
    if (ast->IsTSInterfaceDeclaration()) {
        auto &name = ast->AsTSInterfaceDeclaration()->Id()->Name();
        return name.StartsWith(checker::PARTIAL_CLASS_PREFIX);
    }
    return false;
}

static void ClearHelper(parser::Program *prog)
{
    prog->RemoveAstChecked();
    ResetGlobalClass(prog);
    // #24256 Should be removed when code refactoring on checker is done and no ast node allocated in checker.
    auto &stmts = prog->Ast()->StatementsForUpdates();
    // clang-format off
    stmts.erase(std::remove_if(stmts.begin(), stmts.end(),
        [](ir::AstNode *ast) -> bool {
            return !ast->HasAstNodeFlags(ir::AstNodeFlags::NOCLEANUP) ||
                IsGeneratedForUtilityType(ast);
        }),
        stmts.end());
    // clang-format on

    prog->Ast()->IterateRecursively([](ir::AstNode *ast) -> void { ast->CleanUp(); });
    prog->Ast()->ClearScope();
}

// Rerun varbinder on the node. (First clear typesVariables and scopes)
varbinder::Scope *Rebind(PhaseManager *phaseManager, varbinder::Binder *varBinder, ir::AstNode *node)
{
    if (node->IsProgram()) {
        auto program = node->AsModule()->Program();
        ES2PANDA_ASSERT(program == phaseManager->Context()->parserProgram);

        if (program->Is<util::ModuleKind::PACKAGE>()) {
            return nullptr;
        }

        program->GetExternalDecls()->Visit([](auto *extProg) { ClearHelper(extProg); });

        ClearHelper(program);

        varBinder->CleanUp();
        for (auto *phase : phaseManager->RebindPhases()) {
            auto *ctx = phaseManager->Context();
            if (!phase->Apply(ctx)) {
                phaseManager->Context()->state = ES2PANDA_STATE_ERROR;
                return nullptr;
            }
        }

        return varBinder->TopScope();
    }

    auto *scope = NearestScope(node->Parent());
    if (scope == nullptr) {
        phaseManager->Context()->state = ES2PANDA_STATE_ERROR;
        return nullptr;
    }
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, scope);

    ClearTypesVariablesAndScopes(node);
    ScopesInitPhase::RunExternalNode(node, varBinder);
    varBinder->ResolveReferencesForScopeWithContext(node, scope);

    return scope;
}

static std::vector<parser::Program *> CollectDirectExtSources(public_lib::Context *ctx, parser::Program *prog)
{
    const auto &fileDeps = ctx->parser->GetImportPathManager()->GetFileDependencies();
    auto prgPath = ArenaString {prog->AbsoluteName().Utf8()};
    if (fileDeps.find(prgPath) == fileDeps.end()) {
        return {};
    }

    std::map<std::string_view, parser::Program *> path2prog;
    path2prog.emplace(prog->AbsoluteName().Utf8(), prog);
    ctx->parserProgram->GetExternalDecls()->Visit(
        [&path2prog](auto *prg) { path2prog.emplace(prg->AbsoluteName().Utf8(), prg); });

    std::vector<parser::Program *> res;
    const auto &directDepsSet = fileDeps.at(prgPath);
    res.reserve(directDepsSet.size());

    for (const auto &extSrcPath : directDepsSet) {
        if (path2prog.find(extSrcPath) == path2prog.end()) {
            continue;
        }
        res.emplace_back(path2prog.at(extSrcPath));
    }

    return res;
}

class RecheckGraph final {
public:
    class Node final {
    public:
        explicit Node(parser::Program *prog) : prog_(prog) {}

        std::set<Node *> &ImportedNodes()
        {
            return importedNodes_;
        }
        std::set<Node *> &NodesImportedBy()
        {
            return nodesImportedBy_;
        }
        parser::Program *Prog() const
        {
            return prog_;
        }

    private:
        std::set<Node *> importedNodes_;
        std::set<Node *> nodesImportedBy_;
        parser::Program *prog_;
    };

    std::map<parser::Program *, Node> &Programs()
    {
        return programs_;
    }
    std::set<Node *> &FoundModifiedProgs()
    {
        return foundModifiedProgs_;
    }

private:
    std::map<parser::Program *, Node> programs_ {};
    std::set<Node *> foundModifiedProgs_ {};
};

static RecheckGraph::Node *RecheckGraphCreatorHelper(public_lib::Context *ctx, parser::Program *program,
                                                     RecheckGraph *graph);

static void RecheckDependencies(public_lib::Context *ctx, parser::Program *prg, RecheckGraph *graph)
{
    auto *node = &graph->Programs().at(prg);

    auto recheckImpl = [&ctx, &node, &graph](auto *prog) {
        RecheckGraph::Node *importedNode = nullptr;
        importedNode = RecheckGraphCreatorHelper(ctx, prog, graph);
        node->ImportedNodes().emplace(importedNode);
        importedNode->NodesImportedBy().emplace(node);
    };

    std::vector<parser::Program *> directExtSources;
    if (prg->Is<util::ModuleKind::SIMULT_MAIN>()) {
        // In simultaneous build mode all programs to be built are added as direct external sources to the synthetic
        // main module. And there is no info aboud that in importPathManager::fileDependencies since those programs are
        // not explicitly imported from the main module
        directExtSources.reserve(prg->GetExternalDecls()->Direct().size());
        for (auto &[_, directExtSrc] : prg->GetExternalDecls()->Direct()) {
            directExtSources.emplace_back(directExtSrc);
        }
    } else {
        directExtSources = CollectDirectExtSources(ctx, prg);
    }

    for (auto directExtPrg : directExtSources) {
        recheckImpl(directExtPrg);
    }
}

static RecheckGraph::Node *RecheckGraphCreatorHelper(public_lib::Context *ctx, parser::Program *program,
                                                     RecheckGraph *graph)
{
    if (graph->Programs().find(program) != graph->Programs().end()) {
        return &graph->Programs().at(program);
    }
    graph->Programs().emplace(program, RecheckGraph::Node(program));
    RecheckDependencies(ctx, program, graph);

    auto *node = &graph->Programs().at(program);
    if (program->IsProgramModified()) {
        graph->FoundModifiedProgs().emplace(node);
    }
    return node;
}

static void MarkModifiedRecursively(RecheckGraph::Node *node)
{
    if (node->Prog()->IsProgramModified()) {
        return;
    }
    node->Prog()->SetProgramModified(true);
    for (auto importedBy : node->NodesImportedBy()) {
        MarkModifiedRecursively(importedBy);
    }
}

// If any of package fractions is modified, whole package modified
static void ExtendModifiedFlagOnPackagePrograms(parser::Program *globalProg)
{
    std::unordered_set<parser::ProgramAdapter<util::ModuleKind::PACKAGE> *> modifiedPackagePrograms {};

    for (auto *packageProg : globalProg->GetExternalDecls()->Get<util::ModuleKind::PACKAGE>()) {
        if (packageProg->GetUnmergedPackagePrograms().empty()) {
            continue;
        }
        packageProg->SetProgramModified(false);
        for (auto fraction : packageProg->GetUnmergedPackagePrograms()) {
            if (fraction->IsProgramModified()) {
                modifiedPackagePrograms.insert(packageProg);
                break;
            }
        }
    }

    for (auto *packageProg : modifiedPackagePrograms) {
        packageProg->SetProgramModified(true);
        for (auto fraction : packageProg->GetUnmergedPackagePrograms()) {
            fraction->SetProgramModified(true);
        }
    }
}

static bool ExtendModifiedFlagOnDependentPrograms(public_lib::Context *ctx, parser::Program *program)
{
    auto *globalProg = ctx->parserProgram;

    ExtendModifiedFlagOnPackagePrograms(globalProg);

    RecheckGraph graph;
    RecheckGraphCreatorHelper(ctx, program, &graph);

    for (auto node : graph.FoundModifiedProgs()) {
        if (node->Prog()->IsProgramModified()) {
            node->Prog()->SetProgramModified(false);
            MarkModifiedRecursively(node);
        }
    }

    return program->IsProgramModified();
}

template <typename CB>
static void IterateExternalProgramsForBinderAndCheckerPushing(parser::Program *program, const CB &cb)
{
    program->GetExternalDecls()->Visit(cb);
    // push binders to package-top-programs since in the call above only package fractions were iterated:
    for (auto *packageProg : program->GetExternalDecls()->Get<util::ModuleKind::PACKAGE>()) {
        cb(packageProg);
    }
}

static void RestoreGlobalTypesHolder(checker::Checker *newChecker, parser::Program *program)
{
    checker::GlobalTypesHolder *globalTypesHolder = nullptr;
    program->GetExternalDecls()->Visit([&globalTypesHolder](auto *extProg) {
        if ((globalTypesHolder == nullptr) && (!extProg->IsProgramModified() || extProg->IsASTLowered())) {
            globalTypesHolder = extProg->Checker()->GetGlobalTypesHolder();
        }
    });
    if (globalTypesHolder != nullptr) {
        newChecker->SetGlobalTypesHolder(globalTypesHolder);
    }
}

using SavedVarbindersAndCheckers = std::map<parser::Program *, std::pair<varbinder::Binder *, checker::Checker *>>;
static varbinder::Binder *SetupNewVarBinderHierarchy(public_lib::Context *ctx, parser::Program *program,
                                                     SavedVarbindersAndCheckers varbindersCheckers,
                                                     varbinder::Binder *varBinder)
{
    auto newVarbinder = new varbinder::Binder(ctx);
    newVarbinder->SetProgram(program);
    program->PushVarBinder(newVarbinder);
    varBinder->CopyTo(newVarbinder);

    auto visitor = [newVarbinder, &varbindersCheckers](parser::Program *prog) {
        if (!prog->IsASTLowered() && prog->IsProgramModified()) {
            ClearHelper(prog);
            prog->PushVarBinder(newVarbinder);
            return;
        }
        prog->PushVarBinder(varbindersCheckers.at(prog).first);
        if (prog->Is<util::ModuleKind::PACKAGE>()) {
            return;
        }
        prog->PushChecker(varbindersCheckers.at(prog).second);
    };
    IterateExternalProgramsForBinderAndCheckerPushing(program, visitor);
    return newVarbinder;
}

static bool RecheckProgram(PhaseManager *phaseManager, varbinder::Binder *varBinder, parser::Program *program)
{
    auto ctx = phaseManager->Context();
    if (!ExtendModifiedFlagOnDependentPrograms(ctx, program)) {
        return true;
    }

    auto newChecker = ctx->CreateChecker();

    RestoreGlobalTypesHolder(newChecker, program);

    std::set<varbinder::Binder *> savedVarBinders {};
    SavedVarbindersAndCheckers varbindersCheckers {};
    IterateExternalProgramsForBinderAndCheckerPushing(
        program, [&savedVarBinders, &varbindersCheckers](parser::Program *prog) {
            if (!prog->IsASTLowered() && prog->IsProgramModified()) {
                return;
            }
            savedVarBinders.insert(prog->Binder());
            varbindersCheckers[prog].first = prog->Binder();
            varbindersCheckers[prog].second = prog->Is<util::ModuleKind::PACKAGE>() ? nullptr : prog->Checker();
        });

    phaseManager->SetCurrentPhaseId(0);

    auto newVarbinder = SetupNewVarBinderHierarchy(ctx, program, varbindersCheckers, varBinder);

    ClearHelper(program);

    newChecker->Initialize(newVarbinder);
    ctx->PushChecker(newChecker);

    for (auto *savedVarBinder : savedVarBinders) {
        for (auto func : savedVarBinder->FunctionScopes()) {
            if (func->Node()->Program() != nullptr && !func->Node()->Program()->IsProgramModified()) {
                newVarbinder->FunctionScopes().push_back(func);
            }
        }
    }

    for (auto *phase : phaseManager->RecheckPhases()) {
        if (!phase->Apply(ctx)) {
            ctx->state = ES2PANDA_STATE_ERROR;
            return false;
        }
    }
    phaseManager->SetCurrentPhaseIdToAfterCheck();
    IterateExternalProgramsForBinderAndCheckerPushing(program, [newVarbinder, newChecker](parser::Program *prog) {
        prog->PushVarBinder(newVarbinder);
        if (prog->Is<util::ModuleKind::PACKAGE>()) {
            return;
        }
        prog->PushChecker(newChecker);
    });
    return true;
}

// Rerun varbinder and checker on the node.
bool Recheck(PhaseManager *phaseManager, varbinder::Binder *varBinder, checker::Checker *checker,
             ir::AstNode *node)
{
    RefineSourceRanges(node);
    if (node->IsProgram()) {
        return RecheckProgram(phaseManager, varBinder, node->AsModule()->Program());
    }

    auto *scope = Rebind(phaseManager, varBinder, node);
    if (scope == nullptr) {
        phaseManager->Context()->state = ES2PANDA_STATE_ERROR;
        return false;
    }

    // NOTE(gogabr: should determine checker status more finely.
    auto *containingClass = ContainingClass(node);
    checker::CheckerStatus newStatus =
        (containingClass == nullptr) ? checker::CheckerStatus::NO_OPTS : checker::CheckerStatus::IN_CLASS;
    if ((checker->Analyzer().State().Status() & checker::CheckerStatus::IN_EXTENSION_ACCESSOR_CHECK) != 0) {
        newStatus |= checker::CheckerStatus::IN_EXTENSION_ACCESSOR_CHECK;
    }
    auto checkerCtx = checker::SavedCheckerContext(checker, newStatus, containingClass);
    auto scopeCtx = checker::ScopeContext(checker, scope);

    checker->Analyzer().CheckNode(node);
    return true;
}

// NOTE: used to get the declaration name in Plugin API
std::optional<std::string> GetNameOfDeclaration(const ir::AstNode *node)
{
    if (node == nullptr) {
        return std::nullopt;
    }
    switch (node->Type()) {
        case ir::AstNodeType::IDENTIFIER:
            return std::string(node->AsIdentifier()->Name().Utf8());
        case ir::AstNodeType::METHOD_DEFINITION:
            return std::string(node->AsMethodDefinition()->Id()->Name().Utf8());
        case ir::AstNodeType::FUNCTION_DECLARATION:
            return std::string(node->AsFunctionDeclaration()->Function()->Id()->Name().Utf8());
        case ir::AstNodeType::FUNCTION_EXPRESSION:
            return std::string(node->AsFunctionExpression()->Function()->Id()->Name().Utf8());
        case ir::AstNodeType::CLASS_DEFINITION:
            return std::string(node->AsClassDefinition()->Ident()->Name().Utf8());
        case ir::AstNodeType::CLASS_PROPERTY:
            return std::string(node->AsClassProperty()->Id()->Name().Utf8());
        case ir::AstNodeType::TS_INTERFACE_DECLARATION:
            return std::string(node->AsTSInterfaceDeclaration()->Id()->Name().Utf8());
        case ir::AstNodeType::VARIABLE_DECLARATION:
            if (node->AsVariableDeclaration()->Declarators()[0]->Id()->IsIdentifier()) {
                ir::Identifier *ident = node->AsVariableDeclaration()->Declarators()[0]->Id()->AsIdentifier();
                return std::string(ident->Name().Utf8());
            } else {
                return std::nullopt;
            }
        default:
            return std::nullopt;
    }
}

// NOTE: used to get the declaration from identifier in Plugin API
ir::AstNode *DeclarationFromIdentifier(const ir::Identifier *node)
{
    if (node == nullptr) {
        return nullptr;
    }

    auto idVar = node->Variable();
    if (idVar == nullptr) {
        return nullptr;
    }
    auto decl = idVar->Declaration();
    if (decl == nullptr) {
        return nullptr;
    }
    return decl->Node();
}

ir::Identifier *CaptureLoweredInput(public_lib::Context *ctx, ir::Expression *input,
                                    ArenaVector<ir::Statement *> &statements, CheckedInitializers &initializers)
{
    auto *allocator = ctx->allocator;
    auto *id = Gensym(ctx);
    id->SetTsType(input->TsType());
    auto *declaration = ctx->AllocNode<ir::VariableDeclarator>(ir::VariableDeclaratorFlag::LET, id);
    ArenaVector<ir::VariableDeclarator *> declarations(allocator->Adapter());
    declarations.push_back(declaration);
    statements.push_back(ctx->AllocNode<ir::VariableDeclaration>(
        ir::VariableDeclaration::VariableDeclarationKind::LET, allocator, std::move(declarations)));
    initializers.emplace_back(declaration, input);
    return id;
}

// Note: run varbinder on the new node generated in lowering phases (without ClearTypesVariablesAndScopes)
void BindLoweredNode(varbinder::Binder *varBinder, ir::AstNode *node, const CheckedInitializers &initializers)
{
    RefineSourceRanges(node);
    ScopesInitPhase::RunExternalNode(node, varBinder);
    auto *scope = NearestScope(node);
    varBinder->ResolveReferencesForScopeWithContext(node, scope);
    for (auto [declaration, initializer] : initializers) {
        ES2PANDA_ASSERT(declaration->Init() == nullptr && initializer != nullptr && initializer->TsType() != nullptr);
        auto *id = declaration->Id()->AsIdentifier();
        id->SetTsType(id->Variable()->SetTsType(initializer->TsType()));
        declaration->SetTsType(initializer->TsType());
        declaration->SetInit(initializer);
    }
}

// Note: run varbinder and checker on the new node generated in lowering phases (without ClearTypesVariablesAndScopes)
void CheckLoweredNode(varbinder::Binder *varBinder, checker::Checker *checker, ir::AstNode *node,
                      const CheckedInitializers &initializers)
{
    BindLoweredNode(varBinder, node, initializers);
    auto *scope = NearestScope(node);

    checker::CheckerStatus newStatus = checker::CheckerStatus::NO_OPTS;
    auto *containingClass = util::Helpers::GetContainingClassDefinition(node);

    if (containingClass != nullptr) {
        if (containingClass->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
            newStatus = checker::CheckerStatus::IN_ABSTRACT;
        } else {
            newStatus = checker::CheckerStatus::IN_CLASS;
        }
    }

    if ((checker->Analyzer().State().Status() & checker::CheckerStatus::IN_EXTENSION_ACCESSOR_CHECK) != 0) {
        newStatus |= checker::CheckerStatus::IN_EXTENSION_ACCESSOR_CHECK;
    }

    auto checkerCtx = checker::SavedCheckerContext(
        checker, newStatus,
        containingClass == nullptr ? checker->Analyzer().State().ContainingClass() : containingClass->TsType()->AsObjectType());
    auto scopeCtx = checker::ScopeContext(checker, scope);

    checker->Analyzer().CheckNode(node);
}

bool IsAnonymousClassType(const checker::Type *type)
{
    if (type == nullptr || !type->IsObjectType()) {
        return false;
    }

    auto declNode = type->AsObjectType()->GetDeclNode();
    return declNode != nullptr && declNode->IsClassDefinition() && declNode->AsClassDefinition()->IsAnonymous();
}

bool ClassDefinitionIsEnumTransformed(const ir::AstNode *node)
{
    return node != nullptr && node->IsClassDefinition() && node->AsClassDefinition()->IsEnumTransformed();
}

ir::Expression *CreateUninitializedFixedArray(public_lib::Context *ctx, ir::Expression *arraySize,
                                              checker::Type *arrayType)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    params.emplace_back(arraySize);
    params.emplace_back(checker->AllocNode<ir::OpaqueTypeNode>(arrayType, allocator));
    auto resultExpr =
        util::NodeAllocator::ForceSetParent<ir::IntrinsicNode>(allocator, "createrawfixedarray", std::move(params));
    return resultExpr;
}

ir::Expression *CreateUninitializedResizableArray(public_lib::Context *ctx, ir::Expression *arraySize,
                                                  checker::Type *arrayType)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    params.emplace_back(arraySize);
    params.emplace_back(allocator->New<ir::UndefinedLiteral>());
    params.emplace_back(checker->AllocNode<ir::OpaqueTypeNode>(arrayType, allocator));
    auto resultExpr =
        util::NodeAllocator::ForceSetParent<ir::IntrinsicNode>(allocator, "createrawresizablearray", std::move(params));
    return resultExpr;
}
}  // namespace ark::es2panda::compiler
