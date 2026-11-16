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
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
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

// If any of package fractions is modified, whole package modified
static void ExtendModifiedFlagOnPackagePrograms(parser::Program *globalProg)
{
    for (auto *package : globalProg->GetExternalDecls()->Get<util::ModuleKind::PACKAGE>()) {
        const auto &fractions = package->GetUnmergedPackagePrograms();
        if (fractions.empty()) {
            continue;
        }
        bool modified = std::any_of(fractions.begin(), fractions.end(), [](auto *fraction) {
            return fraction->IsProgramModified();
        });
        package->SetProgramModified(modified);
        if (modified) {
            for (auto *fraction : fractions) {
                fraction->SetProgramModified(true);
            }
        }
    }
}

static bool ExtendModifiedFlagOnDependentPrograms(public_lib::Context *ctx, parser::Program *program)
{
    auto *globalProg = ctx->parserProgram;

    ExtendModifiedFlagOnPackagePrograms(globalProg);

    std::map<std::string_view, parser::Program *> programsByPath;
    programsByPath.emplace(program->AbsoluteName().Utf8(), program);
    globalProg->GetExternalDecls()->Visit([&programsByPath](auto *dependency) {
        programsByPath.emplace(dependency->AbsoluteName().Utf8(), dependency);
    });
    const auto &fileDependencies = ctx->parser->GetImportPathManager()->GetFileDependencies();
    std::map<parser::Program *, std::vector<parser::Program *>> importers;
    std::vector<parser::Program *> pending {program};
    std::vector<parser::Program *> modified;
    std::set<parser::Program *> visited;
    while (!pending.empty()) {
        auto *current = pending.back();
        pending.pop_back();
        if (!visited.insert(current).second) {
            continue;
        }
        if (current->IsProgramModified()) {
            modified.push_back(current);
        }
        auto addDependency = [&](parser::Program *dependency) {
            importers[dependency].push_back(current);
            pending.push_back(dependency);
        };
        if (current->Is<util::ModuleKind::SIMULT_MAIN>()) {
            for (auto &[_, dependency] : current->GetExternalDecls()->Direct()) {
                addDependency(dependency);
            }
        } else if (auto dependencies = fileDependencies.find(ArenaString {current->AbsoluteName().Utf8()});
                   dependencies != fileDependencies.end()) {
            for (const auto &path : dependencies->second) {
                if (auto found = programsByPath.find(path); found != programsByPath.end()) {
                    addDependency(found->second);
                }
            }
        }
    }

    visited.clear();
    while (!modified.empty()) {
        auto *current = modified.back();
        modified.pop_back();
        if (!visited.insert(current).second) {
            continue;
        }
        current->SetProgramModified(true);
        const auto &dependents = importers[current];
        modified.insert(modified.end(), dependents.begin(), dependents.end());
    }

    return program->IsProgramModified();
}

template <typename CB>
static void VisitExternalPrograms(parser::Program *program, const CB &cb)
{
    program->GetExternalDecls()->Visit(cb);
    // Visit package roots as well as the fractions visited above.
    for (auto *packageProg : program->GetExternalDecls()->Get<util::ModuleKind::PACKAGE>()) {
        cb(packageProg);
    }
}

static varbinder::Binder *RebindPrograms(public_lib::Context *ctx, parser::Program *program,
                                        varbinder::Binder *oldBinder)
{
    auto *binder = ctx->Allocator()->New<varbinder::Binder>(ctx);
    binder->SetProgram(program);
    program->SetBinder(binder);
    oldBinder->CopyTo(binder);
    VisitExternalPrograms(program, [binder](parser::Program *dependency) {
        if (!dependency->IsASTLowered() && dependency->IsProgramModified()) {
            ClearHelper(dependency);
            dependency->SetBinder(binder);
        }
    });
    return binder;
}

static bool RecheckProgram(PhaseManager *phaseManager, varbinder::Binder *varBinder, parser::Program *program)
{
    auto ctx = phaseManager->Context();
    if (!ExtendModifiedFlagOnDependentPrograms(ctx, program)) {
        return true;
    }

    auto *checker = ctx->GetChecker();

    std::set<varbinder::Binder *> savedVarBinders {};
    VisitExternalPrograms(
        program, [&savedVarBinders](parser::Program *prog) {
            if (!prog->IsASTLowered() && prog->IsProgramModified()) {
                return;
            }
            savedVarBinders.insert(prog->Binder());
        });


    auto newVarbinder = RebindPrograms(ctx, program, varBinder);

    ClearHelper(program);

    checker->ResetForRecheck();
    checker->Initialize(newVarbinder);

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
    VisitExternalPrograms(program, [newVarbinder](parser::Program *prog) {
        prog->SetBinder(newVarbinder);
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
    auto const *callee = static_cast<ir::AstNode const *>(node);
    auto const *parent = callee->Parent();
    while (parent != nullptr && parent->IsMemberExpression() &&
           parent->AsMemberExpression()->Property() == callee) {
        callee = parent;
        parent = callee->Parent();
    }
    if (parent != nullptr && parent->IsCallExpression() && parent->AsCallExpression()->Callee() == callee &&
        idVar->HasFlag(varbinder::VariableFlags::METHOD)) {
        auto *signature = parent->AsCallExpression()->Signature();
        if (signature != nullptr && signature->HasFunction() && signature->Function()->Id()->Name() == node->Name()) {
            for (auto *decl = signature->Function()->Parent(); decl != nullptr; decl = decl->Parent()) {
                if (decl->IsMethodDefinition()) {
                    return decl;
                }
            }
        }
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
