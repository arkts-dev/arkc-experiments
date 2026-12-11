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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/flowState.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/module.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "util/nodeAllocator.h"
#include "util/ustring.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

util::StringView ArkruntimeImportName(util::StringView name, ArenaAllocator *allocator)
{
    // '%' cannot be part of a source identifier. Generated references still use ordinary binding.
    return util::UString(std::string_view {"%%arkruntime%%"}, allocator).Append(name).View();
}

ir::AnnotationUsage *CreateArkruntimeAnnotation(public_lib::Context *ctx, std::string_view name)
{
    auto *allocator = ctx->Allocator();
    auto *ns = ctx->AllocNode<ir::Identifier>(ArkruntimeImportName("annotation", allocator), allocator);
    auto *ident = ctx->AllocNode<ir::Identifier>(name, allocator);
    ident->SetAnnotationUsage();
    auto *qualified = ctx->AllocNode<ir::TSQualifiedName>(ns, ident, allocator);
    auto *part = ctx->AllocNode<ir::TypeReferencePart>(qualified, nullptr, nullptr, allocator);
    auto *reference = ctx->AllocNode<ir::TypeReference>(part, allocator);
    auto *annotation = ctx->AllocNode<ir::AnnotationUsage>(reference, allocator);
    annotation->AddModifiers(ir::ModifierFlags::ANNOTATION_USAGE);
    return annotation;
}

ir::Expression *CreateMethodReference(public_lib::Context *ctx, MethodInvocation invocation,
                                      checker::ObjectType const *owner, checker::Signature const *method,
                                      ir::Expression *receiver)
{
    auto *allocator = ctx->Allocator();
    auto *group = method->Function()->Parent()->Parent()->AsMethodDefinition()->TsType()->AsMethodType();
    ArenaVector<checker::Signature const *> selected({method}, allocator->Adapter());
    ArenaVector<ir::Expression *> arguments(allocator->Adapter());
    arguments.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(const_cast<checker::ObjectType *>(owner), allocator));
    arguments.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(group->WithSignatures(std::move(selected)), allocator));
    arguments.push_back(receiver);
    auto *reference = ctx->AllocNode<ir::IntrinsicNode>(
        invocation == MethodInvocation::VIRTUAL ? "virtualmethod" : "directmethod", std::move(arguments));
    for (auto *argument : reference->Arguments()) {
        argument->SetParent(reference);
    }
    return reference;
}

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
    if (node->IsOpaqueTypeNode()) {
        return;
    }
    if (node->IsScopeBearer()) {
        node->ClearScope();
    }
    if (node->IsTyped() && !(node->IsExpression() && node->AsExpression()->IsTypeNode())) {
        node->AsTyped()->SetTsType(nullptr);
    }
    if (node->IsExpression()) {
        node->AsExpression()->SetConditionValue(std::nullopt);
    }
    if (node->IsIdentifier()) {
        node->AsIdentifier()->SetVariable(nullptr);
        node->AsIdentifier()->SetAccessors(nullptr);
    } else if (node->IsMemberExpression()) {
        node->AsMemberExpression()->SetAccessors(nullptr);
    }
    // Labels carry control destinations, not variable bindings. Their copied
    // bodies must undergo ordinary scope/variable cleanup too: retaining those
    // bindings would refer into the discarded source method after cloning.
    if (!node->IsTypeReference()) {
        node->Iterate(ClearTypesVariablesAndScopes);
    }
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
        return ast->AsClassDeclaration()->Definition()->PartialSource() != nullptr;
    }
    if (ast->IsTSInterfaceDeclaration()) {
        return ast->AsTSInterfaceDeclaration()->PartialSource() != nullptr;
    }
    return false;
}

static void ClearHelper(parser::Program *prog)
{
    prog->RemoveAstChecked();
    ResetGlobalClass(prog);
    // Utility declarations belong to a checking run and have to be
    // regenerated against the edited declarations. The module's other
    // statements are the current inputs, including any plugin edits.
    auto &stmts = prog->Ast()->StatementsForUpdates();
    stmts.erase(std::remove_if(stmts.begin(), stmts.end(), IsGeneratedForUtilityType), stmts.end());

    prog->Ast()->IterateRecursively([](ir::AstNode *ast) -> void { ast->CleanUp(); });
    prog->Ast()->ClearScope();
}

// Rerun varbinder on the node. (First clear typesVariables and scopes)
static varbinder::Scope *Rebind(PhaseManager *phaseManager, varbinder::Binder *varBinder, ir::AstNode *node)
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

    checker::FlowScope flow(checker->Analyzer());
    auto scopeCtx = checker::ScopeContext(checker, scope);

    checker->Analyzer().CheckNode(node);
    return true;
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
    auto *accessors = callee->IsIdentifier()         ? callee->AsIdentifier()->Accessors()
                      : callee->IsMemberExpression() ? callee->AsMemberExpression()->Accessors()
                                                     : nullptr;
    if (accessors != nullptr) {
        auto declaration = [](checker::Signature const *signature) -> ir::AstNode * {
            if (signature == nullptr || !signature->HasFunction()) {
                return nullptr;
            }
            auto *result = signature->Function()->Parent();
            return result != nullptr && result->IsFunctionExpression() ? result->Parent() : result;
        };
        auto *read = declaration(accessors->Getter());
        auto *write = declaration(accessors->Setter());
        // This legacy single-result query cannot describe two distinct checked
        // operations. Preserve ambiguity instead of inventing a declaration.
        return read != nullptr && write != nullptr && read != write ? nullptr : read != nullptr ? read : write;
    }
    auto decl = idVar->Declaration();
    if (decl == nullptr) {
        return nullptr;
    }
    return decl->Node();
}

ir::CallExpression *CreateCallExpression(public_lib::Context *ctx, ir::Expression *callee,
                                         ArenaVector<ir::Expression *> arguments,
                                         Span<checker::Type *const> typeArguments)
{
    auto *allocator = ctx->Allocator();
    ir::TSTypeParameterInstantiation *typeArgumentNodes = nullptr;
    if (!typeArguments.Empty()) {
        ArenaVector<ir::TypeNode *> nodes(allocator->Adapter());
        nodes.reserve(typeArguments.Size());
        for (auto *type : typeArguments) {
            nodes.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator));
        }
        typeArgumentNodes =
            util::NodeAllocator::ForceSetParent<ir::TSTypeParameterInstantiation>(allocator, std::move(nodes));
    }
    return util::NodeAllocator::ForceSetParent<ir::CallExpression>(allocator, callee, std::move(arguments),
                                                                   typeArgumentNodes, false);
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

    ES2PANDA_ASSERT(scope != nullptr);
    checker::FlowScope flow(checker->Analyzer());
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

ir::Expression *CreateInitializedArray(public_lib::Context *context,
                                       ArenaVector<ir::Expression *> const &elements, checker::Type *arrayType,
                                       lexer::SourceRange const &range)
{
    auto *allocator = context->allocator;
    auto *parser = context->parser;
    auto *array = Gensym(context);
    auto *length = parser->CreateFormattedExpression(std::to_string(elements.size()));
    auto *storage = arrayType->IsArrayType() ? CreateUninitializedFixedArray(context, length, arrayType)
                                             : CreateUninitializedResizableArray(context, length, arrayType);
    // The initialized array becomes visible only after the final store.
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    statements.push_back(parser->CreateFormattedStatement("let @@I1: @@T2 = @@E3;", array, arrayType, storage));
    for (size_t i = 0; i < elements.size(); ++i) {
        // The literal has already selected each element's type. For Array,
        // lower directly to its indexed setter so integer literals in an inferred
        // Int|Long array keep their type through the generated call.
        auto index = std::to_string(i);
        auto store = arrayType->IsArrayType() ? "@@I1[" + index + "] = @@E2;"
                                              : "@@I1.$_set(" + index + ", @@E2);";
        statements.push_back(parser->CreateFormattedStatement(store, array->CloneReference(allocator, nullptr),
                                                              elements[i]));
    }
    statements.push_back(parser->CreateFormattedStatement("@@I1", array->CloneReference(allocator, nullptr)));
    auto *loweringResult = util::NodeAllocator::ForceSetParent<ir::BlockExpression>(allocator, std::move(statements));
    loweringResult->SetRange(range);
    return loweringResult;
}

}  // namespace ark::es2panda::compiler
