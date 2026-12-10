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

#include "checker/checker.h"
#include "checker/controlFlow.h"
#include "checker/flowState.h"
#include "checker/flowTypes.h"
#include "checker/literalValue.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/catchClause.h"
#include "ir/base/property.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsNonNullExpression.h"
#include "util/helpers.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <limits>
#include <memory>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>

namespace ark::es2panda::checker {

bool CanCompleteNormally(Checker const *checker, ir::Expression const *expression, Type const *type)
{
    // Invocation descriptors are not expression values. Only the selected
    // call result can establish that a call has no normal continuation.
    if (type == nullptr || type->IsMethodType() || type->IsExtensionFuncHelperType() || ContainsTypeError(type)) {
        return true;
    }
    auto *relation = checker->Relation();
    if (relation->IsSubtypeOf(type, checker->GlobalNeverType())) {
        return false;
    }
    if (expression->IsTSNonNullExpression()) {
        auto *operand = expression->AsTSNonNullExpression()->Expr()->TsType();
        // The assertion's recovered result type keeps later member diagnostics
        // meaningful. The emitted check still throws for a nullish operand.
        return operand == nullptr || !relation->IsNullishOnly(operand);
    }
    return true;
}

Type const *GetCompletedStoreType(Checker *checker, Type const *stored, varbinder::Variable const *variable)
{
    // Record the checked result after storage conversion. A refinement
    // requires proof that this result belongs to the binding's type.
    // Whether a read can use the type depends on later writes. Method and
    // accessor groups do not describe a variable's stored value.
    return HasLocalStorage(variable) && stored != nullptr && variable->TsType() != nullptr &&
                   !ContainsTypeError(stored) && checker->Relation()->IsSubtypeOf(stored, variable->TsType())
               ? stored
               : nullptr;
}

static bool ExpressionCanComplete(Checker *checker, ir::AstNode const *node)
{
    auto *expression = node->AsExpression();
    return CanCompleteNormally(checker, expression, expression->TsType());
}

static bool HasNonthrowingStore(Checker *checker, Type const *source, Type const *target)
{
    if (source == nullptr || target == nullptr || !checker->Relation()->IsSubtypeOf(source, target)) {
        return false;
    }
    // Source subtyping does not describe the representation chosen by
    // primitive lowering. Int <: Object still needs an allocating box when
    // the Int expression uses a scalar slot. Use the lowering's primitive
    // projection without unboxing symbolic bounds.
    auto *from = checker->MaybeUnboxType(checker->GetNormalizedType(source));
    auto *to = checker->MaybeUnboxType(checker->GetNormalizedType(target));
    return from->IsPrimitiveType() == to->IsPrimitiveType() && checker->Relation()->IsSubtypeOf(from, to);
}

static bool AssignmentConversionCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *assignment = node->AsAssignmentExpression();
    auto *right = assignment->Right()->TsType();
    auto *binding = assignment->Left()->Variable();
    return !HasLocalStorage(binding) || !HasNonthrowingStore(checker, right, binding->TsType()) ||
           right->IsBigIntType();
}

static bool ReturnConversionCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *statement = node->AsReturnStatement();
    auto *function = util::Helpers::GetContainingFunction(statement);
    if (function != nullptr && function->GetPreferredReturnType() == nullptr && function->Signature() != nullptr &&
        function->Signature()->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE)) {
        // The inferred result can require a conversion after the operand
        // completes. The operand's own type supplies no conversion proof.
        return true;
    }
    return !HasNonthrowingStore(checker, statement->Argument()->TsType(), statement->ReturnType());
}

static bool InitializerConversionCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *declaration = node->AsVariableDeclarator();
    auto *variable = declaration->Id()->AsIdentifier()->Variable();
    return variable == nullptr || !HasNonthrowingStore(checker, declaration->Init()->TsType(), variable->TsType());
}

static bool DefaultInitializationCanThrow([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    auto *binding = node->AsVariableDeclarator()->Id()->AsIdentifier()->Variable();
    auto *type = binding != nullptr ? binding->TsType() : nullptr;
    return type == nullptr || (type->IsObjectType() && type->AsObjectType()->IsBoxedPrimitive());
}

static bool AssertionCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *type = node->AsTSNonNullExpression()->Expr()->TsType();
    return type == nullptr || ContainsTypeError(type) || !checker->Relation()->IsDisjointFromNullish(type);
}

static bool SwitchCanFallThrough([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    return !node->AsSwitchStatement()->IsExhaustive();
}

static bool SwitchThrows([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    return node->AsSwitchStatement()->IsExhaustive();
}

static bool IsScalarLiteral(ir::Expression const *expression)
{
    return expression->IsNullLiteral() || expression->IsUndefinedLiteral() || expression->IsBooleanLiteral() ||
           expression->IsNumberLiteral() || expression->IsCharLiteral();
}

static bool EqualityCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *binary = node->AsBinaryExpression();
    auto *left = binary->Left()->TsType();
    auto *right = binary->Right()->TsType();
    auto *comparison = binary->OperationType();
    if (left == nullptr || right == nullptr || comparison == nullptr) {
        return true;
    }
    auto *relation = checker->Relation();
    return (!relation->IsNullishOnly(left) && !relation->IsNullishOnly(right)) ||
           !HasNonthrowingStore(checker, left, comparison) || !HasNonthrowingStore(checker, right, comparison);
}

static bool BinaryLeftConversionCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *binary = node->AsBinaryExpression();
    auto *left = binary->Left()->TsType();
    auto *operation = binary->OperationType();
    if (left == nullptr || operation == nullptr) {
        return true;
    }
    if (binary->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) {
        return left->IsPrimitiveType() && !left->IsVoidType();
    }
    if (binary->IsEquality()) {
        auto *right = binary->Right()->TsType();
        return right == nullptr || !HasNonthrowingStore(checker, left, operation) ||
               (left->IsNumericEnumType() && !checker->Relation()->IsNullishOnly(right));
    }
    if (left->IsEnumType()) {
        return true;  // The operation can extract the enum value before evaluating the right operand.
    }
    if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_PLUS && operation->IsStringType()) {
        return true;  // A string builder may be allocated before evaluating the right operand.
    }
    if (IsScalarLiteral(binary->Left())) {
        return false;
    }
    auto *bound = checker->Relation()->GetConversionBound(left);
    return bound == nullptr || (bound->IsObjectType() && bound->AsObjectType()->IsBoxedPrimitive());
}

static bool BinaryResultCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *binary = node->AsBinaryExpression();
    if (binary->IsEquality()) {
        return EqualityCanThrow(checker, node);
    }
    auto *operation = binary->OperationType();
    auto *right = binary->Right()->TsType();
    if (operation == nullptr || right == nullptr || !right->IsPrimitiveType() ||
        !checker->MaybeUnboxType(operation)->IsPrimitiveType() ||
        binary->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) {
        return true;
    }
    return binary->OperatorType() == lexer::TokenType::PUNCTUATOR_DIVIDE ||
           binary->OperatorType() == lexer::TokenType::PUNCTUATOR_MOD;
}

static bool ArrayAllocationPrecedesElements([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    auto *type = node->AsExpression()->TsType();
    // A tuple is constructed from evaluated arguments. Array literals
    // allocate storage before filling it.
    return type == nullptr || !type->IsTupleType();
}

static bool PacksRestBeforeArgument(Signature const *signature, ArenaVector<ir::Expression *> const &arguments,
                                   size_t argument, size_t implicitArguments)
{
    if (signature == nullptr) {
        return true;
    }
    if (argument + implicitArguments != signature->ArgCount() || !signature->HasRestParameter() ||
        signature->RestVar()->TsType()->IsTupleType()) {
        return false;
    }
    // Packing a single indexed spread first evaluates the array to copy.
    // Other array rest arguments fill storage allocated before their evaluation.
    return arguments.size() != argument + 1U || !arguments[argument]->IsSpreadElement() ||
           arguments[argument]->AsSpreadElement()->GetResolvedSpreadKind() !=
               ir::SpreadElement::ResolvedSpreadKind::INDEXABLE;
}

static bool ConstructorPacksRestBeforeArguments([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    auto *call = node->AsNewClassInstanceExpression();
    return PacksRestBeforeArgument(call->Signature(), call->GetArguments(), 0, 0);
}

static std::optional<bool> SkipsMemberCalleeEvaluation([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    auto *call = node->AsCallExpression();
    auto *signature = call->Signature();
    if (signature == nullptr) {
        return std::nullopt;
    }
    if (call->ArrowView() != nullptr || ir::GetExtensionReceiver(call) != nullptr) {
        return false;
    }
    return signature->HasSignatureFlag(SignatureFlags::STATIC) &&
           call->Callee()->AsMemberExpression()->GetComponentTypeMemberAccessors().empty();
}

static bool IdentifierCalleeCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *call = node->Parent()->AsCallExpression();
    auto *type = checker->GetNormalizedType(node->AsIdentifier()->TsType());
    return call->Signature() == nullptr || call->ArrowView() != nullptr || (type != nullptr && type->IsArrowType());
}

static bool MemberCalleeCanThrow(Checker *checker, ir::AstNode const *node)
{
    auto *member = node->AsMemberExpression();
    auto *call = member->Parent()->AsCallExpression();
    if (ir::GetExtensionReceiver(call) != nullptr) {
        return false;  // The receiver is evaluated as the extension's first argument.
    }
    auto *method = member->TsType();
    auto *receiver = member->ReceiverType();
    if (call->ArrowView() != nullptr || method == nullptr || !method->IsMethodType() || member->IsComputed() ||
        receiver == nullptr) {
        return true;
    }
    return !HasNonthrowingStore(checker, member->Object()->TsType(), receiver) ||
           !checker->Relation()->IsRuntimeSubtypeOf(member->Object()->TsType(), receiver);
}

static bool ArgumentConversionCanThrow(Checker *checker, Signature const *signature, ir::Expression const *argument,
                                       size_t index)
{
    if (argument->IsSpreadElement() || index >= signature->ArgCount() || !signature->HasFunction()) {
        return true;
    }
    auto *source = argument->TsType();
    auto *target = signature->Params()[index]->TsType();
    if (source == nullptr || target == nullptr ||
        (source != target &&
         (!HasNonthrowingStore(checker, source, target) || !checker->Relation()->IsRuntimeSubtypeOf(source, target)))) {
        return true;
    }
    // Code generation also adapts the argument to the declaration's slot.
    auto *declaration = signature->Function()->Signature();
    if (declaration == nullptr || index >= declaration->ArgCount()) {
        return true;
    }
    auto *slot = declaration->Params()[index]->TsType();
    return target != slot &&
           (!HasNonthrowingStore(checker, target, slot) || !checker->Relation()->IsRuntimeSubtypeOf(target, slot));
}

static bool CallArgumentBoundaryCanThrow(Checker *checker, ir::CallExpression const *call, size_t nextArgument)
{
    auto *signature = call->Signature();
    if (signature == nullptr) {
        return true;
    }
    auto const &arguments = call->Arguments();
    auto *receiver = ir::GetExtensionReceiver(call);
    bool const hasFactory = ir::GetFactoryClass(call) != nullptr;
    auto offset = receiver != nullptr || hasFactory ? 1U : 0U;
    if (hasFactory && nextArgument == 0) {
        return true;  // Materialize the factory before evaluating the first source argument.
    }
    if (PacksRestBeforeArgument(signature, arguments, nextArgument, offset)) {
        return true;
    }
    if (nextArgument != 0) {
        return ArgumentConversionCanThrow(checker, signature, arguments[nextArgument - 1], nextArgument - 1 + offset);
    }
    return receiver != nullptr && ArgumentConversionCanThrow(checker, signature, receiver, 0);
}

static std::optional<bool> CheckedTruth(Checker *checker, ir::AstNode const *node)
{
    auto *expression = node->AsExpression();
    if (expression->TsType() == nullptr) {
        return std::nullopt;
    }
    if (auto known = expression->ConditionValue(); known.has_value()) {
        return known;
    }
    // LEGACY conditional simplification still reads the completed source type.
    // Stable value observations belong to the analysis domains.
    return TryResolveConditionalTestValue(checker, expression);
}

static std::optional<bool> CheckedNullishness(Checker *checker, ir::AstNode const *node)
{
    auto *type = node->AsExpression()->TsType();
    if (type == nullptr) {
        return std::nullopt;
    }
    auto *relation = checker->Relation();
    if (relation->IsNullishOnly(type)) {
        return true;
    }
    return relation->IsDisjointFromNullish(type) ? std::optional<bool> {false} : std::nullopt;
}

template <bool VALUE>
static bool CanObserve([[maybe_unused]] Checker *checker, ir::AstNode const *node)
{
    auto *expression = node->AsExpression();
    return expression->TsType() == nullptr || expression->ConditionValue().value_or(VALUE) == VALUE;
}

static bool IsShortCircuit(ir::AstNode const *node)
{
    if (!node->IsBinaryExpression()) {
        return false;
    }
    auto op = node->AsBinaryExpression()->OperatorType();
    return op == lexer::TokenType::PUNCTUATOR_LOGICAL_AND || op == lexer::TokenType::PUNCTUATOR_LOGICAL_OR ||
           op == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING;
}

static bool HasAlternativeEntries(ir::AstNode const *source)
{
    if (source->IsConditionalExpression() || IsShortCircuit(source)) {
        return true;
    }
    auto *parent = source->Parent();
    if (parent == nullptr) {
        return false;
    }
    return parent->IsConditionalExpression() || IsShortCircuit(parent);
}

// A declarator or statement expression owns its children, including
// conversion and storage steps. Loop preparation checks them as a unit.
static bool HasEvaluationRange(ir::AstNode const *source)
{
    auto *parent = source->Parent();
    return source->IsVariableDeclarator() ||
           (parent != nullptr && parent->IsStatement() &&
            (!parent->IsVariableDeclarator() || parent->AsVariableDeclarator()->Init() != source));
}

class ControlFlowBuilder final {
public:
    explicit ControlFlowBuilder(ControlFlowGraph *graph, bool bound) : graph_(graph), bound_(bound) {}

    FlowPoint Build(ir::AstNode const *root, FlowPoint exit)
    {
        Context context;
        context.exception = {graph_->ExceptionExit(), nullptr};
        return Build(root, exit, context);
    }

private:
    static constexpr size_t NO_JUMP = std::numeric_limits<size_t>::max();
    struct Finalizer;

    struct Destination final {
        FlowPoint point;
        Finalizer const *enclosingFinalizer;

        bool operator==(Destination const &other) const
        {
            return point == other.point && enclosingFinalizer == other.enclosingFinalizer;
        }
    };

    struct JumpTarget final {
        ir::AstNode const *source;
        Destination destination;
        size_t outer;
    };

    struct Context final {
        size_t breaks {NO_JUMP};
        size_t continues {NO_JUMP};
        Finalizer *finalizer {nullptr};
        Destination exception {};
    };

    struct Finalizer final {
        ir::AstNode const *const body;
        Context const outer;
        std::unordered_map<FlowPoint, FlowPoint> entries;
    };

    size_t AddJumpTarget(ir::AstNode const *source, Destination destination, size_t outer)
    {
        jumps_.push_back({source, destination, outer});
        return jumps_.size() - 1U;
    }

    std::optional<Destination> FindJumpTarget(ir::AstNode const *source, Context const &context) const
    {
        bool const isContinue = source->IsContinueStatement();
        auto *target = isContinue ? source->AsContinueStatement()->Target() : source->AsBreakStatement()->Target();
        for (auto jump = isContinue ? context.continues : context.breaks; jump != NO_JUMP; jump = jumps_[jump].outer) {
            if (jumps_[jump].source == target) {
                return jumps_[jump].destination;
            }
        }
        return std::nullopt;
    }

    bool HasSameDestinations(Finalizer const &instance, Context const &outer) const
    {
        auto const &previous = instance.outer;
        if (previous.finalizer != outer.finalizer || !(previous.exception == outer.exception)) {
            return false;
        }
        if (previous.breaks == outer.breaks && previous.continues == outer.continues) {
            return true;
        }
        // A copy of an enclosing loop can allocate different destinations.
        // They distinguish this finalizer only if its syntax jumps to them.
        return !instance.body->IsAnyChild([&](auto const *node) {
            return (node->IsBreakStatement() || node->IsContinueStatement()) &&
                   !(FindJumpTarget(node, previous) == FindJumpTarget(node, outer));
        });
    }

    Finalizer &FinalizerFor(ir::AstNode const *body, Context const &outer)
    {
        auto [first, last] = finalizers_.equal_range(body);
        for (; first != last; ++first) {
            if (HasSameDestinations(first->second, outer)) {
                return first->second;
            }
        }
        // A finalizer can occur inside another finalizer's execution paths.
        // Share the graph for identical lexical destinations and the same
        // pending continuation. Distinct break targets must remain distinct.
        return finalizers_.emplace(body, Finalizer {body, outer, {}})->second;
    }

    FlowPoint Add(FlowOperation operation, ir::AstNode const *source, std::vector<FlowPoint> successors = {})
    {
        auto point = graph_->nodes_.size();
        graph_->nodes_.push_back({operation, source, std::move(successors)});
        if (source != nullptr) {
            graph_->sourcePoints_[source].push_back(point);
        }
        return point;
    }

    FlowPoint Store(FlowOperation operation, ir::AstNode const *source, ir::AstNode const *converted, FlowPoint next)
    {
        auto point = Add(operation, source, {next});
        if (converted != nullptr) {
            graph_->storeSources_.emplace_back(point, converted);
        }
        return point;
    }

    void Connect(FlowPoint from, FlowPoint to)
    {
        auto &successors = graph_->nodes_[from].successors;
        if (std::find(successors.begin(), successors.end(), to) == successors.end()) {
            successors.push_back(to);
        }
    }

    void ConnectWhen(FlowPoint from, FlowPoint to,
                     std::variant<ControlFlowGraph::EdgeCondition, ControlFlowGraph::CallArgumentBoundary> condition)
    {
        Connect(from, to);
        graph_->conditionalEdges_.push_back({from, to, condition});
    }

    FlowPoint Branch(ir::Expression const *expression, FlowPoint whenTrue, FlowPoint whenFalse,
                     ControlFlowGraph::BranchResult result)
    {
        auto point = Add(FlowOperation::NONE, expression, {whenTrue, whenFalse});
        graph_->branches_.push_back({point, whenTrue, whenFalse, result});
        return point;
    }

    FlowPoint Finalize(Finalizer &finalizer, FlowPoint destination)
    {
        if (auto found = finalizer.entries.find(destination); found != finalizer.entries.end()) {
            return found->second;
        }
        auto entry = Add(FlowOperation::FINALLY_ENTRY, finalizer.body);
        finalizer.entries.emplace(destination, entry);
        auto exit = Add(FlowOperation::FINALLY_EXIT, finalizer.body, {destination});
        Connect(entry, Build(finalizer.body, exit, finalizer.outer));
        return entry;
    }

    FlowPoint Route(Destination destination, Finalizer *finalizer)
    {
        if (finalizer == destination.enclosingFinalizer) {
            return destination.point;
        }
        ES2PANDA_ASSERT(finalizer != nullptr);
        auto next = Route(destination, finalizer->outer.finalizer);
        return Finalize(*finalizer, next);
    }

    FlowPoint Exception(Context const &context)
    {
        return Route(context.exception, context.finalizer);
    }

    FlowPoint Conversion(ir::AstNode const *source, FlowPoint next, Context const &context,
                         std::variant<ControlFlowGraph::EdgeCondition, ControlFlowGraph::CallArgumentBoundary> condition)
    {
        auto point = Add(FlowOperation::NONE, source, {next});
        auto exceptional = Exception(context);
        if (exceptional != next) {
            ConnectWhen(point, exceptional, condition);
        }
        return point;
    }

    FlowPoint Complete(ir::AstNode const *node, FlowPoint next, Context const &context, bool mayThrow,
                       FlowOperation operation = FlowOperation::NONE,
                       ControlFlowGraph::EdgeCondition canThrow = nullptr)
    {
        auto point = Add(operation, node);
        auto exception = mayThrow ? std::optional<FlowPoint> {Exception(context)} : std::nullopt;
        if (node->IsExpression() && exception != next) {
            ConnectWhen(point, next, ExpressionCanComplete);
        } else {
            Connect(point, next);
        }
        if (exception.has_value() && *exception != next) {
            if (canThrow == nullptr) {
                Connect(point, *exception);
            } else {
                ConnectWhen(point, *exception, canThrow);
            }
        }
        return point;
    }

    FlowPoint Sequence(ir::AstNode const *node, FlowPoint next, Context const &context, bool betweenChildren = false)
    {
        std::vector<ir::AstNode const *> children;
        node->Iterate([&](auto *child) { children.push_back(child); });
        for (auto it = children.rbegin(); it != children.rend(); ++it) {
            if (betweenChildren && (*it)->IsExpression() && !(*it)->AsExpression()->IsTypeNode()) {
                next = Add(FlowOperation::NONE, node, {next, Exception(context)});
            }
            next = Build(*it, next, context);
        }
        return next;
    }

    FlowPoint Evaluation(ir::AstNode const *source, FlowPoint entry, FlowPoint exit,
                         std::optional<FlowPoint> otherExit = std::nullopt)
    {
        if (bound_ && (HasEvaluationRange(source) || HasAlternativeEntries(source))) {
            ControlFlowGraph::Evaluation range {entry, exit, otherExit};
            auto [record, inserted] = graph_->evaluations_.try_emplace(source, range);
            if (!inserted) {
                if (auto *first = std::get_if<ControlFlowGraph::Evaluation>(&record->second); first != nullptr) {
                    record->second = std::vector<ControlFlowGraph::Evaluation> {*first, range};
                } else {
                    std::get<std::vector<ControlFlowGraph::Evaluation>>(record->second).push_back(range);
                }
            }
        }
        return entry;
    }

    FlowPoint Predicate(ir::Expression const *expression, FlowPoint whenTrue, FlowPoint whenFalse,
                        Context const &context)
    {
        // Each outcome follows evaluation of the operands that produce it.
        auto yes = Add(FlowOperation::CONDITION_TRUE, expression);
        auto no = Add(FlowOperation::CONDITION_FALSE, expression);
        ConnectWhen(yes, whenTrue, CanObserve<true>);
        ConnectWhen(no, whenFalse, CanObserve<false>);
        auto finish = [&](FlowPoint entry) { return Evaluation(expression, entry, yes, no); };
        whenTrue = yes;
        whenFalse = no;
        if (expression->IsUnaryExpression() &&
            expression->AsUnaryExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            return finish(Predicate(expression->AsUnaryExpression()->Argument(), whenFalse, whenTrue, context));
        }
        if (expression->IsBinaryExpression()) {
            auto *binary = expression->AsBinaryExpression();
            if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
                return finish(Predicate(binary->Left(), Predicate(binary->Right(), whenTrue, whenFalse, context),
                                        whenFalse, context));
            }
            if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
                return finish(Predicate(binary->Left(), whenTrue,
                                        Predicate(binary->Right(), whenTrue, whenFalse, context), context));
            }
        }
        if (expression->IsConditionalExpression()) {
            auto *conditional = expression->AsConditionalExpression();
            auto trueResult = Complete(expression, whenTrue, context, true);
            auto falseResult = Complete(expression, whenFalse, context, true);
            return finish(Predicate(conditional->Test(),
                                    Predicate(conditional->Consequent(), trueResult, falseResult, context),
                                    Predicate(conditional->Alternate(), trueResult, falseResult, context), context));
        }
        if (auto known = GetLiteralTruthiness(expression); known.has_value()) {
            return finish(Expression(expression, *known ? whenTrue : whenFalse, context));
        }
        auto decision = Branch(expression, whenTrue, whenFalse, CheckedTruth);
        return finish(Expression(expression, decision, context));
    }

    FlowPoint Nullish(ir::Expression const *expression, FlowPoint whenNullish, FlowPoint whenPresent,
                      Context const &context)
    {
        auto nil = Add(FlowOperation::NULLISH, expression, {whenNullish});
        auto present = Add(FlowOperation::NON_NULLISH, expression, {whenPresent});
        auto decision = Branch(expression, nil, present, CheckedNullishness);
        return Expression(expression, decision, context);
    }

    FlowPoint Lvalue(ir::Expression const *expression, FlowPoint next, Context const &context, bool read)
    {
        if (expression->IsIdentifier()) {
            return read ? Add(FlowOperation::READ, expression, {next}) : next;
        }
        if (expression->IsMemberExpression()) {
            auto *member = expression->AsMemberExpression();
            if (read) {
                next = Add(FlowOperation::READ, expression, {next});
            }
            if (member->IsComputed()) {
                next = Build(member->Property(), next, context);
            }
            return Build(member->Object(), next, context);
        }
        return Build(expression, next, context);
    }

    FlowPoint Call(ir::CallExpression const *call, FlowPoint next, Context const &context)
    {
        auto entry = Complete(call, next, context, true);
        auto const &arguments = call->Arguments();
        if (auto *trailing = call->TrailingLambda(); trailing != nullptr) {
            entry = Build(trailing, entry, context);
            entry = Conversion(call, entry, context, ControlFlowGraph::CallArgumentBoundary {arguments.size()});
        }
        for (size_t i = arguments.size(); i != 0; --i) {
            entry = Build(arguments[i - 1], entry, context);
            // Conversion of the previous operand and preparation of the next
            // rest packet see the same stores. The last conversion can share
            // the invocation's exceptional edge.
            entry = Conversion(call, entry, context, ControlFlowGraph::CallArgumentBoundary {i - 1});
        }
        auto *callee = call->Callee();
        if (callee->IsMemberExpression()) {
            auto access = Complete(callee, entry, context, true, FlowOperation::NONE, MemberCalleeCanThrow);
            return Branch(call, entry, Lvalue(callee, access, context, true), SkipsMemberCalleeEvaluation);
        }
        if (callee->IsIdentifier()) {
            auto *identifier = callee->AsIdentifier();
            return identifier->IsReference()
                       ? Complete(identifier, entry, context, !HasLocalStorage(identifier->Variable()),
                                  FlowOperation::READ, IdentifierCalleeCanThrow)
                       : entry;
        }
        return Build(callee, entry, context);
    }

    FlowPoint PatternStores(ir::Destructuring const *pattern, FlowPoint next, Context const &context)
    {
        auto const &elements = pattern->Elements();
        if (std::any_of(elements.begin(), elements.end(),
                        [](auto *element) { return element->IsRestElement() || element->IsAssignmentPattern(); })) {
            // Rejected patterns still receive source diagnostics. Their
            // bindings cannot supply a checked element store.
            return UnknownWrites(pattern, Add(FlowOperation::NONE, pattern, {next, Exception(context)}));
        }
        for (auto element = elements.rbegin(); element != elements.rend(); ++element) {
            if ((*element)->IsOmittedExpression()) {
                continue;
            }
            auto *target = *element;
            auto store = Store(FlowOperation::WRITE, target, target->IsIdentifier() ? target : nullptr, next);
            // The lowering evaluates a target reference, extracts its element,
            // then stores it. Extraction/conversion can fail before that store.
            auto extracted = Add(FlowOperation::NONE, pattern, {store, Exception(context)});
            next = Lvalue(*element, extracted, context, false);
        }
        return next;
    }

    FlowPoint Assignment(ir::AssignmentExpression const *assignment, FlowPoint next, Context const &context)
    {
        auto *left = assignment->Left();
        auto *right = assignment->Right();
        if (left->IsDestructuring()) {
            // Targets receive no initialization fact until the RHS has finished.
            return Build(right, PatternStores(left->AsDestructuring(), next, context), context);
        }
        auto store = Store(FlowOperation::WRITE, left, left->IsIdentifier() ? assignment : nullptr, next);
        bool plainLocal = assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION &&
                          left->IsIdentifier() && HasLocalStorage(left->AsIdentifier()->Variable());
        // A local reference requires no evaluation before the RHS. Its
        // conversion and any bigint allocation happen before the store.
        auto converted = Complete(assignment, store, context, true, FlowOperation::NONE,
                                  plainLocal ? AssignmentConversionCanThrow : nullptr);
        auto rhs = Build(right, converted, context);
        if (!plainLocal) {
            rhs = Add(FlowOperation::NONE, assignment, {rhs, Exception(context)});
        }
        return Lvalue(left, rhs, context, assignment->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    }

    FlowPoint UnknownWrites(ir::AstNode const *node, FlowPoint next)
    {
        if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier())) {
            return Add(FlowOperation::UNKNOWN_WRITE, node, {next});
        }
        node->Iterate([&](auto *child) { next = UnknownWrites(child, next); });
        return next;
    }

    FlowPoint Expression(ir::Expression const *expression, FlowPoint next, Context const &context)
    {
        if (expression->IsTypeNode()) {
            return next;
        }
        if (expression->IsArrowFunctionExpression()) {
            // Materializing the closure can allocate before its value exists.
            return Add(FlowOperation::FUNCTION, expression, {next, Exception(context)});
        }
        if (expression->IsIdentifier()) {
            auto *identifier = expression->AsIdentifier();
            if (!identifier->IsReference()) {
                return next;
            }
            auto *parent = identifier->Parent();
            if (parent != nullptr && parent->IsProperty()) {
                auto *property = parent->AsProperty();
                if (property->Key() == identifier && property->Value() != identifier && !property->IsComputed()) {
                    return next;
                }
            }
            auto *variable = identifier->Variable();
            return Complete(expression, next, context, !HasLocalStorage(variable), FlowOperation::READ);
        }
        if (expression->IsThisExpression()) {
            return Add(FlowOperation::READ, expression, {next});
        }
        if (expression->IsAssignmentExpression()) {
            return Assignment(expression->AsAssignmentExpression(), next, context);
        }
        if (expression->IsUpdateExpression()) {
            auto *operand = expression->AsUpdateExpression()->Argument();
            auto write = Add(FlowOperation::WRITE, operand, {next});
            return Lvalue(operand, Complete(expression, write, context, true), context, true);
        }
        if (expression->IsAwaitExpression()) {
            // Evaluate the argument before suspension. A rejected promise can
            // enter a catch after other activations have replaced captures.
            auto suspended = Add(FlowOperation::SUSPEND, expression, {Complete(expression, next, context, true)});
            auto conversion = Add(FlowOperation::NONE, expression, {suspended, Exception(context)});
            return Build(expression->AsAwaitExpression()->Argument(), conversion, context);
        }
        if (expression->IsTSNonNullExpression()) {
            auto *operand = expression->AsTSNonNullExpression()->Expr();
            // The assertion examines the result of its operand. A handler can
            // observe the operand's stores if the assertion itself fails.
            auto checked = Add(FlowOperation::NON_NULLISH, operand, {next});
            auto assertion = Complete(expression, checked, context, true, FlowOperation::NONE, AssertionCanThrow);
            return Build(operand, assertion, context);
        }
        if (expression->IsConditionalExpression()) {
            auto *conditional = expression->AsConditionalExpression();
            auto result = Complete(expression, next, context, true);
            return Predicate(conditional->Test(), Build(conditional->Consequent(), result, context),
                             Build(conditional->Alternate(), result, context), context);
        }
        if (expression->IsBinaryExpression()) {
            auto *binary = expression->AsBinaryExpression();
            if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ||
                binary->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
                auto result = Complete(expression, next, context, true);
                return Predicate(expression, result, result, context);
            }
            if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
                auto result = Complete(expression, next, context, true);
                return Nullish(binary->Left(), Build(binary->Right(), result, context), result, context);
            }
            // Lowering evaluates the left operand, adapts its representation,
            // then evaluates the right. String concatenation can also allocate
            // after the left operand. Comparison and arithmetic follow both.
            auto result = Complete(binary, next, context, true, FlowOperation::NONE, BinaryResultCanThrow);
            auto right = Build(binary->Right(), result, context);
            auto left = Conversion(binary, right, context, BinaryLeftConversionCanThrow);
            return Build(binary->Left(), left, context);
        }
        if (expression->IsMemberExpression()) {
            return Lvalue(expression, Complete(expression, next, context, true), context, true);
        }
        if (expression->IsTSAsExpression()) {
            auto *cast = expression->AsTSAsExpression();
            auto checked = Add(FlowOperation::TYPE_CAST, cast, {next});
            return Build(cast->Expr(), Complete(cast, checked, context, true), context);
        }
        if (expression->IsCallExpression()) {
            return Call(expression->AsCallExpression(), next, context);
        }
        if (expression->IsNewMultiDimArrayInstanceExpression()) {
            return Sequence(expression, Complete(expression, next, context, true), context, true);
        }
        if (expression->IsNewClassInstanceExpression()) {
            auto arguments = Sequence(expression, Complete(expression, next, context, true), context, true);
            return Conversion(expression, arguments, context, ConstructorPacksRestBeforeArguments);
        }
        if (expression->IsNewArrayInstanceExpression()) {
            auto *array = expression->AsNewArrayInstanceExpression();
            auto fill = Build(array->Initializer(), Complete(array, next, context, true), context);
            auto allocate = Add(FlowOperation::NONE, array, {fill, Exception(context)});
            return Build(array->Dimension(), allocate, context);
        }
        if (expression->IsArrayExpression() || expression->IsObjectExpression() || expression->IsTemplateLiteral()) {
            // Array and object literals fill allocated storage. Template
            // interpolation can append to a builder allocated before its
            // first operand. Filling or appending can throw after each operand.
            auto result = Complete(expression, next, context, true);
            auto operands = Sequence(expression, result, context, true);
            return expression->IsArrayExpression()
                       ? Conversion(expression, operands, context, ArrayAllocationPrecedesElements)
                       : Add(FlowOperation::NONE, expression, {operands, Exception(context)});
        }
        bool const mayThrow = expression->IsUnaryExpression() || expression->IsTypeofExpression() ||
                              expression->IsBigIntLiteral() || expression->IsStringLiteral() ||
                              expression->IsClassLiteral() || expression->IsSpreadElement();
        return Sequence(expression, Complete(expression, next, context, mayThrow), context);
    }

    FlowPoint Loop(ir::AstNode const *node, FlowPoint next, Context context)
    {
        next = Add(FlowOperation::LOOP_EXIT, node, {next});
        auto head = Add(FlowOperation::LOOP_HEADER, node);
        auto update = Add(FlowOperation::LOOP_TAIL, node);
        Destination const breakDestination {next, context.finalizer};
        context.breaks = AddJumpTarget(node, breakDestination, context.breaks);
        context.continues = AddJumpTarget(node, {update, context.finalizer}, context.continues);
        auto *parent = node->Parent();
        bool const labelled = parent != nullptr && parent->IsLabelledStatement() &&
                              parent->AsLabelledStatement()->ContinueTarget() == node &&
                              parent->AsLabelledStatement()->Body() == node;
        // Both forms of break leave the same loop and cross the same finalizers.
        if (labelled) {
            context.breaks = AddJumpTarget(parent, breakDestination, context.breaks);
        }
        if (node->IsWhileStatement()) {
            auto *loop = node->AsWhileStatement();
            Connect(update, head);
            auto body = Add(FlowOperation::LOOP_BODY, node, {Build(loop->Body(), head, context)});
            Connect(head, Predicate(loop->Test(), body, next, context));
            return head;
        }
        if (node->IsDoWhileStatement()) {
            auto *loop = node->AsDoWhileStatement();
            auto body = Build(loop->Body(), update, context);
            Connect(update, Predicate(loop->Test(), head, next, context));
            Connect(head, body);
            return head;
        }
        if (node->IsForUpdateStatement()) {
            auto *loop = node->AsForUpdateStatement();
            Connect(update, Build(loop->Update(), head, context));
            auto body = Add(FlowOperation::LOOP_BODY, node, {Build(loop->Body(), update, context)});
            Connect(head, loop->Test() == nullptr ? body : Predicate(loop->Test(), body, next, context));
            return Build(loop->Init(), head, context);
        }
        auto *loop = node->AsForOfStatement();
        Connect(update, head);
        auto body = Build(loop->Body(), head, context);
        auto *left = loop->Left();
        auto bodyEntry = body;
        if (left->IsVariableDeclaration()) {
            auto const &declarations = left->AsVariableDeclaration()->Declarators();
            for (auto it = declarations.rbegin(); it != declarations.rend(); ++it) {
                body = Add(FlowOperation::DECLARATION, *it, {Store(FlowOperation::WRITE, *it, *it, body)});
            }
        } else {
            auto store = Store(FlowOperation::WRITE, left, left->IsIdentifier() ? left : nullptr, body);
            body = Lvalue(left->AsExpression(), store, context, false);
        }
        // Iterator creation/next may throw before the next iteration's store.
        Connect(head, Evaluation(left, body, bodyEntry));
        Connect(head, next);
        Connect(head, Exception(context));
        return Build(loop->Right(), head, context);
    }

    FlowPoint Switch(ir::SwitchStatement const *statement, FlowPoint next, Context context)
    {
        next = Add(FlowOperation::STATEMENT_EXIT, statement, {next});
        context.breaks = AddJumpTarget(statement, {next, context.finalizer}, context.breaks);
        auto const &cases = statement->Cases();
        bool const literalTests = HasOnlyLiteralCases(statement);
        std::vector<FlowPoint> bodies(cases.size());
        auto fallthrough = next;
        for (size_t i = cases.size(); i > 0; --i) {
            auto *clause = cases[i - 1];
            auto body = Add(FlowOperation::CASE_END, clause, {fallthrough});
            auto const &statements = clause->Consequent();
            for (auto it = statements.rbegin(); it != statements.rend(); ++it) {
                body = Build(*it, body, context);
            }
            fallthrough = Add(FlowOperation::CASE_BODY, clause, {body});
            bodies[i - 1] = fallthrough;
        }
        auto fallback =
            std::find_if(cases.begin(), cases.end(), [](auto *clause) { return clause->Test() == nullptr; });
        FlowPoint search;
        if (fallback != cases.end()) {
            search = bodies[static_cast<size_t>(fallback - cases.begin())];
        } else {
            search = Add(FlowOperation::NONE, statement);
            auto exceptional = Exception(context);
            if (next == exceptional) {
                Connect(search, next);
            } else {
                ConnectWhen(search, next, SwitchCanFallThrough);
                ConnectWhen(search, exceptional, SwitchThrows);
            }
        }
        std::vector<FlowPoint> matches;
        auto unmatched = search;
        bool mayAllocate = false;
        for (size_t i = cases.size(); i > 0; --i) {
            auto *clause = cases[i - 1];
            if (clause->Test() != nullptr) {
                auto match = Add(FlowOperation::CASE_MATCH, clause, {bodies[i - 1]});
                if (literalTests) {
                    // Literal labels cannot read or replace a local or
                    // suspend. All outcomes follow the same incoming state.
                    matches.push_back(match);
                    if (search == unmatched) {
                        search = Add(FlowOperation::CASE_MISS, clause, {unmatched});
                    }
                    mayAllocate |= !IsScalarLiteral(clause->Test());
                } else {
                    auto miss = Add(FlowOperation::CASE_MISS, clause, {search});
                    auto decision = Add(FlowOperation::NONE, clause, {match, miss});
                    search = Build(clause->Test(), decision, context);
                }
            }
        }
        if (!matches.empty()) {
            matches.push_back(search);
            if (mayAllocate) {
                matches.push_back(Exception(context));
            }
            search = Add(FlowOperation::SWITCH_DISPATCH, statement, std::move(matches));
        }
        return Build(statement->Discriminant(), search, context);
    }

    FlowPoint Try(ir::TryStatement const *statement, FlowPoint next, Context context)
    {
        next = Add(FlowOperation::STATEMENT_EXIT, statement, {next});
        auto normal = next;
        if (auto *body = statement->FinallyBlock(); body != nullptr) {
            context.finalizer = &FinalizerFor(body, context);
            normal = Finalize(*context.finalizer, next);
        }
        if (statement->CatchClauses().empty()) {
            return Build(statement->Block(), normal, context);
        }
        auto dispatch = Add(FlowOperation::CATCH_DISPATCH, statement);
        // Catch types may be erased; do not omit a possible handler on the
        // strength of source syntax alone. Typed exception filtering is a
        // separate precision improvement over this conservative dispatch.
        Connect(dispatch, Exception(context));
        for (auto *clause : statement->CatchClauses()) {
            Connect(dispatch, Build(clause->Body(), normal, context));
        }
        context.exception = {dispatch, context.finalizer};
        return Build(statement->Block(), normal, context);
    }

    FlowPoint Jump(ir::AstNode const *node, Context const &context)
    {
        if (auto destination = FindJumpTarget(node, context); destination.has_value()) {
            return Route(*destination, context.finalizer);
        }
        // A region graph can jump outside its root. That completion is terminal.
        return Route({Add(FlowOperation::NONE, node), nullptr}, context.finalizer);
    }

    FlowPoint Build(ir::AstNode const *node, FlowPoint next, Context const &context)
    {
        if (node == nullptr || (node->IsExpression() && node->AsExpression()->IsTypeNode()) ||
            node->IsTSTypeParameterInstantiation() || node->IsTSTypeParameterDeclaration() ||
            node->IsAnnotationUsage() || node->IsParameterExpression()) {
            // Type argument lists and annotations can inherit Expression or
            // Statement without representing runtime evaluation of their children.
            return next;
        }
        if (node->IsIdentifier() && node->Parent() != nullptr && node->Parent()->IsForOfStatement() &&
            node->Parent()->AsForOfStatement()->Left() == node) {
            // A standalone iteration-binding query is a store, not a load of
            // the binding's old value. Iterator next/conversion can throw first.
            auto store = Store(FlowOperation::WRITE, node, node, next);
            return Add(FlowOperation::NONE, node, {store, Exception(context)});
        }
        if (node->IsExpression()) {
            return Evaluation(node, Expression(node->AsExpression(), next, context), next);
        }
        FlowPoint entry = next;
        if (node->IsScriptFunction() || node->IsMethodDefinition()) {
            entry = Add(FlowOperation::FUNCTION, node, {next});
        } else if (node->IsClassDeclaration() || node->IsClassDefinition() || node->IsStructDeclaration()) {
            entry = Add(FlowOperation::CLASS, node, {next});
        } else if (node->IsWhileStatement() || node->IsDoWhileStatement() || node->IsForUpdateStatement() ||
                   node->IsForOfStatement()) {
            entry = Loop(node, next, context);
        } else if (node->IsIfStatement()) {
            auto *statement = node->AsIfStatement();
            next = Add(FlowOperation::STATEMENT_EXIT, node, {next});
            entry = Predicate(statement->Test(), Build(statement->Consequent(), next, context),
                              Build(statement->Alternate(), next, context), context);
        } else if (node->IsSwitchStatement()) {
            entry = Switch(node->AsSwitchStatement(), next, context);
        } else if (node->IsLabelledStatement()) {
            next = Add(FlowOperation::STATEMENT_EXIT, node, {next});
            auto labelledContext = context;
            labelledContext.breaks = AddJumpTarget(node, {next, context.finalizer}, context.breaks);
            entry = Build(node->AsLabelledStatement()->Body(), next, labelledContext);
        } else if (node->IsTryStatement()) {
            entry = Try(node->AsTryStatement(), next, context);
        } else if (node->IsBreakStatement() || node->IsContinueStatement()) {
            entry = Jump(node, context);
        } else if (node->IsReturnStatement()) {
            auto exit = graph_->FindPoint(node, FlowOperation::RETURN_EXIT);
            if (!exit.has_value()) {
                exit = Add(FlowOperation::RETURN_EXIT, node);
            }
            auto *statement = node->AsReturnStatement();
            auto continuation = Route({*exit, nullptr}, context.finalizer);
            if (statement->Argument() != nullptr) {
                // The return conversion happens before crossing finalizers and
                // can itself throw (for example while allocating a boxed value).
                continuation = Conversion(node, continuation, context, ReturnConversionCanThrow);
            }
            entry = Build(statement->Argument(), continuation, context);
        } else if (node->IsThrowStatement()) {
            entry = Build(node->AsThrowStatement()->Argument(), Exception(context), context);
        } else if (node->IsVariableDeclarator()) {
            auto *declaration = node->AsVariableDeclarator();
            if (declaration->Id()->IsDestructuring()) {
                auto *pattern = declaration->Id()->AsDestructuring();
                entry = Build(declaration->Init(), PatternStores(pattern, next, context), context);
                auto const &elements = pattern->Elements();
                for (auto element = elements.rbegin(); element != elements.rend(); ++element) {
                    if (!(*element)->IsOmittedExpression()) {
                        entry = Add(FlowOperation::DECLARATION, *element, {entry});
                    }
                }
                return Evaluation(node, entry, next);
            }
            if (declaration->Parent() != nullptr && declaration->Parent()->Parent() != nullptr &&
                declaration->Parent()->Parent()->IsForOfStatement()) {
                auto store = Store(FlowOperation::WRITE, node, node, next);
                entry = Add(FlowOperation::DECLARATION, node,
                            {Add(FlowOperation::NONE, node, {store, Exception(context)})});
                return Evaluation(node, entry, next);
            }
            auto *initializer = declaration->Init();
            auto kind = initializer == nullptr ? FlowOperation::DEFAULT_INITIALIZATION : FlowOperation::WRITE;
            auto initialized = Store(kind, node, node, next);
            // A declaration publishes its value only after initialization.
            // LEGACY lowering effects can box either the initializer or the
            // default. Keep the exceptional prefix until lowering publishes
            // whether the selected representation allocates.
            auto condition = initializer != nullptr ? InitializerConversionCanThrow : DefaultInitializationCanThrow;
            initialized = Conversion(node, initialized, context, condition);
            entry = Add(FlowOperation::DECLARATION, node, {Build(declaration->Init(), initialized, context)});
            return Evaluation(node, entry, next);
        } else {
            entry = Sequence(node, next, context);
        }
        return node->IsStatement() && !node->IsVariableDeclarator() ? Add(FlowOperation::STATEMENT, node, {entry})
                                                                    : entry;
    }

    ControlFlowGraph *const graph_;
    bool const bound_;
    std::vector<JumpTarget> jumps_;
    std::unordered_multimap<ir::AstNode const *, Finalizer> finalizers_;
};

ControlFlowGraph::ControlFlowGraph(ir::AstNode const *boundRoot) : ControlFlowGraph(nullptr, boundRoot) {}

varbinder::Variable const *ControlFlowGraph::Node::WrittenVariable() const
{
    if (operation != FlowOperation::WRITE && operation != FlowOperation::UNKNOWN_WRITE &&
        operation != FlowOperation::DECLARATION && operation != FlowOperation::DEFAULT_INITIALIZATION) {
        return nullptr;
    }
    if (source->IsIdentifier()) {
        return source->AsIdentifier()->Variable();
    }
    if (source->IsVariableDeclarator() && source->AsVariableDeclarator()->Id()->IsIdentifier()) {
        return source->AsVariableDeclarator()->Id()->AsIdentifier()->Variable();
    }
    return nullptr;
}

bool ControlFlowGraph::Node::MayWrite(varbinder::Variable const *binding) const
{
    ES2PANDA_ASSERT(binding != nullptr);
    auto *written = WrittenVariable();
    return written == binding || (written == nullptr && operation == FlowOperation::UNKNOWN_WRITE);
}

ControlFlowGraph::ControlFlowGraph(Checker *checker, ir::AstNode const *root)
    : nodes_ {{FlowOperation::NONE, nullptr, {}}, {FlowOperation::NONE, nullptr, {}}},
      function_(root != nullptr ? util::Helpers::GetContainingFunction(root) : nullptr),
      entry_(ControlFlowBuilder(this, checker == nullptr).Build(root, NORMAL_EXIT))
{
    std::sort(conditionalEdges_.begin(), conditionalEdges_.end(),
              [](auto const &left, auto const &right) { return left.from < right.from; });
    std::sort(branches_.begin(), branches_.end(),
              [](auto const &left, auto const &right) { return left.point < right.point; });
    if (checker != nullptr) {
        Complete(checker, root);
    } else {
        reachable_ = Reachability({entry_});
    }
}

void ControlFlowGraph::Complete(Checker *checker, ir::AstNode const *root)
{
    auto disabled = DisabledEdges(checker, root, {}, {}, nullptr, &guardEdges_);
    for (auto const &entry : disabled) {
        auto &outgoing = nodes_[entry.first].successors;
        auto const &edges = entry.second;
        outgoing.erase(std::remove_if(outgoing.begin(), outgoing.end(),
                                      [&](FlowPoint successor) {
                                          return std::find(edges.begin(), edges.end(), successor) != edges.end();
                                      }),
                       outgoing.end());
    }
    for (auto [point, source] : std::exchange(storeSources_, {})) {
        auto &node = nodes_[point];
        node.storedType = GetCompletedStoreType(checker, source->AsTyped()->TsType(), node.WrittenVariable());
    }
    decltype(evaluations_) {}.swap(evaluations_);
    std::vector<ConditionalEdge> {}.swap(conditionalEdges_);
    std::vector<Branch> {}.swap(branches_);
    predecessors_.clear();
    reachable_ = Reachability({entry_});
}

std::vector<bool> ControlFlowGraph::Reachability(std::vector<FlowPoint> work, EdgeFilter const &allowed) const
{
    std::vector<bool> reachable(nodes_.size());
    for (auto entry : work) {
        reachable[entry] = true;
    }
    while (!work.empty()) {
        auto point = work.back();
        work.pop_back();
        for (auto successor : nodes_[point].successors) {
            if (!reachable[successor] && (!allowed || allowed(point, successor))) {
                reachable[successor] = true;
                work.push_back(successor);
            }
        }
    }
    return reachable;
}

bool ControlFlowGraph::IsDisabled(Edges const &edges, FlowPoint from, FlowPoint to)
{
    auto found = edges.find(from);
    return found != edges.end() && std::find(found->second.begin(), found->second.end(), to) != found->second.end();
}

Span<ControlFlowGraph::Evaluation const> ControlFlowGraph::EvaluationsOf(ir::AstNode const *source) const
{
    auto found = evaluations_.find(source);
    if (found == evaluations_.end()) {
        return {};
    }
    if (auto *only = std::get_if<Evaluation>(&found->second); only != nullptr) {
        return {only, 1};
    }
    return Span<Evaluation const>(std::get<std::vector<Evaluation>>(found->second));
}

std::optional<ControlFlowGraph::Evaluation> ControlFlowGraph::EvaluationOf(ir::AstNode const *source) const
{
    auto ranges = EvaluationsOf(source);
    return ranges.Empty() ? std::nullopt : std::optional<Evaluation> {ranges[ranges.Size() - 1U]};
}

std::vector<bool> ControlFlowGraph::CheckedReachability(Checker *checker, ir::AstNode const *root) const
{
    auto disabled = DisabledEdges(checker, root);
    return Reachability({entry_}, [&](FlowPoint from, FlowPoint to) { return !IsDisabled(disabled, from, to); });
}

ControlFlowGraph::EdgeFilter ControlFlowGraph::CheckedEdges(Checker *checker, ir::AstNode const *root,
                                                            FlowPoint entry, std::vector<FlowPoint> const &exits,
                                                            std::vector<FlowPoint> &reachable) const
{
    auto disabled = DisabledEdges(checker, root, entry, exits, &reachable);
    auto stops = exits;
    std::sort(stops.begin(), stops.end());
    return [disabled = std::move(disabled), stops = std::move(stops)](FlowPoint from, FlowPoint to) {
        return !std::binary_search(stops.begin(), stops.end(), from) && !IsDisabled(disabled, from, to);
    };
}

Type const *ControlFlowGraph::StoredTypeAt(Checker *checker, FlowPoint point) const
{
    auto const &node = nodes_[point];
    if (storeSources_.empty() || node.WrittenVariable() == nullptr) {
        return node.storedType;
    }
    auto found = std::lower_bound(storeSources_.begin(), storeSources_.end(), point,
                                  [](auto const &store, FlowPoint at) { return store.first < at; });
    return found == storeSources_.end() || found->first != point
               ? nullptr
               : GetCompletedStoreType(checker, found->second->AsTyped()->TsType(), node.WrittenVariable());
}

ControlFlowGraph::Edges ControlFlowGraph::DisabledEdges(Checker *checker, ir::AstNode const *root,
                                                        std::optional<FlowPoint> entry,
                                                        std::vector<FlowPoint> const &exits,
                                                        std::vector<FlowPoint> *reachable,
                                                        std::vector<std::pair<FlowPoint, FlowPoint>> *guardEdges) const
{
    Edges disabled;
    std::vector<FlowPoint> points;
    bool hasFinalizer = false;
    auto checkEdge = [&](ConditionalEdge const &edge) {
        auto *source = nodes_[edge.from].source;
        auto *condition = std::get_if<EdgeCondition>(&edge.condition);
        auto allowed = condition != nullptr
                           ? (*condition)(checker, source)
                           : CallArgumentBoundaryCanThrow(checker, source->AsCallExpression(),
                                                          std::get<CallArgumentBoundary>(edge.condition).nextArgument);
        if (!allowed) {
            disabled[edge.from].push_back(edge.to);
        }
    };
    auto checkBranch = [&](Branch const &branch) {
        if (auto known = branch.result(checker, nodes_[branch.point].source); known.has_value()) {
            disabled[branch.point].push_back(*known ? branch.whenFalse : branch.whenTrue);
        }
    };
    if (entry.has_value() && (!conditionalEdges_.empty() || !branches_.empty())) {
        std::unordered_set<FlowPoint> stops(exits.begin(), exits.end());
        // Check the edges on paths to the requested points. In particular,
        // a case body does not need any other dispatch path that cannot fall
        // through to it.
        std::vector<FlowPoint> pending = exits;
        std::unordered_set<FlowPoint> needed(exits.begin(), exits.end());
        auto const &predecessors = Predecessors();
        for (size_t i = 0; i < pending.size(); ++i) {
            auto point = pending[i];
            for (auto from : predecessors[point]) {
                if (!ir::IsInSubtree(nodes_[from].source, root) || stops.count(from) != 0) {
                    continue;
                }
                if (needed.insert(from).second) {
                    pending.push_back(from);
                }
            }
        }
        // A live region may have a few checked operations in a large body.
        // Index their edges by the source point and leave other regions alone.
        std::vector<FlowPoint> work {*entry};
        needed.erase(*entry);
        while (!work.empty()) {
            auto point = work.back();
            work.pop_back();
            auto const &node = nodes_[point];
            bool const exit = stops.count(point) != 0;
            if (!exit && !ir::IsInSubtree(node.source, root)) {
                continue;
            }
            points.push_back(point);
            if (exit) {
                continue;
            }
            hasFinalizer |= node.operation == FlowOperation::FINALLY_ENTRY;
            auto edge = std::lower_bound(conditionalEdges_.begin(), conditionalEdges_.end(), point,
                                         [](auto const &value, FlowPoint at) { return value.from < at; });
            for (; edge != conditionalEdges_.end() && edge->from == point; ++edge) {
                checkEdge(*edge);
            }
            auto branch = std::lower_bound(branches_.begin(), branches_.end(), point,
                                           [](auto const &value, FlowPoint at) { return value.point < at; });
            if (branch != branches_.end() && branch->point == point) {
                checkBranch(*branch);
            }
            for (auto next : node.successors) {
                if (!IsDisabled(disabled, point, next) && needed.erase(next) != 0) {
                    work.push_back(next);
                }
            }
        }
    } else {
        for (auto const &edge : conditionalEdges_) {
            checkEdge(edge);
        }
        for (auto const &branch : branches_) {
            checkBranch(branch);
        }
    }
    if (!entry.has_value() && function_ != nullptr && function_->Body() == root) {
        hasFinalizer = std::any_of(nodes_.begin(), nodes_.end(),
                                   [](auto const &node) { return node.operation == FlowOperation::FINALLY_ENTRY; });
    }
    if (hasFinalizer) {
        // The continuations through a finally can establish different facts
        // about the local tested in its body. Keep unknown outcomes.
        std::sort(points.begin(), points.end());
        auto const *region = entry.has_value() ? &points : nullptr;
        FlowConditions conditions(checker, *this, entry.value_or(entry_), nullptr,
                                  [&](FlowPoint from, FlowPoint to) {
                                      return !IsDisabled(disabled, from, to) &&
                                             std::find(exits.begin(), exits.end(), from) == exits.end() &&
                                             (region == nullptr || ir::IsInSubtree(nodes_[to].source, root));
                                  }, region);
        auto count = region != nullptr ? region->size() : nodes_.size();
        for (size_t index = 0; index < count; ++index) {
            auto point = region != nullptr ? (*region)[index] : index;
            auto const &node = nodes_[point];
            if ((node.operation == FlowOperation::CONDITION_TRUE || node.operation == FlowOperation::CONDITION_FALSE) &&
                conditions.ContradictsLocalTest(checker, point, node.source->AsExpression(),
                                                node.operation == FlowOperation::CONDITION_TRUE)) {
                if (guardEdges != nullptr) {
                    for (auto successor : node.successors) {
                        if (!IsDisabled(disabled, point, successor)) {
                            guardEdges->emplace_back(point, successor);
                        }
                    }
                }
                disabled[point] = node.successors;
            }
        }
    } else if (reachable != nullptr) {
        // The transfer can reuse this walk. Finalizer analysis can disable
        // additional edges after the walk and then needs fresh reachability.
        *reachable = std::move(points);
    }
    return disabled;
}

std::vector<std::vector<FlowPoint>> const &ControlFlowGraph::Predecessors() const
{
    if (predecessors_.empty()) {
        predecessors_.resize(nodes_.size());
        for (FlowPoint point = 0; point < nodes_.size(); ++point) {
            for (auto next : nodes_[point].successors) {
                predecessors_[next].push_back(point);
            }
        }
    }
    return predecessors_;
}

bool ControlFlowGraph::Assigns(varbinder::Variable const *variable) const
{
    if (!assignedBindings_.has_value()) {
        auto &assigned = assignedBindings_.emplace();
        for (auto const &node : nodes_) {
            if ((node.operation == FlowOperation::WRITE || node.operation == FlowOperation::UNKNOWN_WRITE) &&
                node.source->IsIdentifier()) {
                assigned.insert(node.WrittenVariable());
            }
        }
    }
    // An unresolved assignment target can be bound later in checking.
    return assignedBindings_->count(variable) != 0 || assignedBindings_->count(nullptr) != 0;
}

std::optional<std::unordered_set<varbinder::Variable const *>> ControlFlowGraph::AssignmentsAfter(
    ir::AstNode const *source, FlowOperation operation) const
{
    auto entries = PointsFor(source);
    entries.erase(std::remove_if(entries.begin(), entries.end(), [&](FlowPoint point) {
        return !IsReachable(point) || nodes_[point].operation != operation;
    }), entries.end());
    if (entries.empty()) {
        return std::nullopt;
    }
    auto reachable = Reachability(std::move(entries));
    std::unordered_set<varbinder::Variable const *> assigned;
    for (FlowPoint point = 0; point < nodes_.size(); ++point) {
        auto const &node = nodes_[point];
        if (reachable[point] && node.source != nullptr && node.source->IsIdentifier() &&
            (node.operation == FlowOperation::WRITE || node.operation == FlowOperation::UNKNOWN_WRITE)) {
            assigned.insert(node.WrittenVariable());
        }
    }
    return assigned;
}

bool ControlFlowGraph::MayWriteAfterCapture(ir::ScriptFunction const *function,
                                            varbinder::Variable const *variable) const
{
    bool const fresh = !variable->Declaration()->IsVarDecl();
    // The nearest enclosing creation in this graph can hold the slot and
    // later pass it to a nested closure. A named function's declaration
    // alone does not establish when the callable captures the slot.
    std::vector<FlowPoint> pending;
    for (auto *source = function->Parent(); source != nullptr && source != function_ && pending.empty();
         source = source->Parent()) {
        for (auto point : PointsFor(source)) {
            auto const &node = nodes_[point];
            if (IsReachable(point) &&
                (node.operation == FlowOperation::CLASS ||
                 (node.operation == FlowOperation::FUNCTION && source->IsArrowFunctionExpression()))) {
                pending.insert(pending.end(), node.successors.begin(), node.successors.end());
            }
        }
    }
    if (pending.empty()) {
        return true;
    }
    std::vector<bool> visited(nodes_.size());
    while (!pending.empty()) {
        auto point = pending.back();
        pending.pop_back();
        if (visited[point]) {
            continue;
        }
        visited[point] = true;
        auto const &node = nodes_[point];
        if (node.MayWrite(variable)) {
            // A new execution of a lexical declaration creates another slot.
            // An assignment or a var initialization replaces the current slot.
            if (fresh && node.operation == FlowOperation::DECLARATION) {
                continue;
            }
            return true;
        }
        pending.insert(pending.end(), node.successors.begin(), node.successors.end());
    }
    return false;
}

// Walk every predecessor of a read until the visitor settles that path.
// Reaching the function entry without evidence leaves the query unproved.
template <class Visit>
bool ControlFlowGraph::BeforeRead(ir::AstNode const *read, Visit visit) const
{
    auto const &points = PointsFor(read);
    if (points.empty()) {
        return false;
    }
    auto const &predecessors = Predecessors();
    std::vector<FlowPoint> work;
    for (auto point : points) {
        if (reachable_[point] && nodes_[point].operation == FlowOperation::READ) {
            if (point == entry_) {
                return false;
            }
            work.insert(work.end(), predecessors[point].begin(), predecessors[point].end());
        }
    }
    if (work.empty()) {
        return false;
    }
    std::vector<bool> visited(nodes_.size());
    while (!work.empty()) {
        auto point = work.back();
        work.pop_back();
        if (visited[point] || !reachable_[point]) {
            continue;
        }
        visited[point] = true;
        if (auto result = visit(point, nodes_[point]); result.has_value()) {
            if (!*result) {
                return false;
            }
        } else if (point == entry_) {
            return false;
        } else {
            work.insert(work.end(), predecessors[point].begin(), predecessors[point].end());
        }
    }
    return true;
}

std::vector<FlowPoint> ControlFlowGraph::ReachingStores(ir::AstNode const *read, varbinder::Variable const *variable,
                                                        varbinder::Variable const *preserved,
                                                        BranchFilter const &possible) const
{
    std::vector<FlowPoint> stores;
    bool complete = BeforeRead(read, [&](FlowPoint point, Node const &node) -> std::optional<bool> {
        auto *written = node.WrittenVariable();
        if (written == variable) {
            stores.push_back(point);
            return node.operation == FlowOperation::WRITE;
        }
        if (node.MayWrite(variable) || (preserved != nullptr && node.MayWrite(preserved))) {
            return false;
        }
        if (possible &&
            (node.operation == FlowOperation::CONDITION_TRUE || node.operation == FlowOperation::CONDITION_FALSE) &&
            !possible(node.source->AsExpression(), node.operation == FlowOperation::CONDITION_TRUE)) {
            return true;
        }
        return std::nullopt;
    });
    if (!complete) {
        stores.clear();
    }
    return stores;
}

bool ControlFlowGraph::IsReadGuardedBy(ir::AstNode const *read, varbinder::Variable const *variable,
                                       ir::AstNode const *condition, bool value) const
{
    auto selected = value ? FlowOperation::CONDITION_TRUE : FlowOperation::CONDITION_FALSE;
    return BeforeRead(read, [&](FlowPoint, Node const &node) -> std::optional<bool> {
        if (node.source == condition && node.operation == selected) {
            return true;
        }
        if (node.MayWrite(variable)) {
            return false;
        }
        return std::nullopt;
    });
}

bool ControlFlowGraph::ReadsSameValue(ir::Expression const *left, ir::Expression const *right) const
{
    auto *binding = left->Variable();
    ES2PANDA_ASSERT(CanRefineVariable(binding) && binding == right->Variable());
    auto observes = [&](ir::Expression const *later, ir::Expression const *earlier) {
        return BeforeRead(later, [&](FlowPoint, Node const &node) -> std::optional<bool> {
            if (node.source == earlier && node.operation == FlowOperation::READ) {
                return true;
            }
            if (node.MayWrite(binding)) {
                return false;
            }
            return std::nullopt;
        });
    };
    if (observes(left, right) || observes(right, left)) {
        // Every path to the later read crosses the earlier read in the
        // current value's lifetime. Prior loop iterations are irrelevant.
        return true;
    }
    // A copy in one arm need not dominate a later test. Consider every
    // path connecting the reads, including paths around a loop backedge.
    bool connected = false;
    auto preserves = [&](ir::Expression const *earlier, ir::Expression const *later) {
        std::vector<FlowPoint> starts;
        for (auto point : PointsFor(earlier)) {
            if (nodes_[point].operation == FlowOperation::READ && reachable_[point]) {
                starts.push_back(point);
            }
        }
        auto after = Reachability(std::move(starts));
        auto const &ends = PointsFor(later);
        if (std::none_of(ends.begin(), ends.end(), [&](auto point) {
                return nodes_[point].operation == FlowOperation::READ && after[point];
            })) {
            return true;
        }
        connected = true;
        return BeforeRead(later, [&](FlowPoint point, Node const &node) -> std::optional<bool> {
            if (!after[point]) {
                return true;
            }
            if (node.MayWrite(binding)) {
                return false;
            }
            return point == entry_ ? std::optional<bool> {true} : std::nullopt;
        });
    };
    return preserves(left, right) && preserves(right, left) && connected;
}

std::vector<FlowPoint> const &ControlFlowGraph::PointsFor(ir::AstNode const *source) const
{
    static const std::vector<FlowPoint> empty;
    auto found = sourcePoints_.find(source);
    return found == sourcePoints_.end() ? empty : found->second;
}

bool ControlFlowGraph::IsReachable(ir::AstNode const *source, FlowOperation operation) const
{
    auto const &points = PointsFor(source);
    return std::any_of(points.begin(), points.end(),
                       [&](auto point) { return nodes_[point].operation == operation && reachable_[point]; });
}

std::unordered_set<FlowPoint> ControlFlowGraph::ReachableWithin(ir::AstNode const *root, FlowOperation entry) const
{
    auto start = FindPoint(root, entry);
    ES2PANDA_ASSERT(start.has_value());
    return ReachableWithin(root, *start);
}

std::unordered_set<FlowPoint> ControlFlowGraph::ReachableWithin(ir::AstNode const *root, FlowPoint entry) const
{
    // Repeated finally entries differ in their external continuation. A
    // diagnostic enters its source once, without an incoming guard or a
    // destination outside the region.
    std::unordered_set<FlowPoint> reached {entry};
    std::vector<FlowPoint> work {entry};
    for (size_t i = 0; i < work.size(); ++i) {
        auto point = work[i];
        auto visit = [&](FlowPoint successor) {
            if (ir::IsInSubtree(nodes_[successor].source, root) && reached.insert(successor).second) {
                work.push_back(successor);
            }
        };
        for (auto successor : nodes_[point].successors) {
            visit(successor);
        }
        auto edge = std::lower_bound(guardEdges_.begin(), guardEdges_.end(), point,
                                     [](auto const &candidate, FlowPoint from) { return candidate.first < from; });
        for (; edge != guardEdges_.end() && edge->first == point; ++edge) {
            visit(edge->second);
        }
    }
    return reached;
}

std::optional<FlowPoint> ControlFlowGraph::FindPoint(ir::AstNode const *source, FlowOperation operation) const
{
    for (auto point : PointsFor(source)) {
        if (nodes_[point].operation == operation) {
            return point;
        }
    }
    return std::nullopt;
}

ControlFlowGraphs::ControlFlowGraphs(Checker *checker) : checker_(checker), outer_(checker->Analyzer().bodyGraphs_)
{
    checker_->Analyzer().bodyGraphs_ = this;
}

ControlFlowGraphs::~ControlFlowGraphs()
{
    ES2PANDA_ASSERT(checker_->Analyzer().bodyGraphs_ == this);
    checker_->Analyzer().bodyGraphs_ = outer_;
}

ControlFlowGraph const &ControlFlowGraphs::Bound(ir::AstNode const *body)
{
    auto [found, inserted] = bodies_.try_emplace(body);
    if (inserted) {
        found->second.graph = std::make_unique<ControlFlowGraph>(body);
    }
    return *found->second.graph;
}

ControlFlowGraph const &ControlFlowGraphs::For(ir::AstNode const *root)
{
    auto &body = bodies_[root];
    if (body.graph == nullptr) {
        body.graph = std::make_unique<ControlFlowGraph>(checker_, root);
    } else if (!body.complete) {
        body.graph->Complete(checker_, root);
    }
    body.complete = true;
    return *body.graph;
}
}  // namespace ark::es2panda::checker
