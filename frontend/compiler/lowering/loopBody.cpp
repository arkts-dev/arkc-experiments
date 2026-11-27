/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "compiler/lowering/loopBody.h"
#include "ir/astNode.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <unordered_set>
#include <vector>

namespace ark::es2panda::compiler {

void BindTransferredLoopBody(varbinder::Binder *binder, ir::Statement *body, varbinder::Scope *newScope,
                             varbinder::Variable const *replacedBinding)
{
    std::unordered_set<varbinder::Scope *> owned;
    std::vector<ir::AstNode *> work {body};
    while (!work.empty()) {
        auto *node = work.back();
        work.pop_back();
        if (node->IsScopeBearer() && node->Scope() != nullptr) {
            auto *scope = node->Scope();
            owned.insert(scope);
            if (scope->IsFunctionScope()) {
                owned.insert(scope->AsFunctionScope()->ParamScope());
            } else if (scope->IsCatchScope()) {
                owned.insert(scope->AsCatchScope()->ParamScope());
            } else if (node->IsForUpdateStatement() || node->IsForInStatement() || node->IsForOfStatement()) {
                // LoopScope uses ScopeType::LOCAL; IsLoopScope()/AsLoopScope()
                // do not identify it. Its parent owns the loop declarations.
                owned.insert(scope->Parent());
            }
        }
        if (replacedBinding != nullptr && node->IsIdentifier() && node->Variable() == replacedBinding) {
            // Normal binding resolves the new header declaration and records
            // captures against that binding. Keep the source expression's type.
            node->AsIdentifier()->SetVariable(nullptr);
        }
        node->Iterate([&](auto *child) { work.push_back(child); });
    }
    for (auto *scope : owned) {
        if (scope != nullptr && owned.count(scope->Parent()) == 0) {
            scope->SetParent(newScope);
        }
    }
    // Include parameter/declaration scopes when relocating lexical roots. This
    // also handles a single-statement body containing a capturing arrow, whose
    // parameter scope used to be a child of the removed source loop's scope.
    binder->ResolveReferencesForScopeWithContext(body, newScope);
}

}  // namespace ark::es2panda::compiler
