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

#include "compiler/lowering/ets/topLevelStmts/globalClassHandler.h"
#include "compiler/lowering/ets/topLevelStmts/globalDeclTransformer.h"
#include "compiler/lowering/ets/topLevelStmts/importExportDecls.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/module.h"
#include "ir/expression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "parser/parser.h"

namespace ark::es2panda::compiler {

using util::NodeAllocator;

ir::ClassDeclaration *GlobalClassHandler::TransformNamespace(ir::Module *ns)
{
    auto className = ns->Ident()->Name();
    auto *ident = NodeAllocator::Alloc<ir::Identifier>(allocator_, className, allocator_);
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetRange(ns->Ident()->Range());

    auto *classDef = NodeAllocator::Alloc<ir::ClassDefinition>(
        allocator_, allocator_, ident, ir::ClassDefinitionModifiers::CLASS_DECL, ir::ModifierFlags::ABSTRACT);
    ES2PANDA_ASSERT(classDef != nullptr);
    classDef->SetRange(ns->Range());
    classDef->AddModifiers(ns->Modifiers());
    auto *classDecl = NodeAllocator::Alloc<ir::ClassDeclaration>(allocator_, classDef, allocator_);
    ES2PANDA_ASSERT(classDecl != nullptr);
    classDecl->AddModifiers(ns->Modifiers());
    classDef->SetNamespaceTransformed();

    if (ns->HasAnnotations()) {
        classDef->SetAnnotations(ns->Annotations());
    }

    classDecl->SetRange(ns->Range());
    ImportExportDecls(context_).HandleNamespace(program_, ns, classDef);
    LowerMembers(ns, classDecl);
    const bool exportInterfaces = ns->HasAnyModifier(ir::ModifierFlags::DECLARE) &&
                                  (ir::IsExported(ns) || ir::IsDefaultExported(ns));
    for (auto *statement : ns->Statements()) {
        if (exportInterfaces && statement->IsTSInterfaceDeclaration()) {
            statement->AddModifiers(ir::ModifierFlags::EXPORT);
        }
        classDef->EmplaceBody(statement);
    }
    ns->StatementsForUpdates().clear();
    return classDecl;
}

void GlobalClassHandler::TransformBrokenNamespace(ir::AstNode *node)
{
    if (!context_->diagnosticEngine->IsAnyError()) {
        return;
    }

    node->TransformChildrenRecursively(
        [this](ir::AstNode *child) -> ir::AstNode * {
            if (child->IsModule() && child->AsModule()->IsNamespace()) {
                auto res = TransformNamespace(child->AsModule());
                res->SetParent(child->Parent());
                return res;
            }
            return child;
        });
}

static lexer::SourceRange InitializerRange(const ir::ClassDefinition *owner, const ir::BlockStatement *body)
{
    auto start = owner->Start();
    auto end = start;
    bool empty = true;
    // A range has one physical source. Never combine offsets from different parts.
    for (const auto *stmt : body->Statements()) {
        auto range = stmt->Range();
        if (range.start.Program() != start.Program() || range.end.Program() != start.Program()) {
            continue;
        }
        if (empty || range.start.index < start.index) {
            start = range.start;
        }
        if (empty || range.end.index > end.index) {
            end = range.end;
        }
        empty = false;
    }
    return {start, end};
}

void GlobalClassHandler::SetupGlobalClass()
{
    ES2PANDA_ASSERT(program_->GlobalClass() == nullptr);
    auto *decl = CreateGlobalClass();
    auto *global = decl->Definition();
    program_->SetGlobalClass(global);
    auto *module = program_->Ast()->AsModule();
    // Batch compilation needs a scope for binding, but no initializer of its own.
    if (!program_->Is<util::ModuleKind::SIMULT_MAIN>() &&
        !(program_ == context_->parserProgram && context_->options->IsGenStdlib())) {
        global->SetGlobalInitialized();
        LowerMembers(module, decl);
    } else {
        module->AddStatement(decl);
    }
    TransformBrokenNamespace(module);
}

ir::ClassDefinition *GlobalClassHandler::LowerDeclarationUnit(ir::Module *unit, ir::ClassDefinition *owner)
{
    ImportExportDecls(context_).HandleDeclarationUnit(unit, owner);
    auto parts = GlobalDeclTransformer(allocator_, owner, context_->parser).Transform(unit);
    for (auto *ns : parts.namespaces) {
        unit->AddStatement(TransformNamespace(ns));
    }
    if (owner->IsGlobal() && parts.members.empty()) {
        return nullptr;
    }

    // This unit has its own syntax parent. Only the name and scope are
    // shared with the module or namespace which owns the declaration.
    auto *id = context_->AllocNode<ir::Identifier>(owner->Ident()->Name(), allocator_);
    id->SetRange(owner->Ident()->Range());
    id->SetVariable(owner->Ident()->Variable());
    auto *part = context_->AllocNode<ir::ClassDefinition>(allocator_, id, owner->Modifiers(),
                                                          ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::DECLARE);
    auto *decl = context_->AllocNode<ir::ClassDeclaration>(part, allocator_);
    decl->SetRange(unit->Range());
    part->SetRange(unit->Range());
    part->SetInternalName(owner->IsGlobal() ? util::StringView(program_->ModuleName()) : owner->InternalName());
    part->SetScope(owner->Scope()->AsClassScope());
    part->AddProperties(std::move(parts.members));
    if (owner->IsNamespaceTransformed()) {
        part->SetNamespaceTransformed();
        for (auto *statement : unit->Statements()) {
            part->EmplaceBody(statement);
        }
        unit->StatementsForUpdates().clear();
    }
    unit->AddStatement(decl);
    return part;
}

void GlobalClassHandler::LowerMembers(ir::Module *module, ir::ClassDeclaration *decl)
{
    auto *classDef = decl->Definition();
    auto parts = GlobalDeclTransformer(allocator_, classDef, context_->parser).Transform(module);
    for (auto *statement : module->Statements()) {
        if (statement->IsClassDeclaration()) {
            AddStaticBlock(statement->AsClassDeclaration()->Definition());
        }
    }
    classDef->AddProperties(std::move(parts.members));
    if (classDef->IsGlobal()) {
        module->AddStatement(decl);
    }
    auto *staticBlock = AddStaticBlock(classDef);
    for (auto *ns : parts.namespaces) {
        auto *nested = TransformNamespace(ns);
        if (classDef->IsGlobal()) {
            module->AddStatement(nested);
        } else {
            classDef->EmplaceBody(nested);
        }
    }
    if (staticBlock == nullptr || program_->IsDeclarationModule()) {
        return;
    }
    auto *blockBody = staticBlock->Function()->Body()->AsBlockStatement();
    for (auto *stmt : parts.initializers) {
        TransformBrokenNamespace(stmt);
        stmt->SetParent(nullptr);
        blockBody->AddStatement(stmt);
    }

    const auto range = InitializerRange(classDef, blockBody);
    blockBody->SetRange(range);
    staticBlock->Function()->SetRange(range);
    staticBlock->Function()->Id()->SetRange({range.start, range.start});
    staticBlock->Value()->SetRange(range);
    staticBlock->SetRange(range);

    classDef->SetInitInCctor();
}

ir::ClassStaticBlock *GlobalClassHandler::AddStaticBlock(ir::ClassDefinition *classDef)
{
    if (classDef->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return nullptr;
    }
    bool hasStaticField = false;
    for (const auto *prop : classDef->Body()) {
        if (prop->IsClassStaticBlock()) {
            return nullptr;
        }
        if (prop->IsClassProperty() && prop->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            hasStaticField = true;
        }
    }

    if (!hasStaticField && !classDef->IsModule()) {
        return nullptr;
    }

    ArenaVector<ir::Expression *> params(allocator_->Adapter());

    auto *id = NodeAllocator::Alloc<ir::Identifier>(allocator_, compiler::Signatures::CCTOR, allocator_);

    ArenaVector<ir::Statement *> statements(allocator_->Adapter());

    auto *body = NodeAllocator::Alloc<ir::BlockStatement>(allocator_, allocator_, std::move(statements));
    auto *func = NodeAllocator::Alloc<ir::ScriptFunction>(
        allocator_, allocator_,
        ir::ScriptFunction::ScriptFunctionData {body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
                                                ir::ScriptFunctionFlags::STATIC_BLOCK | ir::ScriptFunctionFlags::HIDDEN,
                                                ir::ModifierFlags::STATIC});
    ES2PANDA_ASSERT(func != nullptr);
    func->SetRange({classDef->Start(), classDef->Start()});
    func->SetIdent(id);

    auto *funcExpr = NodeAllocator::Alloc<ir::FunctionExpression>(allocator_, func);
    funcExpr->SetRange({classDef->Start(), classDef->Start()});
    auto *staticBlock = NodeAllocator::Alloc<ir::ClassStaticBlock>(allocator_, funcExpr, allocator_);
    ES2PANDA_ASSERT(staticBlock != nullptr);
    staticBlock->AddModifiers(ir::ModifierFlags::STATIC);
    staticBlock->SetRange({classDef->Start(), classDef->Start()});
    classDef->EmplaceBody(staticBlock);
    return staticBlock;
}

ir::ClassDeclaration *GlobalClassHandler::CreateGlobalClass()
{
    const auto range = program_->Ast()->Range();
    auto *ident = NodeAllocator::Alloc<ir::Identifier>(allocator_, compiler::Signatures::GLOBAL_CLASS, allocator_);
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetRange({range.start, range.start});
    auto *classDef = NodeAllocator::Alloc<ir::ClassDefinition>(
        allocator_, allocator_, ident, ir::ClassDefinitionModifiers::GLOBAL, ir::ModifierFlags::ABSTRACT);
    ES2PANDA_ASSERT(classDef != nullptr);
    classDef->SetRange(range);
    auto *classDecl = NodeAllocator::Alloc<ir::ClassDeclaration>(allocator_, classDef, allocator_);
    ES2PANDA_ASSERT(classDecl != nullptr);
    classDecl->SetRange(range);

    return classDecl;
}

}  // namespace ark::es2panda::compiler
