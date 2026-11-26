/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_CHECKER_CHECKER_CONTEXT_H
#define ES2PANDA_CHECKER_CHECKER_CONTEXT_H

#include "lexer/token/sourceLocation.h"
#include "util/eheap.h"
#include "util/enumbitops.h"

#include <cstdint>
#include <memory>
#include <optional>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class ScriptFunction;
class ArrowFunctionExpression;
class AstNode;
class LoopStatement;
class BreakStatement;
class ContinueStatement;
class Statement;
class TryStatement;
class Expression;
class ReturnStatement;
}  // namespace ark::es2panda::ir
namespace ark::es2panda::varbinder {
class Variable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::checker {

class ObjectType;
class Signature;
class Type;
class Checker;
struct ConditionInputs;
struct ConditionAlias;

using ENUMBITOPS_OPERATORS;

enum class CheckerStatus : uint32_t {
    NO_OPTS = 0U,
    FORCE_TUPLE = 1U << 0U,
    IN_CONST_CONTEXT = 1U << 1U,
    KEEP_LITERAL_TYPE = 1U << 2U,
    IN_PARAMETER = 1U << 3U,
    IN_CLASS = 1U << 4U,
    IN_INTERFACE = 1U << 5U,
    IN_ABSTRACT = 1U << 6U,
    IN_STATIC_CONTEXT = 1U << 7U,
    IN_CONSTRUCTOR = 1U << 8U,
    IN_STATIC_BLOCK = 1U << 9U,
    INNER_CLASS = 1U << 10U,
    BUILTINS_INITIALIZED = 1U << 12U,
    IN_LAMBDA = 1U << 13U,
    IGNORE_VISIBILITY = 1U << 14U,
    IN_EXTENSION_METHOD = 1U << 15U,
    IN_LOCAL_CLASS = 1U << 16U,
    IN_INSTANCEOF_CONTEXT = 1U << 17U,
    MEET_RETURN = 1U << 20U,
    MEET_BREAK = 1U << 21U,
    MEET_CONTINUE = 1U << 22U,
    MEET_THROW = 1U << 23U,
    IN_EXTERNAL = 1U << 24U,
    IN_GETTER = 1U << 26U,
    IN_SETTER = 1U << 27U,
    IN_TYPE_INFER = 1U << 29U,
    RESTRICTED_RETURN_IN_BLOCK = 1U << 30U
};

}  // namespace ark::es2panda::checker

template <>
struct enumbitops::IsAllowedType<ark::es2panda::checker::CheckerStatus> final : std::true_type {};

namespace ark::es2panda::checker {

using CapturedVarsMap = ArenaUnorderedMap<varbinder::Variable *, lexer::SourcePosition>;
struct ConditionObservation final {
    ir::Expression const *expression;
    bool value;

    bool operator==(ConditionObservation const &other) const noexcept
    {
        return expression == other.expression && value == other.value;
    }
};

struct FlowFacts final {
    std::vector<std::pair<varbinder::Variable const *, checker::Type *>> types;
    // Only predicates of stable source values may enter this path environment.
    std::vector<ConditionObservation> conditions;
    ConditionAlias const *aliases {nullptr};
};

using AssignedVariables = std::unordered_set<varbinder::Variable const *>;

class CheckerContext final {
public:
    explicit CheckerContext(Checker *checker, CheckerStatus newStatus) : CheckerContext(checker, newStatus, nullptr) {}

    explicit CheckerContext(Checker *checker, CheckerStatus newStatus, const ObjectType *containingClass)
        : CheckerContext(checker, newStatus, containingClass, nullptr)
    {
    }

    explicit CheckerContext(Checker *checker, CheckerStatus newStatus, const ObjectType *containingClass,
                            Signature const *containingSignature);

    CheckerContext() = delete;
    ~CheckerContext() = default;

    DEFAULT_COPY_SEMANTIC(CheckerContext);
    DEFAULT_MOVE_SEMANTIC(CheckerContext);

    [[nodiscard]] const CapturedVarsMap &CapturedVars() const noexcept
    {
        return capturedVars_;
    }

    [[nodiscard]] CapturedVarsMap &CapturedVars() noexcept
    {
        return capturedVars_;
    }

    [[nodiscard]] const CheckerStatus &Status() const noexcept
    {
        return status_;
    }

    [[nodiscard]] ObjectType *ContainingClass() const noexcept
    {
        return const_cast<ObjectType *>(containingClass_);
    }

    [[nodiscard]] Signature const *ContainingSignature() const noexcept;

    [[nodiscard]] CheckerStatus &Status() noexcept
    {
        return status_;
    }

    void SetContainingSignature(Signature const *containingSignature) noexcept;

    void SetContainingClass(ObjectType *containingClass) noexcept
    {
        containingClass_ = containingClass;
    }

    void AddCapturedVar(varbinder::Variable *var, const lexer::SourcePosition &pos)
    {
        capturedVars_.emplace(var, pos);
    }
    [[nodiscard]] ir::ArrowFunctionExpression *ContainingLambda() const noexcept
    {
        return containingLambda_;
    }

    void SetContainingLambda(ir::ArrowFunctionExpression *containingLambda) noexcept
    {
        containingLambda_ = containingLambda;
    }

    void ClearFlowFacts() noexcept
    {
        smartCasts_.clear();
        conditions_.clear();
        aliases_ = nullptr;
    }

    // Scope cleanup erases this binding's entry, never an outer alias origin.
    void RemoveSmartCast(varbinder::Variable const *const variable) noexcept
    {
        smartCasts_.erase(variable);
    }

    void SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept;

    [[nodiscard]] checker::Type *GetSmartCast(varbinder::Variable const *const variable) const noexcept;
    [[nodiscard]] FlowFacts SaveFlowFacts() const;
    void RestoreFlowFacts(FlowFacts const &other);
    void JoinFlowFacts(FlowFacts const &other);

    // LEGACY recurrent-header cover until value-definition flow replaces it.
    void InvalidateSmartCastsForLoopHeader(const ir::LoopStatement &loop) noexcept;

    // The current traversal retains abrupt kinds only when no normal edge remains.
    bool HasNormalContinuation() const noexcept
    {
        return (status_ & (CheckerStatus::MEET_RETURN | CheckerStatus::MEET_BREAK | CheckerStatus::MEET_CONTINUE |
                           CheckerStatus::MEET_THROW)) == 0;
    }

    // These are result-producing exits from executable visits in this body.
    // Diagnostic-only visits own a disposable copy of the context.
    std::vector<ir::ReturnStatement *> const &ReturnStatements() const noexcept
    {
        return returnStatements_;
    }
    void RecordReturn(ir::ReturnStatement *statement);

    void ClearCompletion() noexcept
    {
        status_ &= ~(CheckerStatus::MEET_RETURN | CheckerStatus::MEET_BREAK | CheckerStatus::MEET_CONTINUE |
                     CheckerStatus::MEET_THROW);
    }

    // Return the consumed abrupt-completion kinds. A zero result means a
    // normal edge remains; callers must preserve the union when every arm exits.
    [[nodiscard]] CheckerStatus TakeCompletion() noexcept
    {
        auto const rc = (status_ & (CheckerStatus::MEET_RETURN | CheckerStatus::MEET_BREAK |
                                    CheckerStatus::MEET_CONTINUE | CheckerStatus::MEET_THROW));
        status_ &= ~(CheckerStatus::MEET_RETURN | CheckerStatus::MEET_BREAK | CheckerStatus::MEET_CONTINUE |
                     CheckerStatus::MEET_THROW);
        return static_cast<CheckerStatus>(rc);
    }

    AssignedVariables GetReassignedVariablesInNode(const ir::AstNode *node) const;

    void RecordJump(ir::BreakStatement const *statement);
    void RecordJump(ir::ContinueStatement const *statement);
    // Consume matching jump snapshots and restore their join with the optional
    // normal predecessor. The result reports whether any predecessor exists.
    bool JoinBreaks(ir::Statement const *target, std::optional<FlowFacts> normal);
    bool JoinContinues(ir::LoopStatement const *target, std::optional<FlowFacts> normal);
    void CompleteFinally(ir::TryStatement const *statement, std::optional<FlowFacts> normal,
                         FlowFacts const &output, AssignedVariables const &written, CheckerStatus completion);
    friend class SavedCheckerContextStatus;

private:
    Checker *parent_;
    CheckerStatus status_;
    CapturedVarsMap capturedVars_;
    ArenaMap<varbinder::Variable const *, checker::Type *> smartCasts_;
    std::vector<ConditionObservation> conditions_;
    ConditionAlias const *aliases_ {nullptr};
    mutable std::shared_ptr<ConditionInputs> conditionInputs_;
    friend varbinder::Variable const *GetRefinementOrigin(CheckerContext const &state,
                                                         varbinder::Variable const *variable);
    friend void RecordInitializedAlias(Checker *checker, varbinder::Variable const *variable,
                                       ir::Expression const *initializer);
    friend void ApplyConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
    friend void RecordConditionValue(Checker *checker, ir::Expression *expression);
    friend void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
    const ObjectType *containingClass_ {nullptr};
    ir::ArrowFunctionExpression *containingLambda_ {nullptr};
    ir::ScriptFunction *containingFunction_ {nullptr};

    struct JumpState {
        ir::Statement const *target;
        ir::Statement const *jump;
        FlowFacts facts;
    };
    std::vector<JumpState> jumps_;
    std::vector<ir::ReturnStatement *> returnStatements_;

    void DiscardReturnsOverriddenByFinally(ir::TryStatement const *statement);
    void RecordJump(ir::Statement const *statement, ir::AstNode const *target, CheckerStatus completion);
    bool JoinJumps(ir::Statement const *target, bool isContinue, std::optional<FlowFacts> normal);
    FlowFacts TransferFinalizerFacts(FlowFacts const &input, FlowFacts const &output,
                                    AssignedVariables const &written);
};

class SavedCheckerContextStatus final {
public:
    explicit SavedCheckerContextStatus(CheckerContext *context, CheckerStatus const status)
        : context_(context), preStatus_(context_->status_)
    {
        context_->status_ = context_->status_ | status;
    }

    ~SavedCheckerContextStatus()
    {
        context_->status_ = preStatus_;
    }

    NO_COPY_SEMANTIC(SavedCheckerContextStatus);
    DEFAULT_MOVE_SEMANTIC(SavedCheckerContextStatus);

private:
    CheckerContext *context_;
    CheckerStatus preStatus_;
};
}  // namespace ark::es2panda::checker

#endif
