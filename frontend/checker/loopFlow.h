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

#include "checker/checkedOperations.h"
#include "libarkbase/macros.h"

namespace ark::es2panda::ir {
class LoopStatement;
}

namespace ark::es2panda::checker {

// Applies checked store covers at the recurrent header and normal loop exit.
class LoopFlow final {
public:
    LoopFlow(Checker *checker, ir::LoopStatement const &loop);
    ~LoopFlow() = default;
    bool Enter(FlowOperation operation) const;

    NO_COPY_SEMANTIC(LoopFlow);
    NO_MOVE_SEMANTIC(LoopFlow);

private:
    Checker *const checker_;
    ir::LoopStatement const &loop_;
    CheckedOperations operations_;
    ControlFlowGraph const *graph_ {nullptr};
    FlowPoint header_ {};
    FlowFacts::Types headerTypes_;
};

}  // namespace ark::es2panda::checker

#endif
