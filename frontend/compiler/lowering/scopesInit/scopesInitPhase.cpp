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

#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "compiler/lowering/ets/enumLowering.h"
#include "compiler/lowering/ets/syntaxLowering.h"
#include "compiler/lowering/ets/topLevelStmts/globalClassHandler.h"
#include "parser/parser.h"
#include "ir/astNodeHelpers.h"
#include "ir/astNodeFlags.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/functionType.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/expression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forInStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "util/helpers.h"
#include "varbinder/variableFlags.h"

#include <optional>

namespace ark::es2panda::compiler {

template <typename T, typename... Args>
static varbinder::LexicalScope<T> LexicalScopeCreateOrEnter(varbinder::Binder *varBinder, ir::AstNode *ast,
                                                           Args &&...args)
{
    if (ast != nullptr && ast->Scope() != nullptr) {
        return varbinder::LexicalScope<T>::Enter(varBinder, reinterpret_cast<T *>(ast->Scope()));
    }
    return varbinder::LexicalScope<T>(varBinder, std::forward<Args>(args)...);
}

template <typename T, typename... Args>
static T *AddOrGetDecl(varbinder::Binder *varBinder, util::StringView name, ir::AstNode *ast,
                       const lexer::SourcePosition &pos, Args &&...args)
{
    if (name.Is(ERROR_LITERAL)) {
        return nullptr;
    }

    if (auto *var = varBinder->GetScope()->FindLocal(name, varbinder::ResolveBindingOptions::BINDINGS);
        var != nullptr && var->Declaration() != nullptr && var->Declaration()->Node() == ast) {
        return reinterpret_cast<T *>(var->Declaration());
    }

    return varBinder->AddDecl<T>(pos, args...);
}

void ScopesInitPhase::VisitBlockStatement(ir::BlockStatement *blockStmt)
{
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), blockStmt);
    HandleBlockStmt(blockStmt, GetScope());
}

static varbinder::LocalVariable *ModuleAlias(varbinder::Binder *binder, util::StringView name, ir::AstNode *origin,
                                             parser::Program *target)
{
    auto *decl = binder->Allocator()->New<varbinder::ModuleNamespaceDecl>(name, origin, target->ModuleName(), target);
    auto flags = varbinder::VariableFlags::READONLY | varbinder::VariableFlags::NAMESPACE;
    auto *binding = binder->Allocator()->New<varbinder::LocalVariable>(decl, flags);
    binding->SetScope(binder->GetScope());
    return binding;
}

static varbinder::Variable *InstallModuleAlias(varbinder::Binder *binder, util::StringView name, ir::AstNode *origin,
                                               parser::Program *target)
{
    if (auto *existing = binder->GetScope()->FindLocal(name, varbinder::ResolveBindingOptions::BINDINGS)) {
        // Qualified imports are checked together when all paths are known.
        auto *decl = existing->Declaration();
        if (origin->IsImportNamespaceSpecifier() &&
            (!decl->IsModuleNamespaceDecl() || decl->AsModuleNamespaceDecl()->Target() != target)) {
            binder->ThrowRedeclaration(origin->AsImportNamespaceSpecifier()->Local()->Start(), name,
                                       varbinder::DeclType::NAMESPACE);
        }
        return existing;
    }
    auto *binding = ModuleAlias(binder, name, origin, target);
    binder->GetScope()->InsertBinding(name, binding);
    return binding;
}

void ScopesInitPhase::VisitImportDeclaration(ir::ImportDeclaration *import)
{
    if (!import->IsValid()) {
        return;
    }
    // A one-component module import is also a local exportable name.
    // Install it before following re-exports, including across cycles.
    if (import->IsModuleImport()) {
        if (auto name = import->SimpleModuleName(); !name.Empty()) {
            if (auto *target = Binder()->GetExternalProgram(import)) {
                InstallModuleAlias(Binder(), name, import, target);
            }
        }
        return;
    }
    Iterate(import);
}

varbinder::FunctionParamScope *ScopesInitPhase::HandleFunctionSig(ir::TSTypeParameterDeclaration *typeParams,
                                                                  const ArenaVector<ir::Expression *> &params,
                                                                  ir::TypeNode *returnType)
{
    std::optional<varbinder::LexicalScope<varbinder::LocalScope>> typeParamsCtx;
    if (typeParams != nullptr) {
        typeParamsCtx.emplace(Binder());
        CallNode(typeParams);
    }

    CallNode(returnType);
    auto lexicalScope = varbinder::LexicalScope<varbinder::FunctionParamScope>(Binder());
    // Only ParameterExpression declares a binding. Invalid arrow parameters
    // remain in the tree so the checker can diagnose their original syntax.
    CallNode(params);

    return lexicalScope.GetScope();
}

void ScopesInitPhase::VisitScriptFunction(ir::ScriptFunction *function)
{
    CallNode(function->Id());

    // NOTE(gogabr): this will skip type/value parameters when they are added to an existing function sig
    auto funcParamScope = (function->Scope() == nullptr) ? HandleFunctionSig(function->TypeParams(), function->Params(),
                                                                             function->ReturnTypeAnnotation())
                                                         : function->Scope()->ParamScope();
    auto paramCtx = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(Binder(), funcParamScope, false);

    auto functionCtx = LexicalScopeCreateOrEnter<varbinder::FunctionScope>(Binder(), function);
    auto *functionScope = functionCtx.GetScope();
    BindFunctionScopes(functionScope, funcParamScope);

    if (function->Body() != nullptr && function->Body()->IsBlockStatement()) {
        // A method's signature has its own scope. The block is entered only
        // when checking the implementation, including return type inference.
        auto *parent = function->Parent();
        bool const method = parent != nullptr && parent->IsFunctionExpression() &&
                            parent->Parent() != nullptr && parent->Parent()->IsMethodDefinition();
        if (mode_ == Mode::GENERATED || !method) {
            HandleBlockStmt(function->Body()->AsBlockStatement(), functionScope);
        }
    } else {
        Iterate(function->Body());
    }
    BindScopeNode(functionScope, function);
    funcParamScope->BindNode(function);

    CallNodeAnnotations(function);
}

void ScopesInitPhase::HandleBlockStmt(ir::BlockStatement *block, varbinder::Scope *scope)
{
    if (block->Scope() == nullptr) {
        BindScopeNode(scope, block);
    }
    Iterate(block);
}

void ScopesInitPhase::VisitForUpdateStatement(ir::ForUpdateStatement *forUpdateStmt)
{
    auto declCtx = (forUpdateStmt->Scope() == nullptr)
                       ? varbinder::LexicalScope<varbinder::LoopDeclarationScope>(Binder())
                       : varbinder::LexicalScope<varbinder::LoopDeclarationScope>::Enter(
                             // CC-OFFNXT(G.FMT.06-CPP) project code style
                             Binder(), forUpdateStmt->Scope()->DeclScope());
    CallNode(forUpdateStmt->Init());
    if (auto *init = forUpdateStmt->Init(); (init != nullptr) && init->IsVariableDeclaration()) {
        auto *vd = init->AsVariableDeclaration();
        for (auto *decl : vd->Declarators()) {
            if (!decl->Id()->IsIdentifier()) {
                continue;
            }
            auto *id = decl->Id()->AsIdentifier();
            if (auto *var = id->Variable()) {
                var->AddFlag(varbinder::VariableFlags::PER_ITERATION);
            }
        }
    }

    auto lexicalScope = LexicalScopeCreateOrEnter<varbinder::LoopScope>(Binder(), forUpdateStmt);
    CallNode(forUpdateStmt->Test());
    CallNode(forUpdateStmt->Update());
    CallNode(forUpdateStmt->Body());
    lexicalScope.GetScope()->BindDecls(declCtx.GetScope());
    HandleFor(declCtx.GetScope(), lexicalScope.GetScope(), forUpdateStmt);
}

void ScopesInitPhase::VisitForInStatement(ir::ForInStatement *forInStmt)
{
    auto declCtx = (forInStmt->Scope() == nullptr) ? varbinder::LexicalScope<varbinder::LoopDeclarationScope>(Binder())
                                                   : varbinder::LexicalScope<varbinder::LoopDeclarationScope>::Enter(
                                                         // CC-OFFNXT(G.FMT.06-CPP) project code style
                                                         Binder(), forInStmt->Scope()->DeclScope());
    CallNode(forInStmt->Left());

    auto lexicalScope = LexicalScopeCreateOrEnter<varbinder::LoopScope>(Binder(), forInStmt);
    CallNode(forInStmt->Right());
    CallNode(forInStmt->Body());
    HandleFor(declCtx.GetScope(), lexicalScope.GetScope(), forInStmt);
}

void ScopesInitPhase::VisitForOfStatement(ir::ForOfStatement *forOfStmt)
{
    auto declCtx = (forOfStmt->Scope() == nullptr) ? varbinder::LexicalScope<varbinder::LoopDeclarationScope>(Binder())
                                                   : varbinder::LexicalScope<varbinder::LoopDeclarationScope>::Enter(
                                                         // CC-OFFNXT(G.FMT.06-CPP) project code style
                                                         Binder(), forOfStmt->Scope()->DeclScope());
    CallNode(forOfStmt->Left());

    auto lexicalScope = LexicalScopeCreateOrEnter<varbinder::LoopScope>(Binder(), forOfStmt);
    CallNode(forOfStmt->Right());
    CallNode(forOfStmt->Body());
    HandleFor(declCtx.GetScope(), lexicalScope.GetScope(), forOfStmt);
}

void ScopesInitPhase::VisitCatchClause(ir::CatchClause *catchClause)
{
    auto catchParamCtx = (catchClause->Scope() == nullptr)
                             ? varbinder::LexicalScope<varbinder::CatchParamScope>(Binder())
                             : varbinder::LexicalScope<varbinder::CatchParamScope>::Enter(
                                   // CC-OFFNXT(G.FMT.06-CPP) project code style
                                   Binder(), catchClause->Scope()->ParamScope());
    auto *catchParamScope = catchParamCtx.GetScope();
    auto *param = catchClause->Param();

    CallNode(param);

    if (param != nullptr) {
        param->AsIdentifier()->SetVariable(Binder()->AddParamDecl(param));
    }

    // Catch Clause is scope bearer
    catchParamScope->BindNode(catchClause);

    auto catchCtx = LexicalScopeCreateOrEnter<varbinder::CatchScope>(Binder(), catchClause);
    auto *catchScope = catchCtx.GetScope();

    catchScope->BindParamScope(catchParamScope);
    auto body = catchClause->Body();
    HandleBlockStmt(body, catchScope);

    BindScopeNode(catchScope, catchClause);
}

void ScopesInitPhase::VisitVariableDeclaration(ir::VariableDeclaration *decl)
{
    if (auto *parameters = ir::DefaultParameterScope(decl)) {
        auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(Binder(), parameters);
        Iterate(decl);
        return;
    }
    Iterate(decl);
}

void ScopesInitPhase::VisitVariableDeclarator(ir::VariableDeclarator *varDecl)
{
    auto *declaration = varDecl->Parent()->AsVariableDeclaration();
    varDecl->ForEachBinding([&](ir::Identifier *binding) {
        auto name = binding->Name();
        if (binding->Variable() == nullptr && !name.Is(ERROR_LITERAL)) {
            auto var = Binder()->GetScope()->FindLocal(name, varbinder::ResolveBindingOptions::ALL_VARIABLES);
            if (var != nullptr) {
                Binder()->ThrowRedeclaration(binding->Start(), name, var->Declaration()->Type());
                return;
            }
        }

        auto [decl, var] = AddOrGetVarDecl(declaration, binding);
        binding->SetVariable(var);
        var->SetScope(Binder()->GetScope());
        var->AddFlag(varbinder::VariableFlags::LOCAL);
        decl->BindNode(binding);
    });
    Iterate(varDecl);
}

void ScopesInitPhase::VisitSwitchStatement(ir::SwitchStatement *switchStmt)
{
    CallNode(switchStmt->Discriminant());
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), switchStmt);
    BindScopeNode(localCtx.GetScope(), switchStmt);
    CallNode(switchStmt->Cases());
}

void ScopesInitPhase::VisitWhileStatement(ir::WhileStatement *whileStmt)
{
    CallNode(whileStmt->Test());
    auto lexicalScope = LexicalScopeCreateOrEnter<varbinder::LoopScope>(Binder(), whileStmt);
    BindScopeNode(lexicalScope.GetScope(), whileStmt);
    CallNode(whileStmt->Body());
}

void ScopesInitPhase::VisitStructDeclaration(ir::StructDeclaration *structDecl)
{
    LogDiagnostic(diagnostic::UNTRANSFORMED_STRUCT, structDecl->Start());
    // For multiple error report
    Iterate(structDecl);
    BindClassDefinition(structDecl->Definition());
}

void ScopesInitPhase::VisitClassDeclaration(ir::ClassDeclaration *classDecl)
{
    auto *def = classDecl->Definition();
    // A module publishes its immediate names. A namespace publishes its own
    // children when qualification or another declaration first needs them.
    if (def->IsGlobal() || !Binder()->CanDeferMembers(GetScope())) {
        Iterate(classDecl);
    }
    BindClassDefinition(def);
}

void ScopesInitPhase::VisitAnnotationDeclaration(ir::AnnotationDeclaration *annoDecl)
{
    // First check if there is any redefinition in the current scope
    const auto locStart = annoDecl->GetBaseName()->Start();
    const auto &annoName = annoDecl->GetBaseName()->Name();
    AddOrGetDecl<varbinder::AnnotationDecl>(Binder(), annoName, annoDecl, locStart, annoName, annoDecl);
    // Create and enter annotation scope
    auto annoCtx = LexicalScopeCreateOrEnter<varbinder::AnnotationScope>(Binder(), annoDecl);
    auto *classScope = annoCtx.GetScope();
    BindScopeNode(classScope, annoDecl);
    Iterate(annoDecl);
}

void ScopesInitPhase::VisitAnnotationUsage(ir::AnnotationUsage *annoUsage)
{
    auto annoCtx = LexicalScopeCreateOrEnter<varbinder::AnnotationParamScope>(Binder(), annoUsage);
    auto *curScope = annoCtx.GetScope();
    BindScopeNode(curScope, annoUsage);
    Iterate(annoUsage);
}

void ScopesInitPhase::VisitDoWhileStatement(ir::DoWhileStatement *doWhileStmt)
{
    auto lexicalScope = LexicalScopeCreateOrEnter<varbinder::LoopScope>(Binder(), doWhileStmt);
    BindScopeNode(lexicalScope.GetScope(), doWhileStmt);
    Iterate(doWhileStmt);
}

void ScopesInitPhase::VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl)
{
    const auto func = funcDecl->Function();
    if (!funcDecl->IsAnonymous()) {
        CreateFuncDecl(func);
    }
    Iterate(funcDecl);
}

void ScopesInitPhase::InitClassMembers(ir::ClassDefinition *classDef)
{
    CallNode(classDef->Ctor());
    for (auto *property : classDef->Body()) {
        CallNode(property);
    }
}

void ScopesInitPhase::LogDiagnostic(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &params,
                                    const lexer::SourcePosition &pos) const
{
    Binder()->GetContext()->diagnosticEngine->LogDiagnostic(kind, params, pos);
}

void ScopesInitPhase::CreateFuncDecl(ir::ScriptFunction *func)
{
    auto *id = func->Id();
    if (id->IsErrorPlaceHolder()) {
        return;
    }
    auto *binding = GetScope()->FindLocal(id->Name(), varbinder::ResolveBindingOptions::BINDINGS);
    if (binding == nullptr || binding->Declaration()->Node() != func) {
        binding = std::get<1>(Binder()->NewVarDecl<varbinder::FunctionDecl>(id->Start(), id->Name(), func));
    }
    id->SetVariable(binding);
}

void ScopesInitPhase::BindFunctionScopes(varbinder::FunctionScope *scope, varbinder::FunctionParamScope *paramScope)
{
    scope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(scope);
}

void ScopesInitPhase::BindClassDefinition(ir::ClassDefinition *classDef)
{
    if (classDef->IsGlobal()) {
        return;  // We handle it in ClassDeclaration
    }
    const auto locStart = classDef->Ident()->Start();
    const auto &className = classDef->Ident()->Name();
    if ((classDef->Modifiers() & ir::ClassDefinitionModifiers::CLASS_DECL) != 0U) {
        AddOrGetDecl<varbinder::ClassDecl>(Binder(), className, classDef, locStart, className, classDef);
    } else {
        AddOrGetDecl<varbinder::LetDecl>(Binder(), className, classDef, locStart, className, classDef);
    }
}

std::tuple<varbinder::Decl *, varbinder::Variable *> ScopesInitPhase::AddOrGetVarDecl(
    const ir::VariableDeclaration *declaration, const ir::Identifier *id)
{
    auto name = id->Name();
    auto scope = Binder()->GetScope();
    if (auto var = id->Variable(); var != nullptr) {
        if (!name.Is(ERROR_LITERAL) &&
            (scope->FindLocal(name, varbinder::ResolveBindingOptions::ALL_VARIABLES) == nullptr)) {
            var = scope->AddDecl(Allocator(), var->Declaration());
        }
        return {var->Declaration(), var};
    }

    if (name.Is(ERROR_LITERAL)) {
        name = compiler::GenName(Binder()->GetContext()).View();
    } else {
        if (auto var = scope->FindLocal(name, varbinder::ResolveBindingOptions::ALL_VARIABLES); var != nullptr) {
            ES2PANDA_ASSERT(Binder()->GetContext()->diagnosticEngine->IsAnyError());
            return {var->Declaration(), var};
        }
    }

    using Kind = ir::VariableDeclaration::VariableDeclarationKind;
    switch (declaration->Kind()) {
        case Kind::LET:
        case Kind::VAR:
            return Binder()->NewVarDecl<varbinder::LetDecl>(id->Start(), name);
        case Kind::CONST:
            return Binder()->NewVarDecl<varbinder::ConstDecl>(id->Start(), name);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

void ScopesInitPhase::VisitTSTypeParameterDeclaration(ir::TSTypeParameterDeclaration *paramDecl)
{
    BindScopeNode(Binder()->GetScope()->AsLocalScope(), paramDecl);
    Iterate(paramDecl);
}

void ScopesInitPhase::RunExternalNode(ir::AstNode *node, varbinder::Binder *binder)
{
    if (node != nullptr) {
        // Generated syntax can carry a source range from a different module.
        // The target scope determines where its names are bound.
        auto *program = binder->GetScope()->DeclaringProgram();
        ES2PANDA_ASSERT(program != nullptr);
        RunExternalNode(node, program);
    }
}

void ScopesInitPhase::RunExternalNode(ir::AstNode *node, parser::Program *ctx)
{
    auto scopesPhase = ScopesInitPhase();
    scopesPhase.SetProgram(ctx);
    scopesPhase.mode_ = Mode::GENERATED;
    scopesPhase.CallNode(node);
}

void ScopesInitPhase::InitClassDeclaration(ir::ClassDeclaration *declaration, parser::Program *program)
{
    ScopesInitPhase phase;
    phase.SetProgram(program);
    phase.VisitClassDeclaration(declaration);
}

void ScopesInitPhase::LoadDeclaration(varbinder::ClassScope *scope, util::StringView name)
{
    auto *node = scope->Node();
    if (node == nullptr || !node->IsClassDefinition() || !node->AsClassDefinition()->IsModule()) {
        return;
    }
    auto *program = scope->DeclaringProgram();
    auto *index = program->Declarations();
    if (index == nullptr || index->pending.empty()) {
        return;
    }
    auto *owner = node->AsClassDefinition();
    auto *binder = program->Binder();
    auto *ctx = binder->GetContext();
    std::string qualified;
    if (owner->IsNamespaceTransformed()) {
        if (owner->InternalName().Empty()) {
            return;
        }
        qualified = owner->InternalName().Utf8().substr(program->ModuleName().size() + 1U);
        qualified += '.';
        qualified += name.Utf8();
    }
    auto key = qualified.empty() ? name.Utf8() : std::string_view(qualified);
    auto *unit = ctx->parser->ParseDeclarationUnit(program, key, owner->IsNamespaceTransformed());
    if (unit == nullptr) {
        return;
    }
    varbinder::GlobalScopeContext global(binder, program);
    auto lexical = varbinder::LexicalScope<varbinder::ClassScope>::Enter(binder, scope);
    unit->SetScope(program->GlobalScope());
    SyntaxLowering::LowerDeclarationUnit(ctx, unit);
    auto *part = GlobalClassHandler(ctx, program).LowerDeclarationUnit(unit, owner);
    ScopesInitPhase phase;
    phase.SetProgram(program);
    phase.mode_ = Mode::IMPORTED_TYPE;
    auto install = [&](auto &members) {
        bool hasEnum = false;
        for (auto *decl : members) {
            phase.CallNode(decl);
            hasEnum |= decl->IsTSEnumDeclaration();
            if (owner->IsGlobal()) {
                phase.AddGlobalDeclaration(decl);
            }
        }
        // The normal enum pass ran before this unit existed. It needs the
        // enum's lexical scope and installs the generated class in its place.
        if (hasEnum) {
            EnumLoweringPhase::LowerDeclarationUnit(program, part != nullptr ? static_cast<ir::AstNode *>(part) : unit);
        }
        for (auto *decl : members) {
            if (decl->IsClassDeclaration() || decl->IsTSInterfaceDeclaration() || decl->IsTSTypeAliasDeclaration() ||
                decl->IsAnnotationDeclaration()) {
                binder->ResolveReference(decl);
            }
        }
    };
    if (part != nullptr) {
        install(part->Body());
    } else {
        install(unit->Statements());
    }
}

void ScopesInitPhase::InitImportedType(ir::AstNode *declaration, parser::Program *program)
{
    ScopesInitPhase phase;
    phase.SetProgram(program);
    phase.mode_ = Mode::IMPORTED_TYPE;
    if (declaration->IsClassDefinition()) {
        phase.VisitClassDefinition(declaration->AsClassDefinition());
    } else {
        phase.InitInterfaceScope(declaration->AsTSInterfaceDeclaration());
    }
}

void ScopesInitPhase::InitImportedMembers(ir::AstNode *declaration, parser::Program *program)
{
    ScopesInitPhase phase;
    phase.SetProgram(program);
    phase.mode_ = Mode::IMPORTED_TYPE;
    if (declaration->IsClassDefinition()) {
        phase.InitClassMembers(declaration->AsClassDefinition());
    } else {
        phase.CallNode(declaration->AsTSInterfaceDeclaration()->Body());
    }
}

void ScopesInitPhase::InitMethodBody(ir::ScriptFunction *function, parser::Program *program)
{
    ScopesInitPhase phase;
    phase.SetProgram(program);
    auto *block = function->Body()->AsBlockStatement();
    ES2PANDA_ASSERT(block->Scope() == nullptr && function->Scope() == phase.GetScope());
    block->SetScope(function->Scope());
    phase.Iterate(block);
}

bool ScopesInitPhase::Perform()
{
    ES2PANDA_ASSERT(Context()->parserProgram->Binder()->TopScope() == nullptr);

    auto runIfNecessary = [this](auto *program) {
        if (program->IsASTLowered()) {
            return;
        }
        program->Binder()->InitTopScope();
        AddGlobalToBinder(program);
        BindScopeNode(program->Binder()->GetScope(), program->Ast());
        ES2PANDA_ASSERT(program->GlobalClass() != nullptr);
        SetProgram(program);
        ES2PANDA_ASSERT(program->Ast() != nullptr);
        HandleModule(program->Ast());
    };

    using Kind = util::ModuleKind;
    Context()->parserProgram->GetExternalDecls()->Visit<false, Kind::MODULE, Kind::SOURCE_DECL, Kind::CACHE_DECL>(
        runIfNecessary);

    runIfNecessary(Context()->parserProgram);
    return true;
}

void ScopesInitPhase::VisitBlockExpression(ir::BlockExpression *blockExpr)
{
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), blockExpr);
    if (blockExpr->Scope() == nullptr) {
        BindScopeNode(GetScope(), blockExpr);
    }
    Iterate(blockExpr);
}

void ScopesInitPhase::VisitClassStaticBlock(ir::ClassStaticBlock *staticBlock)
{
    const auto func = staticBlock->Function();

    {
        auto funcParamCtx = (func->Scope() == nullptr)
                                ? varbinder::LexicalScope<varbinder::FunctionParamScope>(Binder())
                                : varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(
                                      // CC-OFFNXT(G.FMT.06-CPP) project code style
                                      Binder(), func->Scope()->ParamScope());
        auto *funcParamScope = funcParamCtx.GetScope();
        auto funcCtx = LexicalScopeCreateOrEnter<varbinder::FunctionScope>(Binder(), func);
        auto *funcScope = funcCtx.GetScope();

        func->Body()->AsBlockStatement()->SetScope(funcScope);
        BindScopeNode(funcScope, func);
        funcParamScope->BindNode(func);
        BindFunctionScopes(funcScope, funcParamScope);
        Iterate(func->Body()->AsBlockStatement());
    }

    auto classCtx = varbinder::LexicalScope<varbinder::LocalScope>::Enter(
        Binder(), Binder()->GetScope()->AsClassScope()->StaticMethodScope());

    if (func->Id()->Variable() != nullptr) {
        return;
    }

    varbinder::Variable *var;
    if (var = Binder()->GetScope()->FindLocal(func->Id()->Name(), varbinder::ResolveBindingOptions::STATIC_METHODS);
        var == nullptr) {
        var = std::get<1>(
            Binder()->NewVarDecl<varbinder::FunctionDecl>(func->Id()->Start(), func->Id()->Name(), staticBlock));
        var->AddFlag(varbinder::VariableFlags::METHOD);
    }

    func->Id()->SetVariable(var);
}

void ScopesInitPhase::VisitImportNamespaceSpecifier(ir::ImportNamespaceSpecifier *spec)
{
    auto *local = spec->Local();
    if (local == nullptr || local->Variable() != nullptr) {
        return;
    }
    if (auto *target = Binder()->GetExternalProgram(spec->Parent()->AsImportDeclaration())) {
        local->SetVariable(InstallModuleAlias(Binder(), local->Name(), spec, target));
    }
}

void ScopesInitPhase::VisitImportSpecifier(ir::ImportSpecifier *importSpec)
{
    Iterate(importSpec);
}

// Both names declare the same method. Looking up the function spelling before
// installation can select a method in an outer class or the prelude.
static void BindMethodName(ir::MethodDefinition *method, varbinder::Variable *variable)
{
    ES2PANDA_ASSERT(method->Id() != nullptr);
    method->Id()->SetVariable(variable);
    if (auto *id = method->Function()->Id()) {
        id->SetVariable(variable);
    }
}

static void AddOverload(ir::MethodDefinition *overload, varbinder::Variable *variable) noexcept
{
    auto *currentNode = variable->Declaration()->Node();
    currentNode->AsMethodDefinition()->AddOverload(overload);
    BindMethodName(overload, variable);
}

static bool IsAccessorForField(const ir::MethodDefinition *method, const ir::AstNode *declaration)
{
    return declaration->IsClassProperty() && method->OriginalNode() == declaration &&
           (method->IsGetter() || method->IsSetter());
}

void ScopesInitPhase::DeclareClassMethod(ir::MethodDefinition *method)
{
    ES2PANDA_ASSERT(Binder()->GetScope()->IsClassScope() && method->AsMethodDefinition()->Function() != nullptr);

    if (method->BridgeDeclaration() != nullptr) {
        // Runtime adapters have real declarations and checked bodies, but do
        // not enter source lookup or mutate the source method's overload group.
        auto *name = method->Id();
        auto *declaration = Allocator()->New<varbinder::FunctionDecl>(name->Name(), method);
        auto *variable = Allocator()->New<varbinder::LocalVariable>(declaration, varbinder::VariableFlags::METHOD);
        variable->SetScope(Binder()->GetScope());
        BindMethodName(method, variable);
        return;
    }

    if ((method->AsMethodDefinition()->Function()->Flags() & ir::ScriptFunctionFlags::OVERLOAD) != 0) {
        return;
    }

    const auto methodName = method->Id();
    ES2PANDA_ASSERT(methodName != nullptr);
    auto *const clsScope = Binder()->GetScope()->AsClassScope();
    auto options =
        method->HasAnyModifier(ir::ModifierFlags::STATIC)
            ? varbinder::ResolveBindingOptions::STATIC_VARIABLES | varbinder::ResolveBindingOptions::STATIC_DECLARATION
            : varbinder::ResolveBindingOptions::VARIABLES | varbinder::ResolveBindingOptions::DECLARATION;
    auto variable = clsScope->FindLocal(methodName->Name(), options | varbinder::ResolveBindingOptions::TYPE_ALIASES);
    auto *previous = variable == nullptr ? nullptr : variable->Declaration()->Node();
    bool accessor = previous != nullptr && previous->IsMethodDefinition() &&
                    previous->AsMethodDefinition()->Function()->IsGetterOrSetter();
    if (previous != nullptr && !accessor && !IsAccessorForField(method, previous)) {
        Binder()->ThrowRedeclaration(methodName->Start(), methodName->Name(), variable->Declaration()->Type());
    }

    varbinder::LocalScope *targetScope {};
    if (method->HasAnyModifier(ir::ModifierFlags::STATIC) || method->IsConstructor()) {
        targetScope = clsScope->StaticMethodScope();
    } else {
        targetScope = clsScope->InstanceMethodScope();
    }
    auto *found = targetScope->FindLocal(methodName->Name(), varbinder::ResolveBindingOptions::BINDINGS);

    MaybeAddOverload(method, methodName, found, clsScope, targetScope);
}

void ScopesInitPhase::MaybeAddOverload(ir::MethodDefinition *method, ir::Identifier *methodName,
                                       varbinder::Variable *found, varbinder::ClassScope *clsScope,
                                       varbinder::LocalScope *targetScope)
{
    if (found == nullptr) {
        auto classCtx = varbinder::LexicalScope<varbinder::LocalScope>::Enter(Binder(), targetScope);

        auto *var = methodName->Variable();
        if (var == nullptr) {
            var = std::get<1>(
                Binder()->NewVarDecl<varbinder::FunctionDecl>(methodName->Start(), methodName->Name(), method));
            var->SetScope(clsScope);
            if (targetScope == clsScope->StaticMethodScope()) {
                var->AddFlag(varbinder::VariableFlags::STATIC);
            }
            var->AddFlag(varbinder::VariableFlags::METHOD);
        }
        BindMethodName(method, var);
        for (auto *overload : method->Overloads()) {
            ES2PANDA_ASSERT(overload->Id() != nullptr && overload->Function()->IsOverload());
            BindMethodName(overload, var);
            overload->SetParent(var->Declaration()->Node());
        }
    } else {
        if (methodName->Name().Is(compiler::Signatures::MAIN) && method->Parent()->IsClassDefinition() &&
            method->Parent()->AsClassDefinition()->IsGlobal()) {
            LogDiagnostic(diagnostic::OVERLOADED_MAIN, methodName->Start());
        }
        ES2PANDA_ASSERT(method->Function() != nullptr &&
                        (method->Function()->Flags() & ir::ScriptFunctionFlags::OVERLOAD) == 0U);

        if (method->Function()->IsInterfaceProperty() && method->IsGetter()) {
            // A generated pair represents one property. Report the conflict
            // once, at whichever declaration was written second.
            auto *previous = found->Declaration()->Node()->AsMethodDefinition()->Id();
            auto pos = previous->Start().index > methodName->Start().index ? previous->Start() : methodName->Start();
            Binder()->ThrowRedeclaration(pos, methodName->Name(), varbinder::DeclType::FUNC);
        }
        if (mode_ == Mode::IMPORTED_TYPE) {
            // The producer has checked the group. Link its signatures without
            // changing the parsed member list or reparenting syntax during checking.
            ES2PANDA_ASSERT(method->Overloads().empty());
            found->Declaration()->Node()->AsMethodDefinition()->LinkOverload(method);
            BindMethodName(method, found);
            return;
        }
        AddOverload(method, found);

        // default params overloads
        for (auto *overload : method->Overloads()) {
            ES2PANDA_ASSERT((overload->Function()->Flags() & ir::ScriptFunctionFlags::OVERLOAD) != 0U);
            AddOverload(overload, found);
        }
        method->ClearOverloads();
    }
}

void ScopesInitPhase::VisitReExportDeclaration(ir::ReExportDeclaration *reExport)
{
    auto *edge = reExport->Import();
    if (!edge->IsValid()) {
        return;
    }
    // A namespace re-export has a declaration for downstream lookup, but
    // does not introduce a lexical binding in the forwarding module.
    for (auto *spec : edge->Specifiers()) {
        if (!spec->IsImportNamespaceSpecifier()) {
            continue;
        }
        auto *id = spec->AsImportNamespaceSpecifier()->Local();
        if (id == nullptr || id->Variable() != nullptr) {
            continue;
        }
        if (auto *target = Binder()->GetExternalProgram(edge)) {
            id->SetVariable(ModuleAlias(Binder(), id->Name(), spec, target));
        }
    }
}

void ScopesInitPhase::VisitParameterExpression(ir::ParameterExpression *paramExpr)
{
    auto *const var = Binder()->AddParamDecl(paramExpr);
    paramExpr->SetVariable(var);
    var->AddFlag(varbinder::VariableFlags::INITIALIZED);

    {
        auto signature = varbinder::LexicalScope<varbinder::Scope>::Enter(Binder(), GetScope()->Parent());
        CallNode(paramExpr->TypeAnnotation());
        CallNodeAnnotations(paramExpr);
    }
    CallNode(paramExpr->Initializer());
}

void ScopesInitPhase::VisitTSEnumMember(ir::TSEnumMember *enumMember)
{
    auto ident = enumMember->Key()->AsIdentifier();
    if (ident->Variable() != nullptr) {
        return;
    }

    auto const &name = ident->Name();
    varbinder::Variable *var = nullptr;

    if (var = Binder()->GetScope()->FindLocal(name, varbinder::ResolveBindingOptions::STATIC_VARIABLES);
        var == nullptr) {
        varbinder::Decl *decl = nullptr;
        std::tie(decl, var) = Binder()->NewVarDecl<varbinder::ReadonlyDecl>(ident->Start(), name);
        var->SetScope(Binder()->GetScope());
        var->AddFlag(varbinder::VariableFlags::STATIC);
        decl->BindNode(enumMember);
    } else {
        Binder()->ThrowRedeclaration(ident->Start(), name, var->Declaration()->Type());
    }

    ident->SetVariable(var);
    Iterate(enumMember);
}

void ScopesInitPhase::VisitMethodDefinition(ir::MethodDefinition *method)
{
    ES2PANDA_ASSERT(method->Function() != nullptr);
    if (method->Function()->Scope() != nullptr) {
        return;
    }

    auto *curScope = Binder()->GetScope();
    const auto methodName = method->Id();
    ES2PANDA_ASSERT(methodName != nullptr);
    auto const options = method->HasAnyModifier(ir::ModifierFlags::STATIC)
                             ? varbinder::ResolveBindingOptions::ALL_STATIC
                             : varbinder::ResolveBindingOptions::ALL_NON_STATIC;
    auto *existing = curScope->FindLocal(methodName->Name(), options);
    // Bridges have no source binding. Their runtime descriptors are checked
    // by the bridge phase, even when a field has the same source name.
    if (method->BridgeDeclaration() == nullptr && existing != nullptr && !existing->Declaration()->IsFunctionDecl() &&
        !IsAccessorForField(method, existing->Declaration()->Node())) {
        Binder()->ThrowRedeclaration(methodName->Start(), methodName->Name(), varbinder::DeclType::FUNC);
    }

    auto result = curScope->FindLocal(methodName->Name(), varbinder::ResolveBindingOptions::ALL_DECLARATION);
    if (result != nullptr) {
        Binder()->ThrowLocalRedeclaration(methodName->Start(), result->Name());
    }

    // Imported enum methods can have generated bodies. Their signatures
    // follow the same first-use rule as methods written in a declaration.
    bool const imported = mode_ != Mode::GENERATED && Binder()->CanDeferMembers(curScope);
    if (!imported) {
        Iterate(method);
    }
    DeclareClassMethod(method);
}

void ScopesInitPhase::VisitFunctionType(ir::FunctionType *funcType)
{
    if (funcType->Scope() == nullptr) {
        auto *parameters = HandleFunctionSig(funcType->TypeParams(), funcType->Params(), funcType->ReturnType());
        BindScopeNode(parameters, funcType);
        CallNodeAnnotations(funcType);
    }
}

void ScopesInitPhase::VisitNewClassInstanceExpression(ir::NewClassInstanceExpression *newClassExpr)
{
    CallNode(newClassExpr->GetArguments());
    CallNode(newClassExpr->GetTypeRef());
}

void ScopesInitPhase::VisitTSTypeParameter(ir::TSTypeParameter *typeParam)
{
    if (typeParam->Name()->Variable() != nullptr) {
        return;
    }
    auto [decl, var] =
        Binder()->NewVarDecl<varbinder::TypeParameterDecl>(typeParam->Name()->Start(), typeParam->Name()->Name());
    typeParam->Name()->SetVariable(var);
    var->SetScope(Binder()->GetScope());
    var->AddFlag(varbinder::VariableFlags::TYPE_PARAMETER);
    decl->BindNode(typeParam);
    Iterate(typeParam);
}

void ScopesInitPhase::VisitTSInterfaceDeclaration(ir::TSInterfaceDeclaration *interfaceDecl)
{
    if (!Binder()->CanDeferMembers(GetScope())) {
        InitInterfaceScope(interfaceDecl);
    }
    auto name = interfaceDecl->Id()->Name();
    AddOrGetDecl<varbinder::InterfaceDecl>(Binder(), name, interfaceDecl, interfaceDecl->Start(), name, interfaceDecl);
}

void ScopesInitPhase::InitInterfaceScope(ir::TSInterfaceDeclaration *decl)
{
    auto typeParamsCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), decl->TypeParams());
    CallNode(decl->TypeParams());
    CallNode(decl->Extends());
    using Members = varbinder::ClassScope::Members;
    auto localScope = LexicalScopeCreateOrEnter<varbinder::ClassScope>(
        Binder(), decl, mode_ == Mode::IMPORTED_TYPE ? Members::DEFERRED : Members::EAGER);
    if (mode_ != Mode::IMPORTED_TYPE) {
        CallNode(decl->Body());
    }
    CallNodeAnnotations(decl);
    BindScopeNode(localScope.GetScope(), decl);
}

void ScopesInitPhase::VisitTSEnumDeclaration(ir::TSEnumDeclaration *enumDecl)
{
    {
        const auto enumCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), enumDecl);
        BindScopeNode(enumCtx.GetScope(), enumDecl);
        Iterate(enumDecl);
    }
    auto name = enumDecl->Key()->Name();
    AddOrGetDecl<varbinder::EnumLiteralDecl>(Binder(), name, enumDecl, enumDecl->Key()->Start(), name, enumDecl);
}

void ScopesInitPhase::VisitTSTypeAliasDeclaration(ir::TSTypeAliasDeclaration *typeAlias)
{
    AddOrGetDecl<varbinder::TypeAliasDecl>(Binder(), typeAlias->Id()->Name(), typeAlias, typeAlias->Id()->Start(),
                                           typeAlias->Id()->Name(), typeAlias);
    auto typeParamsCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), typeAlias->TypeParams());
    Iterate(typeAlias);
}

void ScopesInitPhase::AddGlobalToBinder(parser::Program *program)
{
    ES2PANDA_ASSERT(program->GlobalClass() != nullptr);
    auto globalId = program->GlobalClass()->Ident();
    if (globalId->Variable() != nullptr) {
        return;
    }

    auto start = globalId->Start();
    auto name = globalId->Name();
    auto *varBinder = program->Binder();
    auto [decl2, var] = varBinder->NewVarDecl<varbinder::ClassDecl>(start, name);

    auto classCtx = LexicalScopeCreateOrEnter<varbinder::ClassScope>(program->Binder(), program->GlobalClass());
    classCtx.GetScope()->BindNode(program->GlobalClass());
    program->GlobalClass()->SetScope(classCtx.GetScope());

    auto *classDecl = program->GlobalClass()->Parent();
    decl2->BindNode(classDecl);
    globalId->SetVariable(var);
}

void ScopesInitPhase::HandleModule(ir::BlockStatement *script)
{
    for (auto decl : script->Statements()) {
        if (decl->IsImportDeclaration() || decl->IsReExportDeclaration()) {
            CallNode(decl);
        } else {
            auto classCtx =
                varbinder::LexicalScope<varbinder::ClassScope>::Enter(Binder(), Program()->GlobalClassScope());
            CallNode(decl);
        }
    }
    auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>::Enter(Binder(), Program()->GlobalClassScope());

    for (auto decl : script->Statements()) {
        AddGlobalDeclaration(decl);
    }
}

void ScopesInitPhase::VisitFunctionExpression(ir::FunctionExpression *funcExpr)
{
    Iterate(funcExpr);
}

static void FilterOverloads(ArenaVector<ir::AstNode *> &body)
{
    auto overload = [](ir::AstNode *member) {
        return member->IsMethodDefinition() && member->AsMethodDefinition()->Function()->IsOverload();
    };
    body.erase(std::remove_if(body.begin(), body.end(), overload), body.end());
}

void ScopesInitPhase::VisitClassDefinition(ir::ClassDefinition *classDef)
{
    if (classDef->IsGlobal()) {
        ParseGlobalClass(classDef);
        return;
    }
    auto typeParamsCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), classDef->TypeParams());
    CallNode(classDef->TypeParams());
    using Members = varbinder::ClassScope::Members;
    bool const defer = mode_ == Mode::IMPORTED_TYPE && !classDef->IsNamespaceTransformed();
    auto classCtx = LexicalScopeCreateOrEnter<varbinder::ClassScope>(
        Binder(), classDef, defer ? Members::DEFERRED : Members::EAGER);

    CallNode(classDef->Super());
    CallNode(classDef->SuperTypeParams());
    CallNodeAnnotations(classDef);
    CallNode(classDef->Implements());
    if (!defer) {
        InitClassMembers(classDef);
    }
    if (mode_ != Mode::IMPORTED_TYPE) {
        FilterOverloads(classDef->BodyForUpdate());
    }
    auto *classScope = classCtx.GetScope();
    BindScopeNode(classScope, classDef);
}

void ScopesInitPhase::VisitTSInterfaceBody(ir::TSInterfaceBody *interfBody)
{
    // Explicit methods lead an overload group, even when a property with
    // the same name appears first in source. Bind each method exactly once.
    for (bool generated : {false, true}) {
        for (auto *member : interfBody->Body()) {
            bool const property = member->IsMethodDefinition() &&
                                  member->AsMethodDefinition()->Function()->IsInterfaceProperty();
            if (generated == property) {
                CallNode(member);
            }
        }
    }
    if (mode_ != Mode::IMPORTED_TYPE) {
        FilterOverloads(interfBody->Body());
    }
}

void ScopesInitPhase::VisitClassProperty(ir::ClassProperty *classProp)
{
    const auto name = classProp->Key()->AsIdentifier()->Name();

    ES2PANDA_ASSERT(!classProp->IsClassStaticBlock());

    if (classProp->HasAnyModifier(ir::ModifierFlags::CONST)) {
        AddOrGetDecl<varbinder::ConstDecl>(Binder(), name, classProp, classProp->Key()->Start(), name, classProp);
    } else if (classProp->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        AddOrGetDecl<varbinder::ReadonlyDecl>(Binder(), name, classProp, classProp->Key()->Start(), name, classProp);
    } else {
        AddOrGetDecl<varbinder::LetDecl>(Binder(), name, classProp, classProp->Key()->Start(), name, classProp);
    }
    // Annotation parameters also use ClassProperty, but belong to an annotation scope.
    if (GetScope()->IsClassScope() && mode_ != Mode::GENERATED && Binder()->CanDeferMembers(GetScope())) {
        auto *variable = classProp->Id()->Variable();
        ES2PANDA_ASSERT(variable != nullptr || Binder()->GetContext()->diagnosticEngine->IsAnyError());
        if (variable != nullptr) {
            variable->AddFlag(varbinder::VariableFlags::DEFERRED_FIELD);
        }
        return;
    }
    Iterate(classProp);
}

void ScopesInitPhase::ParseGlobalClass(ir::ClassDefinition *global)
{
    for (auto *decl : global->Body()) {
        CallNode(decl);
    }
    CallNodeAnnotations(global);
    FilterOverloads(global->BodyForUpdate());
}

void ScopesInitPhase::AddGlobalDeclaration(ir::AstNode *node)
{
    ir::Identifier *ident = nullptr;
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_DECLARATION: {
            auto def = node->AsClassDeclaration()->Definition();
            if (def->IsGlobal()) {
                return;
            }
            ident = def->Ident();
            break;
        }
        case ir::AstNodeType::ANNOTATION_DECLARATION: {
            ident = node->AsAnnotationDeclaration()->GetBaseName();
            break;
        }
        case ir::AstNodeType::STRUCT_DECLARATION: {
            ident = node->AsStructDeclaration()->Definition()->Ident();
            break;
        }
        case ir::AstNodeType::TS_INTERFACE_DECLARATION: {
            ident = node->AsTSInterfaceDeclaration()->Id();
            break;
        }
        case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION: {
            ident = node->AsTSTypeAliasDeclaration()->Id();
            break;
        }
        default: {
            break;
        }
    }
    if (ident != nullptr && ident->Variable() != nullptr) {
        Binder()->TopScope()->InsertBinding(ident->Name(), ident->Variable());
    }
}

}  // namespace ark::es2panda::compiler
