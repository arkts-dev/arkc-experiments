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

#ifndef ES2PANDA_CHECKER_LOOP_FLOW_H
#define ES2PANDA_CHECKER_LOOP_FLOW_H

#include "checker/checkerContext.h"
#include "libarkbase/macros.h"

#include <memory>
#include <optional>
#include <unordered_map>

namespace ark::es2panda::checker {

// Owns checked operations until the structured visit reaches them. Inputs are
// closed before checking; the later visit consumes their normal-flow effects.
class LoopFlow final {
public:
    LoopFlow(Checker *checker, ir::LoopStatement const &loop);
    ~LoopFlow();
    void RefineExit() const;

    NO_COPY_SEMANTIC(LoopFlow);
    NO_MOVE_SEMANTIC(LoopFlow);

private:
    friend class SemanticAnalyzer;
    struct Effect;
    using CheckedOperations = std::unordered_map<ir::AstNode const *, std::shared_ptr<Effect const>>;
    class Preparation;
    std::optional<Type *> Replay(ir::AstNode *node) const;

    Checker *const checker_;
    ir::LoopStatement const &loop_;
    ir::ScriptFunction const *const function_;
    FlowFacts const entry_;
    LoopFlow *const previous_;
    CheckedOperations checked_;
};

}  // namespace ark::es2panda::checker

#endif
