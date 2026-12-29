/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "compiler/lowering/ets/exportAnonymousConst.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/statement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"

namespace ark::es2panda::compiler {

bool ExportAnonymousConstPhase::PerformForProgram(parser::Program *program)
{
    // Only an expression needs storage. A named default remains part of its
    // export list and binds like any other reference to a local declaration.
    auto *module = program->Ast();
    for (size_t i = 0; i < module->Statements().size(); ++i) {
        auto *statement = module->Statements()[i];
        if (!statement->IsExportNamedDeclaration()) {
            continue;
        }
        for (auto *spec : statement->AsExportNamedDeclaration()->Specifiers()) {
            auto *expression = spec->GetConstantExpression();
            if (expression == nullptr) {
                continue;
            }
            auto *ctx = Context();
            auto *allocator = ctx->Allocator();
            auto *id = ctx->AllocNode<ir::Identifier>(spec->Exported()->Name(), allocator);
            id->SetRange(expression->Range());
            auto *binding = ctx->AllocNode<ir::VariableDeclarator>(ir::VariableDeclaratorFlag::CONST, id, expression);
            binding->SetRange(expression->Range());
            ArenaVector<ir::VariableDeclarator *> bindings(allocator->Adapter());
            bindings.push_back(binding);
            auto *decl = ctx->AllocNode<ir::VariableDeclaration>(
                ir::VariableDeclaration::VariableDeclarationKind::CONST, allocator, std::move(bindings));
            decl->SetRange(expression->Range());
            decl->AddModifiers(ir::ModifierFlags::CONST | ir::ModifierFlags::STATIC | ir::ModifierFlags::PUBLIC);
            decl->SetParent(module);
            auto &statements = module->StatementsForUpdates();
            statements.insert(statements.begin() + i, decl);
            return true;
        }
    }
    return true;
}

}  // namespace ark::es2panda::compiler
