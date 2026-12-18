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

#include "compiler/lowering/ets/instantiateMethodsPhase.h"

#include "checker/typeResolver.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/type.h"
#include "ir/astNode.h"
#include "ir/typeNode.h"

#include <unordered_set>

namespace ark::es2panda::compiler {

// Instantiate bases before overrides, while all signatures still have their
// source types. Unboxing can otherwise compare two different representations.
static void InstantiateMethods(checker::Checker *checker, checker::ObjectType const *type,
                               std::unordered_set<checker::ObjectType const *> &instantiated)
{
    if (!instantiated.insert(type).second) {
        return;
    }
    if (auto *base = type->SuperType()) {
        InstantiateMethods(checker, base, instantiated);
    }
    for (auto *interface : type->Interfaces()) {
        InstantiateMethods(checker, interface, instantiated);
    }
    (void)type->InstanceMethods(checker);
}

bool InstantiateMethodsPhase::PerformForProgram(parser::Program *program)
{
    auto *checker = Context()->GetChecker();
    // Instantiating a base does not visit its type arguments. Track traversal
    // separately so each shared type is expanded once across the whole program.
    std::unordered_set<checker::ObjectType const *> instantiated;
    std::unordered_set<checker::Type const *> visited;
    checker::TypeTraverser visit = [&](checker::Type const *type) {
        if (type == nullptr || !visited.insert(type).second) {
            return;
        }
        if (type->IsObjectType()) {
            InstantiateMethods(checker, type->AsObjectType(), instantiated);
        }
        type->Iterate(visit);
    };

    program->Ast()->IterateRecursively([&](ir::AstNode *node) {
        if (node->IsExpression() && node->AsExpression()->IsTypeNode()) {
            if (node->Parent()->IsAnnotationUsage() || node->IsTypeReferencePart()) {
                return;
            }
            auto *type = checker::TypeResolver(checker).Resolve(node->AsExpression()->AsTypeNode());
            ES2PANDA_ASSERT(type != nullptr);
            visit(type);
        } else if (node->IsTyped()) {
            visit(node->AsTyped()->TsType());
        }
    });
    return true;
}

}  // namespace ark::es2panda::compiler
