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

#ifndef ES2PANDA_CHECKER_CHECKED_OPERATIONS_H
#define ES2PANDA_CHECKER_CHECKED_OPERATIONS_H

#include "checker/controlFlow.h"
#include "checker/flowState.h"
#include "libarkbase/macros.h"

#include <memory>
#include <optional>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class Identifier;
class ReturnStatement;
}

namespace ark::es2panda::checker {

class FlowConditions;
class StableConditions;

struct FunctionExits final {
    std::vector<ir::ReturnStatement *> returns;
    bool canFallThrough {true};
};

// The caller enters the bound function scope and starts the body's flow state.
FunctionExits CheckFunctionBody(Checker *checker, ir::ScriptFunction *function);

// Owns completed operations until their structured visit. Region lifetimes form
// a stack; a nested body cannot consume another function's checked operation.
class CheckedOperations final {
public:
    // Only stores to the same activation's unshared local slot qualify.
    struct StoredValue {
        ir::Expression const *expression;
        std::vector<ConditionObservation> guards;
    };

    static std::vector<StoredValue> ReachingValues(Checker *checker, ir::Identifier const *read,
                                                   varbinder::Variable const *preserved,
                                                   ControlFlowGraph::BranchFilter const &possible = {});
    static bool IsReadGuardedBy(Checker *checker, ir::Identifier const *read, ConditionObservation const &guard);
    static ControlFlowGraph const *BoundBody(Checker *checker, ir::ScriptFunction const *function);
    static ControlFlowGraph const *CurrentBodyGraph(Checker *checker, ir::ScriptFunction const *function);
    static FlowTransfer TransferExpression(Checker *checker, ir::Expression const *expression, FlowFacts entry,
                                           ir::Expression const *operand = nullptr);

private:
    ControlFlowGraph const &BoundGraph();
    FunctionExits Exits(ir::ScriptFunction *function);
    static CheckedOperations *ReadFrame(Checker *checker, ir::Identifier const *read);
    static CheckedOperations *FunctionFrame(Checker *checker, ir::ScriptFunction const *function);
    friend class LoopFlow;
    friend class SemanticAnalyzer;
    friend class FlowState;
    friend class FlowTypes;
    friend class FlowConditions;
    friend class StableConditions;
    friend FunctionExits CheckFunctionBody(Checker *, ir::ScriptFunction *);

    CheckedOperations(Checker *checker, ir::AstNode const &region);
    ~CheckedOperations();
    NO_COPY_SEMANTIC(CheckedOperations);
    NO_MOVE_SEMANTIC(CheckedOperations);

    struct Effect {
        struct Store {
            ir::AstNode const *source;
            varbinder::Variable const *binding;
            Type const *type;
        };

        Type *type;
        ControlFlowGraph const *graph;
        ControlFlowGraph::Evaluation range;
        bool continues;
        std::vector<Store> captures;

        FlowTransfer Transfer(Checker *checker, ir::AstNode const *source, FlowFacts facts) const;
    };
    using Records = std::unordered_map<ir::AstNode const *, Effect>;
    class Preparation;
    FlowFacts::Types Prepare(ControlFlowGraph const &graph, FlowPoint entry, AssignedVariables const &variables);
    std::optional<Type *> Replay(ir::AstNode *node) const;
    static bool AllWritesPreserveType(Checker *checker, varbinder::Variable const *variable, Type const *type);
    static Type *ExternalReplacementType(Checker *checker, varbinder::Variable const *variable,
                                         ir::ScriptFunction const *function);
    bool IsFreshStore(ir::AstNode const *node) const;
    void RecordStore(ir::AstNode const *source, varbinder::Variable const *variable, Type const *type);
    void RecordStore(ir::AstNode const *operation, Type const *type);
    bool WritesPreserveType(varbinder::Variable const *variable, Type const *type);
    bool StorePreservesType(ControlFlowGraph const &graph, ir::AstNode const *source, Type const *type) const;
    Type *StoredType(ir::AstNode const *source) const;

    Checker *const checker_;
    ir::AstNode const &region_;
    ir::ScriptFunction const *const function_;
    FlowState const *const flow_;
    CheckedOperations *const previous_;
    FlowFacts const entry_;
    Records checked_;
    std::unique_ptr<ControlFlowGraph const> boundGraph_;
    std::unique_ptr<FlowConditions> guards_;
    AssignedVariables preserving_;
};
}  // namespace ark::es2panda::checker

#endif
