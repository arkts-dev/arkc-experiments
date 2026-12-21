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

#ifndef ES2PANDA_CHECKER_ETS_REACHABILITY_H
#define ES2PANDA_CHECKER_ETS_REACHABILITY_H

namespace ark::es2panda::ir {
class AstNode;
}
namespace ark::es2panda::public_lib {
struct Context;
}
namespace ark::es2panda::checker {
class Checker;
class ControlFlowGraph;
class ControlFlowGraphs;

// Reachability diagnostics use the same execution edges as definite assignment.
void CheckReachability(Checker *checker, ControlFlowGraphs *graphs, ir::AstNode const *node);
void RecordReachability(public_lib::Context *context, ControlFlowGraph const &graph, ir::AstNode const *body);
}  // namespace ark::es2panda::checker

#endif
