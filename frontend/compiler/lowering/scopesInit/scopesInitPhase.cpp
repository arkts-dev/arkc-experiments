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

#include "compiler/lowering/scopesInit/savedBindingsCtx.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/functionType.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/expression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/updateExpression.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importDefaultSpecifier.h"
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
#include "ir/statements/labelledStatement.h"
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
#include "ir/ts/tsModuleBlock.h"
#include "ir/ts/tsModuleDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "util/helpers.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::compiler {

template <typename T>
static varbinder::LexicalScope<T> LexicalScopeCreateOrEnter(varbinder::Binder *varBinder, ir::AstNode *ast)
{
    if (ast != nullptr && ast->Scope() != nullptr) {
        return varbinder::LexicalScope<T>::Enter(varBinder, reinterpret_cast<T *>(ast->Scope()));
    }
    return varbinder::LexicalScope<T>(varBinder);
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

static void BindLabelContinuation(ir::AstNode *node, ir::LoopStatement const *target)
{
    if (auto *parent = node->Parent(); parent != nullptr && parent->IsLabelledStatement()) {
        parent->AsLabelledStatement()->SetContinueTarget(target);
    }
}

void ScopesInitPhase::VisitScriptFunction(ir::ScriptFunction *scriptFunction)
{
    if (auto *const id = scriptFunction->Id(); id != nullptr && id->Variable() == nullptr) {
        auto const *const curScope = Binder()->GetScope();
        auto const &functionName = id->Name();
        auto const res =
            curScope->Find(functionName, scriptFunction->HasAnyModifier(ir::ModifierFlags::STATIC) ? varbinder::ResolveBindingOptions::STATIC_METHODS
                                                                    : varbinder::ResolveBindingOptions::METHODS);
        if (res.variable != nullptr && res.variable->Declaration()->IsFunctionDecl()) {
            id->SetVariable(res.variable);
        }
    }

    HandleFunction(scriptFunction);
}

void ScopesInitPhase::VisitBlockStatement(ir::BlockStatement *blockStmt)
{
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), blockStmt);
    HandleBlockStmt(blockStmt, GetScope());
}

void ScopesInitPhase::VisitImportDeclaration(ir::ImportDeclaration *importDeclaration)
{
    ImportDeclarationContext importCtx(Binder());
    Iterate(importDeclaration);
    importCtx.BindImportDecl(importDeclaration);
}

varbinder::FunctionParamScope *ScopesInitPhase::HandleFunctionSig(ir::TSTypeParameterDeclaration *typeParams,
                                                                  const ArenaVector<ir::Expression *> &params,
                                                                  ir::TypeNode *returnType)
{
    auto typeParamsCtx = varbinder::LexicalScope<varbinder::LocalScope>(Binder());
    CallNode(typeParams);

    auto lexicalScope = varbinder::LexicalScope<varbinder::FunctionParamScope>(Binder());
    CallFuncParams(params);
    CallNode(returnType);

    return lexicalScope.GetScope();
}

static bool HasExtensionReceiver(ir::ScriptFunction const *function)
{
    if (!function->HasReceiver()) {
        return false;
    }
    auto *expression = function->Parent();
    auto *declaration = expression != nullptr ? expression->Parent() : nullptr;
    return function->IsArrow() || (declaration != nullptr && declaration->IsMethodDefinition() &&
                                   declaration->AsMethodDefinition()->IsExtensionMethod());
}

static void LowerExtensionReceiverReferences(ir::AstNode *root, ArenaAllocator *allocator)
{
    root->TransformChildren([allocator](ir::AstNode *node) -> ir::AstNode * {
        if (node == nullptr || node->IsClassDefinition()) {
            return node;
        }
        if (node->IsScriptFunction()) {
            auto *nested = node->AsScriptFunction();
            // An ordinary arrow inherits the receiver. A method, including
            // one in an object literal, and an arrow with its own receiver
            // start a different binding scope.
            auto *expression = nested->Parent();
            auto *declaration = expression != nullptr ? expression->Parent() : nullptr;
            bool const objectMethod = declaration != nullptr && declaration->IsProperty() &&
                                      declaration->AsProperty()->IsMethod();
            if (!nested->IsArrow() || nested->HasReceiver() || objectMethod) {
                return node;
            }
        }
        if (node->IsThisExpression()) {
            auto *parent = node->Parent();
            if ((parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == node) ||
                (parent->IsUpdateExpression() && parent->AsUpdateExpression()->Argument() == node)) {
                return node;
            }
            auto *reference = allocator->New<ir::Identifier>(varbinder::Binder::MANDATORY_PARAM_THIS, allocator);
            reference->SetParent(parent);
            reference->SetRange(node->Range());
            return reference;
        }
        LowerExtensionReceiverReferences(node, allocator);
        return node;
    });
}

void ScopesInitPhase::HandleFunction(ir::ScriptFunction *function)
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

    if (function->Body() != nullptr && HasExtensionReceiver(function)) {
        LowerExtensionReceiverReferences(function, Allocator());
    }
    if (function->Body() != nullptr && function->Body()->IsBlockStatement()) {
        HandleBlockStmt(function->Body()->AsBlockStatement(), functionScope);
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
    BindLabelContinuation(forUpdateStmt, forUpdateStmt);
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
    BindLabelContinuation(forOfStmt, forOfStmt);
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
        auto *const var = Binder()->AddParamDecl(param, false);
        if (param->IsIdentifier()) {
            var->SetScope(catchParamScope);
            param->AsIdentifier()->SetVariable(var);
        }
    }

    // Catch Clause is scope bearer
    catchParamScope->BindNode(catchClause);

    auto catchCtx = LexicalScopeCreateOrEnter<varbinder::CatchScope>(Binder(), catchClause);
    auto *catchScope = catchCtx.GetScope();

    catchScope->AssignParamScope(catchParamScope);
    auto body = catchClause->Body();
    HandleBlockStmt(body, catchScope);

    BindScopeNode(catchScope, catchClause);
}

void ScopesInitPhase::VisitVariableDeclarator(ir::VariableDeclarator *varDecl)
{
    auto init = varDecl->Id();
    std::vector<ir::Identifier *> bindings = util::Helpers::CollectBindingNames(Binder(), init);
    for (auto *binding : bindings) {
        auto name = binding->Name();
        if (binding->Variable() == nullptr && !name.Is(ERROR_LITERAL)) {
            auto var = Binder()->GetScope()->FindLocal(name, varbinder::ResolveBindingOptions::ALL_VARIABLES);
            if (var != nullptr) {
                Binder()->ThrowRedeclaration(binding->Start(), name, var->Declaration()->Type());
                continue;
            }
        }

        auto [decl, var] = AddOrGetVarDecl(varDecl->Flag(), binding);
        BindVarDecl(binding, init, decl, var);
    }
    Iterate(varDecl);
}

void ScopesInitPhase::VisitSwitchStatement(ir::SwitchStatement *switchStmt)
{
    CallNode(switchStmt->Discriminant());
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), switchStmt);
    BindLabelContinuation(switchStmt, nullptr);
    BindScopeNode(localCtx.GetScope(), switchStmt);
    CallNode(switchStmt->Cases());
}

void ScopesInitPhase::VisitWhileStatement(ir::WhileStatement *whileStmt)
{
    CallNode(whileStmt->Test());
    auto lexicalScope = LexicalScopeCreateOrEnter<varbinder::LoopScope>(Binder(), whileStmt);
    BindLabelContinuation(whileStmt, whileStmt);
    BindScopeNode(lexicalScope.GetScope(), whileStmt);
    CallNode(whileStmt->Body());
}

void ScopesInitPhase::VisitStructDeclaration(ir::StructDeclaration *structDecl)
{
    LogDiagnostic(diagnostic::UNEXPECTED_STRUCT, structDecl->Start());
    // For multiple error report
    Iterate(structDecl);
    BindClassDefinition(structDecl->Definition());
}

void ScopesInitPhase::VisitClassDeclaration(ir::ClassDeclaration *classDecl)
{
    Iterate(classDecl);
    BindClassDefinition(classDecl->Definition());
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
    BindLabelContinuation(doWhileStmt, doWhileStmt);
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

void ScopesInitPhase::VisitExportNamedDeclaration(ir::ExportNamedDeclaration *exportDecl)
{
    if (exportDecl->Decl() != nullptr) {
        ExportDeclarationContext exportDeclCtx(Binder());
        Iterate(exportDecl);
        exportDeclCtx.BindExportDecl(exportDecl);
    } else {
        varbinder::ModuleScope::ExportDeclList exportDecls(program_->Allocator()->Adapter());

        for (auto *spec : exportDecl->Specifiers()) {
            auto *decl = AddOrGetDecl<varbinder::ExportDecl>(Binder(), spec->Local()->Name(), spec, exportDecl->Start(),
                                                             spec->Exported()->Name(), spec->Local()->Name(), spec);
            exportDecls.push_back(decl);
        }
        Binder()->GetScope()->AsModuleScope()->AddExportDecl(exportDecl, std::move(exportDecls));
    }
}

void ScopesInitPhase::CallFuncParams(const ArenaVector<ir::Expression *> &params)
{
    // NOTE: extract params to separate class
    for (auto *param : params) {
        if (!param->IsParameterExpression()) {
            Binder()->AddParamDecl(param);
        }
    }
    CallNode(params);
}

void ScopesInitPhase::IterateNoTParams(ir::ClassDefinition *classDef)
{
    CallNode(classDef->Super());
    CallNode(classDef->SuperTypeParams());
    CallNodeAnnotations(classDef);
    CallNode(classDef->Implements());
    CallNode(classDef->Ctor());

    for (auto property : classDef->Body()) {
        if (property->IsOverloadDeclaration()) {
            continue;
        }
        CallNode(property);
    }

    for (auto property : classDef->Body()) {
        if (property->IsOverloadDeclaration()) {
            CallNode(property);
        }
    }
}

void ScopesInitPhase::LogDiagnostic(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &params,
                                    const lexer::SourcePosition &pos) const
{
    DE()->LogDiagnostic(kind, params, pos);
}

void ScopesInitPhase::CreateFuncDecl(ir::ScriptFunction *func)
{
    AddOrGetDecl<varbinder::FunctionDecl>(Binder(), func->Id()->Name(), func, func->Id()->Start(), Allocator(),
                                          func->Id()->Name(), func);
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

std::tuple<varbinder::Decl *, varbinder::Variable *> ScopesInitPhase::AddOrGetVarDecl(ir::VariableDeclaratorFlag flag,
                                                                                      const ir::Identifier *id)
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
        name = compiler::GenName(Context()).View();
    } else {
        if (auto var = scope->FindLocal(name, varbinder::ResolveBindingOptions::ALL_VARIABLES); var != nullptr) {
            ES2PANDA_ASSERT(DE()->IsAnyError());
            return {var->Declaration(), var};
        }
    }

    switch (flag) {
        case ir::VariableDeclaratorFlag::LET:
            return Binder()->NewVarDecl<varbinder::LetDecl>(id->Start(), name);
        case ir::VariableDeclaratorFlag::VAR: {
            return Binder()->NewVarDecl<varbinder::LetDecl>(id->Start(), name);
        }
            return Binder()->NewVarDecl<varbinder::VarDecl>(id->Start(), name);
        case ir::VariableDeclaratorFlag::CONST:
            return Binder()->NewVarDecl<varbinder::ConstDecl>(id->Start(), name);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

void ScopesInitPhase::Prepare(parser::Program *program)
{
    SetProgram(program);
}

void ScopesInitPhase::Finalize()
{
    ES2PANDA_ASSERT(program_->Ast() != nullptr);

    auto const removeDuplicates = [](ir::AstNode *ast) -> void {
        if (!ast->IsTSInterfaceBody()) {
            return;
        }

        auto &body = ast->AsTSInterfaceBody()->Body();
        auto it = body.begin();
        while (it != body.end()) {
            if ((*it)->IsMethodDefinition() &&
                ((*it)->AsMethodDefinition()->Function()->Flags() &
                 (ir::ScriptFunctionFlags::OVERLOAD | ir::ScriptFunctionFlags::EXTERNAL_OVERLOAD)) != 0U) {
                it = body.erase(it);
            } else {
                ++it;
            }
        }
    };

    //  Remove duplicates for overloaded methods.
    program_->Ast()->IterateRecursively(removeDuplicates);

    AnalyzeExports();
}

void ScopesInitPhase::AnalyzeExports()
{
    if (Options()->IsModule() && Binder()->TopScope()->IsModuleScope() &&
        !Binder()->TopScope()->AsModuleScope()->ExportAnalysis()) {
        LogDiagnostic(diagnostic::INVALID_EXPORT, Program()->Ast()->End());
    }
}

void ScopesInitPhase::VisitTSModuleDeclaration(ir::TSModuleDeclaration *moduleDecl)
{
    if (!moduleDecl->IsExternalOrAmbient()) {
        auto name = moduleDecl->Name()->AsIdentifier()->Name();
        auto *decl = AddOrGetDecl<varbinder::VarDecl>(Binder(), name, moduleDecl, moduleDecl->Name()->Start(), name);
        ES2PANDA_ASSERT(decl != nullptr);
        decl->BindNode(moduleDecl);
    }
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), moduleDecl);
    BindScopeNode(localCtx.GetScope(), moduleDecl);
    Iterate(moduleDecl);
}

void ScopesInitPhase::VisitTSModuleBlock(ir::TSModuleBlock *block)
{
    auto localCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), block);
    Iterate(block);
    BindScopeNode(localCtx.GetScope(), block);
}

void ScopesInitPhase::VisitTSTypeParameterDeclaration(ir::TSTypeParameterDeclaration *paramDecl)
{
    BindScopeNode(Binder()->GetScope()->AsLocalScope(), paramDecl);
    Iterate(paramDecl);
}

static auto *DeduceContainingProgramForRunExternalNode(ir::AstNode *node, varbinder::Binder *varbinder)
{
    const auto *program = varbinder->Program();
    if (program != nullptr) {
        return program;
    }
    auto parent = node->Parent();
    if (parent == nullptr) {
        auto *scope = varbinder->GetScope();

        ES2PANDA_ASSERT(scope != nullptr);
        while ((scope->Node() == nullptr) && (scope->Parent() != nullptr)) {
            scope = scope->Parent();
        }
        ES2PANDA_ASSERT(scope != nullptr);

        parent = scope->Node();
    }

    ES2PANDA_ASSERT(parent != nullptr);
    while ((parent->Program() == nullptr) && (parent->Parent() != nullptr)) {
        parent = parent->Parent();
    }
    ES2PANDA_ASSERT(parent != nullptr);
    return (parent->Program() != nullptr) ? parent->Program() : parent->AsModule()->Program();
}

void ScopesInitPhase::RunExternalNode(ir::AstNode *node, varbinder::Binder *varbinder)
{
    // NOTE(dkofanov): node shouldn't be nullptr.
    if (node == nullptr) {
        return;
    }
    // NOTE(dkofanov): enforce assert node->Program()->Binder() equals to varbinder
    auto program = node->Program();
    if (program == nullptr) {
        program = DeduceContainingProgramForRunExternalNode(node, varbinder);
    }
    ES2PANDA_ASSERT(program != nullptr);
    RunExternalNode(node, const_cast<parser::Program *>(program));
}

void ScopesInitPhase::RunExternalNode(ir::AstNode *node, parser::Program *ctx)
{
    // NOTE(dkofanov): enforce assert node->Program() equals to ctx
    auto scopesPhase = ScopesInitPhase();
    scopesPhase.SetProgram(ctx);
    scopesPhase.CallNode(node);
}

bool ScopesInitPhase::Perform()
{
    ES2PANDA_ASSERT(Context()->parserProgram->Binder()->TopScope() == nullptr);

    auto runIfNecessary = [this](auto *program) {
        if (program->IsASTLowered() || !program->IsProgramModified()) {
            return;
        }
        program->Binder()->InitTopScope();
        AddGlobalToBinder(program);
        BindScopeNode(program->Binder()->GetScope(), program->Ast());
        ES2PANDA_ASSERT(program->GlobalClass() != nullptr);
        Prepare(program);
        ES2PANDA_ASSERT(program->Ast() != nullptr);
        HandleModule(program->Ast());
        Finalize();
    };

    using Kind = util::ModuleKind;
    Context()->parserProgram->GetExternalDecls()->Visit<true, false, Kind::MODULE, Kind::SOURCE_DECL, Kind::CACHE_DECL>(
        runIfNecessary);

    // NOTE(dkofanov): remove this when packages merge at PackageImplicitImport.
    for (auto *packageProg : Context()->parserProgram->GetExternalDecls()->Get<Kind::PACKAGE>()) {
        if (!packageProg->IsProgramModified() || packageProg->IsASTLowered()) {
            continue;
        }
        packageProg->Binder()->InitTopScope();
        AddGlobalToBinder(packageProg);
        BindScopeNode(packageProg->Binder()->GetScope(), packageProg->Ast());
        auto globalScope = packageProg->GlobalScope();
        for (auto fraction : packageProg->GetUnmergedPackagePrograms()) {
            ES2PANDA_ASSERT(fraction->GlobalClass() == packageProg->GlobalClass());
            ES2PANDA_ASSERT(fraction->Ast() != nullptr);
            fraction->Binder()->ResetTopScope(globalScope);
            BindScopeNode(fraction->Binder()->GetScope(), fraction->Ast());
            Prepare(fraction);
            HandleModule(fraction->Ast());
            Finalize();
        }
    }

    runIfNecessary(Context()->parserProgram);
    return true;
}

void ScopesInitPhase::BindVarDecl(ir::Identifier *binding, ir::Expression *init, varbinder::Decl *decl,
                                  varbinder::Variable *var)
{
    binding->SetVariable(var);
    var->SetScope(Binder()->GetScope());
    var->AddFlag(varbinder::VariableFlags::LOCAL);
    decl->BindNode(init);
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
        var = std::get<1>(Binder()->NewVarDecl<varbinder::FunctionDecl>(func->Id()->Start(), Allocator(),
                                                                        func->Id()->Name(), staticBlock));
        var->AddFlag(varbinder::VariableFlags::METHOD);
    }

    func->Id()->SetVariable(var);
}

void ScopesInitPhase::VisitImportNamespaceSpecifier(ir::ImportNamespaceSpecifier *importSpec)
{
    if (importSpec->Local()->Name().Empty()) {
        return;
    }
    AddOrGetDecl<varbinder::ImportDecl>(Binder(), importSpec->Local()->Name(), importSpec, importSpec->Start(),
                                        importSpec->Local()->Name(), importSpec->Local()->Name(), importSpec);
    auto var = Binder()->GetScope()->FindLocal(importSpec->Local()->Name(), varbinder::ResolveBindingOptions::BINDINGS);
    importSpec->Local()->SetVariable(var);
    var->AddFlag(varbinder::VariableFlags::NAMESPACE);
    Iterate(importSpec);
}

void ScopesInitPhase::VisitImportSpecifier(ir::ImportSpecifier *importSpec)
{
    Iterate(importSpec);
}

//  Auxiliary method to avoid extra nested levels and too large function size
static void AddOverload(ir::MethodDefinition *overload, varbinder::Variable *variable) noexcept
{
    auto *currentNode = variable->Declaration()->Node();
    currentNode->AsMethodDefinition()->AddOverload(overload);
    ES2PANDA_ASSERT(overload->Id() != nullptr);
    overload->Id()->SetVariable(variable);
    overload->SetParent(currentNode);
}

void ScopesInitPhase::DeclareClassMethod(ir::MethodDefinition *method)
{
    ES2PANDA_ASSERT(Binder()->GetScope()->IsClassScope() && method->AsMethodDefinition()->Function() != nullptr);

    if (method->BridgeDeclaration() != nullptr) {
        // Runtime adapters have real declarations and checked bodies, but do
        // not enter source lookup or mutate the source method's overload group.
        auto *name = method->Id();
        auto *declaration = Allocator()->New<varbinder::FunctionDecl>(Allocator(), name->Name(), method);
        auto *variable = Allocator()->New<varbinder::LocalVariable>(declaration, varbinder::VariableFlags::METHOD);
        variable->SetScope(Binder()->GetScope());
        name->SetVariable(variable);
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
    auto variable = clsScope->FindLocal(methodName->Name(), options);
    auto *previous = variable == nullptr ? nullptr : variable->Declaration()->Node();
    bool accessor = previous != nullptr && previous->IsMethodDefinition() &&
                    previous->AsMethodDefinition()->Function()->IsGetterOrSetter();
    if (previous != nullptr && !accessor && !previous->HasAnyModifier(ir::ModifierFlags::GETTER_SETTER)) {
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
            var = std::get<1>(Binder()->NewVarDecl<varbinder::FunctionDecl>(methodName->Start(), Allocator(),
                                                                            methodName->Name(), method));
            var->SetScope(clsScope);
            if (targetScope->HasFlag(varbinder::ScopeFlags::STATIC)) {
                var->AddFlag(varbinder::VariableFlags::STATIC);
            }
            var->AddFlag(varbinder::VariableFlags::METHOD);
            methodName->SetVariable(var);
        }
        for (auto *overload : method->Overloads()) {
            ES2PANDA_ASSERT(overload->Id() != nullptr &&
                            ((overload->Function()->Flags() & ir::ScriptFunctionFlags::OVERLOAD) ||
                             (overload->Function()->Flags() & ir::ScriptFunctionFlags::EXTERNAL_OVERLOAD)));
            overload->Id()->SetVariable(var);
            overload->SetParent(var->Declaration()->Node());
        }
    } else {
        if (methodName->Name().Is(compiler::Signatures::MAIN) && clsScope->Parent()->IsGlobalScope()) {
            LogDiagnostic(diagnostic::OVERLOADED_MAIN, methodName->Start());
        }
        ES2PANDA_ASSERT(method->Function() != nullptr &&
                        (method->Function()->Flags() & ir::ScriptFunctionFlags::OVERLOAD) == 0U);

        AddOverload(method, found);
        method->Function()->AddFlag(ir::ScriptFunctionFlags::OVERLOAD);

        // default params overloads
        for (auto *overload : method->Overloads()) {
            ES2PANDA_ASSERT((overload->Function()->Flags() & ir::ScriptFunctionFlags::OVERLOAD) != 0U);
            AddOverload(overload, found);
        }
        method->ClearOverloads();
    }
}

void ScopesInitPhase::VisitOverloadDeclaration(ir::OverloadDeclaration *overload)
{
    auto *const clsScope = Binder()->GetScope()->AsClassScope();
    const auto overloadName = overload->Id();
    auto options =
        (overload->HasAnyModifier(ir::ModifierFlags::STATIC) || overload->IsConstructorOverloadDeclaration())
            ? varbinder::ResolveBindingOptions::STATIC_VARIABLES | varbinder::ResolveBindingOptions::STATIC_DECLARATION
            : varbinder::ResolveBindingOptions::VARIABLES | varbinder::ResolveBindingOptions::DECLARATION;

    auto variable = clsScope->FindLocal(overloadName->Name(), options);
    if (variable != nullptr) {
        Binder()->ThrowRedeclaration(overloadName->Start(), overloadName->Name(), variable->Declaration()->Type());
    }

    Iterate(overload);
    DeclareClassOverload(overload);
}

varbinder::LocalScope *ScopesInitPhase::OverloadTargetScope(ir::OverloadDeclaration *overloaddecl,
                                                            varbinder::ClassScope *clsScope)
{
    varbinder::LocalScope *targetScope {};
    if (overloaddecl->IsConstructorOverloadDeclaration()) {
        targetScope = clsScope->StaticDeclScope();

        auto *found = clsScope->StaticMethodScope()->FindLocal(Signatures::CONSTRUCTOR_NAME,
                                                               varbinder::ResolveBindingOptions::BINDINGS);
        if (found == nullptr ||
            (!overloaddecl->OverloadedList().empty() && overloaddecl->OverloadedList().front()->IsIdentifier() &&
             overloaddecl->OverloadedList().front()->AsIdentifier()->Name().Is(Signatures::CONSTRUCTOR_NAME))) {
            return targetScope;
        }
        ir::Identifier *anonyConstructor = Allocator()->New<ir::Identifier>(Signatures::CONSTRUCTOR_NAME, Allocator());
        overloaddecl->PushFront(anonyConstructor);
        anonyConstructor->SetParent(overloaddecl);
    } else {
        targetScope = overloaddecl->HasAnyModifier(ir::ModifierFlags::STATIC) ? clsScope->StaticDeclScope() : clsScope->InstanceDeclScope();
    }

    return targetScope;
}

void ScopesInitPhase::DeclareClassOverload(ir::OverloadDeclaration *overloaddecl)
{
    ES2PANDA_ASSERT(Binder()->GetScope()->IsClassScope());

    const auto overloadName = overloaddecl->Id();
    auto *const clsScope = Binder()->GetScope()->AsClassScope();

    varbinder::LocalScope *targetScope = OverloadTargetScope(overloaddecl, clsScope);
    varbinder::LocalScope *serachMethodScope =
        (overloaddecl->HasAnyModifier(ir::ModifierFlags::STATIC) || overloaddecl->IsConstructorOverloadDeclaration())
            ? clsScope->StaticMethodScope()
            : clsScope->InstanceMethodScope();

    for (auto *methodName : overloaddecl->OverloadedList()) {
        if (!methodName->IsIdentifier()) {
            continue;
        }

        auto *found = serachMethodScope->FindLocal(methodName->AsIdentifier()->Name(),
                                                   varbinder::ResolveBindingOptions::BINDINGS);
        if (found == nullptr) {
            continue;
        }
        if (!found->Declaration()->Node()->IsMethodDefinition()) {
            Binder()->ThrowError(methodName->Start(), diagnostic::OVERLOADED_NAME_MUST_FUNCTION);
            continue;
        }

        methodName->SetVariable(found);
    }

    auto classCtx = varbinder::LexicalScope<varbinder::LocalScope>::Enter(Binder(), targetScope);
    auto var = std::get<1>(Binder()->NewVarDecl<varbinder::FunctionDecl>(overloadName->Start(), Allocator(),
                                                                         overloadName->Name(), overloaddecl));
    var->SetScope(clsScope);
    if (targetScope->HasFlag(varbinder::ScopeFlags::STATIC)) {
        var->AddFlag(varbinder::VariableFlags::STATIC);
    }
    var->AddFlag(varbinder::VariableFlags::OVERLOAD);
    overloadName->SetVariable(var);
}

void ScopesInitPhase::VisitReExportDeclaration(ir::ReExportDeclaration *reExport)
{
    if (!reExport->GetResolvedImportDeclarations()->IsValid()) {
        return;
    }
    Binder()->AddReExportImport(reExport);
    Iterate(reExport);
}

void ScopesInitPhase::VisitParameterExpression(ir::ParameterExpression *paramExpr)
{
    auto *const var = Binder()->AddParamDecl(paramExpr);
    paramExpr->SetVariable(var);
    var->SetScope(Binder()->GetScope());
    var->AddFlag(varbinder::VariableFlags::INITIALIZED);
    Iterate(paramExpr);
}

void ScopesInitPhase::VisitResolvedImportDeclaration(ir::ResolvedImportDeclaration *importDecl)
{
    if (!importDecl->IsValid()) {
        return;
    }
    ImportDeclarationContext importCtx(Binder());
    Iterate(importDecl);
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
    auto res =
        curScope->Find(methodName->Name(), method->HasAnyModifier(ir::ModifierFlags::STATIC) ? varbinder::ResolveBindingOptions::ALL_STATIC
                                                              : varbinder::ResolveBindingOptions::ALL_NON_STATIC);
    if (res.variable != nullptr && !res.variable->Declaration()->IsFunctionDecl() && res.scope == curScope &&
        (res.variable->Declaration()->Node()->Modifiers() & ir::ModifierFlags::GETTER_SETTER) == 0U) {
        Binder()->ThrowRedeclaration(methodName->Start(), res.name, varbinder::DeclType::METHOD);
    }

    auto result = curScope->FindLocal(methodName->Name(), varbinder::ResolveBindingOptions::ALL_DECLARATION);
    if (result != nullptr) {
        Binder()->ThrowLocalRedeclaration(methodName->Start(), result->Name());
    }

    Iterate(method);
    DeclareClassMethod(method);
}

void ScopesInitPhase::VisitFunctionType(ir::FunctionType *funcType)
{
    auto typeParamsCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), funcType->TypeParams());

    // Check for existing scope
    // In some cases we can visit function again with scope that already exists
    // Example: async lambda, we "move" original function to another place and visit it again
    if (funcType->Scope() == nullptr) {
        varbinder::LexicalScope<varbinder::FunctionParamScope> lexicalScope(Binder());
        auto *funcParamScope = lexicalScope.GetScope();
        BindScopeNode(funcParamScope, funcType);
        Iterate(funcType);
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
    {
        auto typeParamsCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), interfaceDecl->TypeParams());
        CallNode(interfaceDecl->TypeParams());
        CallNode(interfaceDecl->Extends());
        auto localScope = LexicalScopeCreateOrEnter<varbinder::ClassScope>(Binder(), interfaceDecl);
        CallNode(interfaceDecl->Body());
        CallNodeAnnotations(interfaceDecl);
        BindScopeNode(localScope.GetScope(), interfaceDecl);
    }
    auto name = FormInterfaceOrEnumDeclarationIdBinding(interfaceDecl->Id());
    if (auto *decl = AddOrGetDecl<varbinder::InterfaceDecl>(Binder(), name, interfaceDecl, interfaceDecl->Start(),
                                                            Allocator(), name, interfaceDecl);
        decl != nullptr) {
        decl->AsInterfaceDecl()->Add(interfaceDecl);
    }
}

void ScopesInitPhase::VisitTSEnumDeclaration(ir::TSEnumDeclaration *enumDecl)
{
    {
        const auto enumCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), enumDecl);
        BindScopeNode(enumCtx.GetScope(), enumDecl);
        Iterate(enumDecl);
    }
    auto name = FormInterfaceOrEnumDeclarationIdBinding(enumDecl->Key());
    if (auto *decl = AddOrGetDecl<varbinder::EnumLiteralDecl>(Binder(), name, enumDecl, enumDecl->Key()->Start(), name,
                                                              enumDecl, enumDecl->IsConst());
        decl != nullptr) {
        decl->BindScope(enumDecl->Scope());
    }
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
        if (decl->IsResolvedImportDeclaration() || decl->IsReExportDeclaration()) {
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

void ScopesInitPhase::VisitClassDefinition(ir::ClassDefinition *classDef)
{
    if (classDef->IsGlobal()) {
        ParseGlobalClass(classDef);
        return;
    }
    auto typeParamsCtx = LexicalScopeCreateOrEnter<varbinder::LocalScope>(Binder(), classDef->TypeParams());
    CallNode(classDef->TypeParams());
    auto classCtx = LexicalScopeCreateOrEnter<varbinder::ClassScope>(Binder(), classDef);

    IterateNoTParams(classDef);

    // Will generate new node when compiling decl, so when compiling main file, will not generate new history in decl.
    FilterOverloads(classDef->BodyForUpdate());
    auto *classScope = classCtx.GetScope();
    BindScopeNode(classScope, classDef);
}

void ScopesInitPhase::VisitTSInterfaceBody(ir::TSInterfaceBody *interfBody)
{
    for (auto property : interfBody->Body()) {
        if (property->IsOverloadDeclaration()) {
            continue;
        }
        CallNode(property);
    }

    for (auto property : interfBody->Body()) {
        if (property->IsOverloadDeclaration()) {
            CallNode(property);
        }
    }
    FilterInterfaceOverloads(interfBody->Body());
}

void ScopesInitPhase::FilterInterfaceOverloads(ArenaVector<ir::AstNode *> &props)
{
    auto condition = [](ir::AstNode *prop) {
        if (prop->IsMethodDefinition()) {
            const auto func = prop->AsMethodDefinition()->Function();
            return func->IsOverload() && func->Body() != nullptr;
        }
        return false;
    };
    props.erase(std::remove_if(props.begin(), props.end(), condition), props.end());
}

void ScopesInitPhase::FilterOverloads(ArenaVector<ir::AstNode *> &props)
{
    auto condition = [](ir::AstNode *prop) {
        if (prop->IsMethodDefinition()) {
            const auto func = prop->AsMethodDefinition()->Function();
            return func->IsOverload();
        }
        return false;
    };
    props.erase(std::remove_if(props.begin(), props.end(), condition), props.end());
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
    Iterate(classProp);
}

void ScopesInitPhase::ParseGlobalClass(ir::ClassDefinition *global)
{
    bool defaultExported = false;
    for (auto decl : global->Body()) {
        if (ir::IsDefaultExported(decl)) {
            if (defaultExported) {
                LogDiagnostic(diagnostic::MULTIPLE_DEFAULT_EXPORTS, decl->Start());
            }
            defaultExported = true;
        }
        CallNode(decl);
    }
    CallNodeAnnotations(global);
    FilterOverloads(global->BodyForUpdate());
}

void ScopesInitPhase::AddGlobalDeclaration(ir::AstNode *node)
{
    ir::Identifier *ident = nullptr;
    bool isBuiltin = false;
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_DECLARATION: {
            auto def = node->AsClassDeclaration()->Definition();
            if (def->IsGlobal()) {
                return;
            }
            ident = def->Ident();
            isBuiltin = def->IsFromExternal();
            break;
        }
        case ir::AstNodeType::ANNOTATION_DECLARATION: {
            ident = node->AsAnnotationDeclaration()->GetBaseName();
            isBuiltin = false;
            break;
        }
        case ir::AstNodeType::STRUCT_DECLARATION: {
            ident = node->AsStructDeclaration()->Definition()->Ident();
            isBuiltin = node->AsStructDeclaration()->Definition()->IsFromExternal();
            break;
        }
        case ir::AstNodeType::TS_INTERFACE_DECLARATION: {
            ident = node->AsTSInterfaceDeclaration()->Id();
            isBuiltin = node->AsTSInterfaceDeclaration()->IsFromExternal();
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
        if (isBuiltin) {
            ident->Variable()->AddFlag(varbinder::VariableFlags::BUILTIN_TYPE);
        }
    }
}

}  // namespace ark::es2panda::compiler
