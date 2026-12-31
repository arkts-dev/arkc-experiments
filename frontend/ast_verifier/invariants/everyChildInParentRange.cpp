/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#include "ir/astNode.h"
#include "everyChildInParentRange.h"

namespace ark::es2panda::compiler::ast_verifier {

static bool IsInParentsRange(const ir::AstNode *ast, ir::AstNode const *node)
{
    if (ast != node->Parent()) {
        return false;
    }
    auto outer = ast->Range();
    auto inner = node->Range();
    auto before = [](auto a, auto b) {
        return std::pair {a.Line(), a.index} < std::pair {b.Line(), b.index};
    };
    return !before(inner.start, outer.start) && !before(outer.end, inner.end);
}

CheckResult EveryChildInParentRange::operator()(const ir::AstNode *ast)
{
    auto result = std::make_tuple(CheckDecision::CORRECT, CheckAction::CONTINUE);
    if (ast->Parent() == nullptr) {
        return result;
    }
    ast->Iterate([&](const ir::AstNode *node) {
        if (!IsInParentsRange(ast, node)) {
            AddCheckMessage("The child's source range extends outside the parent's range.", *node);
            result = {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        }
    });
    return result;
}

}  // namespace ark::es2panda::compiler::ast_verifier
