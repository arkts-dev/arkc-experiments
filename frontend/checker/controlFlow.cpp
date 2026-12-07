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
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/catchClause.h"
#include "ir/base/property.h"
#include "ir/ets/destructuring.h"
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
#include <memory>
#include <optional>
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
    // LEGACY: assignment/declaration checking obtains this value cover from
    // GetStoredValueType. Record its completed storage-conversion result,
    // never the raw RHS or a type parameter's bound. Consumers do not
    // validate or extend that computer. Retain the declared cover unless
    // the checked result proves source inclusion in the binding's type.
    // Recording a store does not establish a stable read. Keep this
    // evidence for captured locals too; consumers publishing refinements
    // must separately prove that replacements preserve them. Method and
    // accessor groups do not describe a variable's stored value.
    return checker != nullptr && HasLocalStorage(variable) && stored != nullptr &&
                   variable->TsType() != nullptr && !ContainsTypeError(stored) &&
                   checker->Relation()->IsSubtypeOf(stored, variable->TsType())
               ? stored
               : nullptr;
}

class ControlFlowBuilder final {
public:
    ControlFlowBuilder(Checker *checker, ControlFlowGraph *graph, ir::BlockStatement const *stopBefore)
        : checker_(checker), graph_(graph), stopBefore_(stopBefore)
    {
    }

    FlowPoint Build(ir::AstNode const *root, FlowPoint exit)
    {
        Context context;
        context.exception = {graph_->ExceptionExit(), nullptr};
        return Build(root, exit, context);
    }

private:
    struct Finalizer;

    struct Destination final {
        FlowPoint point;
        Finalizer const *enclosingFinalizer;
    };

    struct JumpTarget final {
        ir::AstNode const *source;
        Destination destination;
        JumpTarget const *outer;
    };

    // These links belong to the recursive construction of a lexical region.
    // Graph edges retain only their destination points.
    struct Context final {
        JumpTarget const *breaks {nullptr};
        JumpTarget const *continues {nullptr};
        Finalizer *finalizer {nullptr};
        Destination exception {};
    };

    struct Finalizer final {
        ir::AstNode const *const body;
        Context const outer;
        std::unordered_map<FlowPoint, FlowPoint> entries;
    };

    FlowPoint Add(FlowOperation operation, ir::AstNode const *source, std::vector<FlowPoint> successors = {},
                  Type const *storedType = nullptr)
    {
        auto point = graph_->nodes_.size();
        graph_->nodes_.push_back({operation, source, std::move(successors), storedType});
        if (source != nullptr) {
            graph_->sourcePoints_[source].push_back(point);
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

    FlowPoint Finalize(Finalizer &finalizer, FlowPoint destination)
    {
        // Every completion crossing this finally has reached its entry. Its
        // destination after the finally is irrelevant to checking the body.
        if (finalizer.body == stopBefore_) {
            return graph_->NormalExit();
        }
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

    FlowPoint Complete(ir::AstNode const *node, FlowPoint next, Context const &context, bool mayThrow,
                       FlowOperation operation = FlowOperation::NONE)
    {
        auto point = Add(operation, node);
        if (checker_ == nullptr || !node->IsExpression() ||
            CanCompleteNormally(checker_, node->AsExpression(), node->AsExpression()->TsType())) {
            Connect(point, next);
        }
        if (mayThrow) {
            Connect(point, Exception(context));
        }
        return point;
    }

    FlowPoint Sequence(ir::AstNode const *node, FlowPoint next, Context const &context, bool betweenChildren = false)
    {
        std::vector<ir::AstNode const *> children;
        node->Iterate([&](auto *child) {
            // LEGACY trailing blocks have not yet been disambiguated as callback
            // syntax or a separate statement. Neither interpretation permits a
            // return in that block to terminate this call's source continuation.
            // Unknown binding effects are supplied separately below.
            if (checker_ == nullptr && node->IsCallExpression() &&
                child == node->AsCallExpression()->TrailingBlock()) {
                return;
            }
            children.push_back(child);
        });
        for (auto it = children.rbegin(); it != children.rend(); ++it) {
            if (betweenChildren) {
                // A conversion between operands can throw after a proper prefix
                // of their effects, even when entry and final values coincide.
                next = Add(FlowOperation::NONE, node, {next, Exception(context)});
            }
            next = Build(*it, next, context);
        }
        return next;
    }

    FlowPoint Predicate(ir::Expression const *expression, FlowPoint whenTrue, FlowPoint whenFalse,
                        Context const &context)
    {
        if (checker_ != nullptr && expression->TsType() == nullptr) {
            // A skipped source operand may still await its diagnostic visit.
            // It supplies no completed control/effect information to this query.
            return ControlFlowBuilder(nullptr, graph_, stopBefore_).Predicate(expression, whenTrue, whenFalse, context);
        }
        ES2PANDA_ASSERT(checker_ == nullptr || expression->TsType() != nullptr);
        // A caller can use the result of the whole condition even when its
        // operands have separate short-circuit edges. Put its outcome after
        // every operand and conversion that must complete to produce it.
        auto checkedValue = checker_ != nullptr ? expression->ConditionValue() : std::nullopt;
        if (checkedValue.has_value()) {
            // Operand evaluation and short-circuiting still take place below.
            auto operation = *checkedValue ? FlowOperation::CONDITION_TRUE : FlowOperation::CONDITION_FALSE;
            auto selected = Add(operation, expression, {*checkedValue ? whenTrue : whenFalse});
            whenTrue = selected;
            whenFalse = selected;
        } else {
            whenTrue = Add(FlowOperation::CONDITION_TRUE, expression, {whenTrue});
            whenFalse = Add(FlowOperation::CONDITION_FALSE, expression, {whenFalse});
        }
        if (expression->IsUnaryExpression() &&
            expression->AsUnaryExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            return Predicate(expression->AsUnaryExpression()->Argument(), whenFalse, whenTrue, context);
        }
        if (expression->IsBinaryExpression()) {
            auto *binary = expression->AsBinaryExpression();
            if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
                return Predicate(binary->Left(), Predicate(binary->Right(), whenTrue, whenFalse, context), whenFalse,
                                 context);
            }
            if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
                return Predicate(binary->Left(), whenTrue, Predicate(binary->Right(), whenTrue, whenFalse, context),
                                 context);
            }
        }
        if (expression->IsConditionalExpression()) {
            auto *conditional = expression->AsConditionalExpression();
            auto trueResult = Complete(expression, whenTrue, context, true);
            auto falseResult = Complete(expression, whenFalse, context, true);
            return Predicate(conditional->Test(),
                             Predicate(conditional->Consequent(), trueResult, falseResult, context),
                             Predicate(conditional->Alternate(), trueResult, falseResult, context), context);
        }
        if (whenTrue == whenFalse) {
            return Expression(expression, whenTrue, context);
        }
        // LEGACY constant-condition computer shared with source checking. It
        // consumes already checked syntax; it supplies no value identities,
        // loop induction, cast-overlap proof or relational branch environment.
        // Those facts must come from a flow domain over these edges, not from
        // treating this stored expression type as a new program-point query.
        auto known = checker_ != nullptr ? TryResolveConditionalTestValue(checker_, expression)
                                         : GetLiteralTruthiness(expression);
        auto decision = Add(FlowOperation::NONE, expression);
        if (known.value_or(true)) {
            Connect(decision, whenTrue);
        }
        if (!known.value_or(false)) {
            Connect(decision, whenFalse);
        }
        return Expression(expression, decision, context);
    }

    FlowPoint Nullish(ir::Expression const *expression, FlowPoint whenNullish, FlowPoint whenPresent,
                      Context const &context)
    {
        auto decision = Add(FlowOperation::NONE, expression);
        auto *type = expression->TsType();
        ES2PANDA_ASSERT(checker_ == nullptr || type != nullptr);
        if (checker_ == nullptr || !checker_->Relation()->IsDisjointFromNullish(type)) {
            Connect(decision, Add(FlowOperation::NULLISH, expression, {whenNullish}));
        }
        if (checker_ == nullptr || !checker_->Relation()->IsNullishOnly(type)) {
            Connect(decision, Add(FlowOperation::NON_NULLISH, expression, {whenPresent}));
        }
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

    FlowPoint PatternStores(ir::Destructuring const *pattern, FlowPoint next, Context const &context)
    {
        if (checker_ == nullptr) {
            // Source patterns have not yet been validated or converted. Cover
            // their binding effects without assuming checked element protocols.
            return UnknownWrites(pattern, Add(FlowOperation::NONE, pattern, {next, Exception(context)}));
        }
        auto const &elements = pattern->Elements();
        for (auto element = elements.rbegin(); element != elements.rend(); ++element) {
            if ((*element)->IsOmittedExpression()) {
                continue;
            }
            ES2PANDA_ASSERT(!(*element)->IsRestElement() && !(*element)->IsAssignmentPattern());
            auto store = Add(FlowOperation::WRITE, *element, {next});
            // The lowering evaluates a target reference, extracts its element,
            // then stores it. Extraction/conversion can fail before that store.
            auto extracted = Add(FlowOperation::NONE, pattern, {store, Exception(context)});
            next = Lvalue(*element, extracted, context, false);
        }
        return next;
    }

    bool HasNonthrowingStore(Type const *source, Type const *target) const
    {
        if (checker_ == nullptr || source == nullptr || target == nullptr ||
            !checker_->Relation()->IsSubtypeOf(source, target)) {
            return false;
        }
        // Source subtyping does not describe the representation chosen by
        // primitive lowering. Int <: Object still needs an allocating box when
        // the Int expression uses a scalar slot. Use the lowering's primitive
        // projection without unboxing symbolic bounds. The general ordered
        // lowering-effect inventory remains LEGACY, as documented below.
        auto *from = checker_->MaybeUnboxType(checker_->GetNormalizedType(source));
        auto *to = checker_->MaybeUnboxType(checker_->GetNormalizedType(target));
        return from->IsPrimitiveType() == to->IsPrimitiveType() && checker_->Relation()->IsSubtypeOf(from, to);
    }

    FlowPoint Assignment(ir::AssignmentExpression const *assignment, FlowPoint next, Context const &context)
    {
        auto *left = assignment->Left();
        auto *right = assignment->Right();
        if (left->IsDestructuring()) {
            // Targets receive no initialization fact until the RHS has finished.
            return Build(right, PatternStores(left->AsDestructuring(), next, context), context);
        }
        auto *stored = left->IsIdentifier()
                           ? GetCompletedStoreType(checker_, assignment->TsType(), left->AsIdentifier()->Variable())
                           : nullptr;
        auto store = Add(FlowOperation::WRITE, left, {next}, stored);
        bool plainLocal = assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION &&
                          left->IsIdentifier() && HasLocalStorage(left->AsIdentifier()->Variable());
        // A local reference requires no evaluation before the RHS. Its
        // conversion and any bigint allocation happen before the store.
        bool mayThrow = !plainLocal || !HasNonthrowingStore(right->TsType(), left->Variable()->TsType()) ||
                        right->TsType()->IsBigIntType();
        auto converted = Complete(assignment, store, context, mayThrow);
        auto rhs = Build(right, converted, context);
        if (!plainLocal) {
            rhs = Add(FlowOperation::NONE, assignment, {rhs, Exception(context)});
        }
        return Lvalue(left, rhs, context, assignment->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    }

    FlowPoint UnknownWrites(ir::AstNode const *node, FlowPoint next)
    {
        if (node->IsAwaitExpression()) {
            // LEGACY trailing-block fallback can execute this syntax in the
            // enclosing body. Its possible suspension must be visible before
            // the checker later transfers that block out of the call.
            next = Add(FlowOperation::SUSPEND, node, {next});
        }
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
        if (checker_ != nullptr && expression->TsType() == nullptr) {
            return ControlFlowBuilder(nullptr, graph_, stopBefore_).Expression(expression, next, context);
        }
        if (checker_ == nullptr && expression->IsCallExpression()) {
            if (auto *trailing = expression->AsCallExpression()->TrailingBlock(); trailing != nullptr) {
                // LEGACY unresolved trailing-block protocol: preserve every
                // potentially replaced binding without assuming callback timing
                // or interpreting its abrupt completions as call completions.
                next = UnknownWrites(trailing, next);
            }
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
            // Keep the legacy conversion/allocation exception cover on both
            // sides of argument evaluation as well.
            auto suspended = Add(FlowOperation::SUSPEND, expression, {Complete(expression, next, context, true)});
            auto conversion = Add(FlowOperation::NONE, expression, {suspended, Exception(context)});
            auto argument = Build(expression->AsAwaitExpression()->Argument(), conversion, context);
            return Add(FlowOperation::NONE, expression, {argument, Exception(context)});
        }
        if (expression->IsTSNonNullExpression()) {
            auto *operand = expression->AsTSNonNullExpression()->Expr();
            auto *type = operand->TsType();
            bool const mayThrow = checker_ == nullptr || type == nullptr || ContainsTypeError(type) ||
                                  !checker_->Relation()->IsDisjointFromNullish(type);
            // The assertion examines the result of its operand. A handler can
            // observe the operand's stores if the assertion itself fails.
            auto checked = Add(FlowOperation::NON_NULLISH, operand, {next});
            return Build(operand, Complete(expression, checked, context, mayThrow), context);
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
            if (checker_ != nullptr && binary->IsEquality()) {
                auto *left = binary->Left()->TsType();
                auto *right = binary->Right()->TsType();
                auto *comparison = binary->OperationType();
                if (left != nullptr && right != nullptr && comparison != nullptr &&
                    (checker_->Relation()->IsNullishOnly(left) || checker_->Relation()->IsNullishOnly(right)) &&
                    HasNonthrowingStore(left, comparison) && HasNonthrowingStore(right, comparison)) {
                    // A nullish reference comparison needs no allocation or
                    // user call. Each operand retains its own exception edges.
                    return Sequence(expression, Complete(expression, next, context, false), context);
                }
            }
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
            // Receiver evaluation comes first. Argument conversions and rest
            // packing may throw between operands. Invocation follows them.
            return Sequence(expression, Complete(expression, next, context, true), context, true);
        }
        // LEGACY operation-effect coverage: source expressions do not yet expose
        // their ordered lowering effects. Conservatively allow exceptions both
        // before and after child evaluation for allocation/conversion-capable
        // operations, and between every evaluated child. An edge only after
        // children would falsely initialize catches when allocation fails first;
        // entry and completion alone would miss intermediate overwritten values.
        // These are conservative effect covers, not claims of actual throws.
        // Scalar literal instructions only materialize constants. Any later
        // boxing belongs to the enclosing store/call conversion, not this value.
        bool pure = expression->IsThisExpression() || expression->IsSuperExpression() || expression->IsNullLiteral() ||
                    expression->IsUndefinedLiteral() || expression->IsBooleanLiteral() ||
                    expression->IsNumberLiteral() || expression->IsCharLiteral();
        auto completion = Complete(expression, next, context, !pure);
        auto entry = Sequence(expression, completion, context, !pure);
        return pure ? entry : Add(FlowOperation::NONE, expression, {entry, Exception(context)});
    }

    FlowPoint Loop(ir::AstNode const *node, FlowPoint next, Context context)
    {
        auto head = Add(FlowOperation::LOOP_HEADER, node);
        auto update = Add(FlowOperation::NONE, nullptr);
        JumpTarget const breakTarget {node, {next, context.finalizer}, context.breaks};
        JumpTarget const continueTarget {node, {update, context.finalizer}, context.continues};
        context.breaks = &breakTarget;
        context.continues = &continueTarget;
        if (node->IsWhileStatement()) {
            auto *loop = node->AsWhileStatement();
            Connect(update, head);
            auto body = Build(loop->Body(), head, context);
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
            auto body = Build(loop->Body(), update, context);
            Connect(head, loop->Test() == nullptr ? body : Predicate(loop->Test(), body, next, context));
            return Build(loop->Init(), head, context);
        }
        auto *loop = node->AsForOfStatement();
        Connect(update, head);
        auto body = Build(loop->Body(), head, context);
        auto *left = loop->Left();
        if (left->IsVariableDeclaration()) {
            auto const &declarations = left->AsVariableDeclaration()->Declarators();
            for (auto it = declarations.rbegin(); it != declarations.rend(); ++it) {
                body = Add(FlowOperation::DECLARATION, *it,
                           {Add(FlowOperation::WRITE, *it, {body},
                                GetCompletedStoreType(checker_, (*it)->TsType(), (*it)->Id()->Variable()))});
            }
        } else {
            auto *stored = left->IsIdentifier()
                               ? GetCompletedStoreType(checker_, left->AsIdentifier()->TsType(),
                                                       left->AsIdentifier()->Variable())
                               : nullptr;
            body = Lvalue(left->AsExpression(), Add(FlowOperation::WRITE, left, {body}, stored), context, false);
        }
        // Iterator creation/next may throw before the next iteration's store.
        Connect(head, body);
        Connect(head, next);
        Connect(head, Exception(context));
        return Build(loop->Right(), head, context);
    }

    FlowPoint Switch(ir::SwitchStatement const *statement, FlowPoint next, Context context)
    {
        JumpTarget const breakTarget {statement, {next, context.finalizer}, context.breaks};
        context.breaks = &breakTarget;
        auto const &cases = statement->Cases();
        std::vector<FlowPoint> bodies(cases.size());
        auto fallthrough = next;
        for (size_t i = cases.size(); i > 0; --i) {
            auto *clause = cases[i - 1];
            auto body = Add(FlowOperation::CASE_END, clause, {fallthrough});
            auto const &statements = clause->Consequent();
            for (auto it = statements.rbegin(); it != statements.rend(); ++it) {
                body = Build(*it, body, context);
            }
            bodies[i - 1] = body;
            fallthrough = body;
        }
        auto search = checker_ != nullptr && statement->IsExhaustive() ? Exception(context) : next;
        for (size_t i = 0; i < cases.size(); ++i) {
            if (cases[i]->Test() == nullptr) {
                search = bodies[i];
                break;
            }
        }
        for (size_t i = cases.size(); i > 0; --i) {
            auto *clause = cases[i - 1];
            if (clause->Test() != nullptr) {
                auto match = Add(FlowOperation::CASE_MATCH, clause, {bodies[i - 1]});
                auto miss = Add(FlowOperation::CASE_MISS, clause, {search});
                search = Build(clause->Test(), Add(FlowOperation::NONE, clause, {match, miss}), context);
            }
        }
        return Build(statement->Discriminant(), search, context);
    }

    FlowPoint Try(ir::TryStatement const *statement, FlowPoint next, Context context)
    {
        Finalizer finalizer {statement->FinallyBlock(), context, {}};
        if (finalizer.body != nullptr) {
            context.finalizer = &finalizer;
        }
        auto normal = Route({next, finalizer.outer.finalizer}, context.finalizer);
        auto dispatch = Add(FlowOperation::NONE, statement);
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
        bool const isContinue = node->IsContinueStatement();
        auto *target = isContinue ? node->AsContinueStatement()->Target() : node->AsBreakStatement()->Target();
        for (auto *jump = isContinue ? context.continues : context.breaks; jump != nullptr; jump = jump->outer) {
            if (jump->source == target) {
                return Route(jump->destination, context.finalizer);
            }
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
            auto store = Add(FlowOperation::WRITE, node, {next},
                             GetCompletedStoreType(checker_, node->AsIdentifier()->TsType(),
                                                   node->AsIdentifier()->Variable()));
            return Add(FlowOperation::NONE, node, {store, Exception(context)});
        }
        if (node->IsExpression()) {
            return Expression(node->AsExpression(), next, context);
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
            entry = Predicate(statement->Test(), Build(statement->Consequent(), next, context),
                              Build(statement->Alternate(), next, context), context);
        } else if (node->IsSwitchStatement()) {
            entry = Switch(node->AsSwitchStatement(), next, context);
        } else if (node->IsLabelledStatement()) {
            auto labelledContext = context;
            JumpTarget const breakTarget {node, {next, context.finalizer}, context.breaks};
            labelledContext.breaks = &breakTarget;
            entry = Build(node->AsLabelledStatement()->Body(), next, labelledContext);
        } else if (node->IsTryStatement()) {
            entry = Try(node->AsTryStatement(), next, context);
        } else if (node->IsBreakStatement() || node->IsContinueStatement()) {
            entry = Jump(node, context);
        } else if (node->IsReturnStatement()) {
            auto exit = Add(FlowOperation::RETURN_EXIT, node);
            auto *statement = node->AsReturnStatement();
            auto continuation = Route({exit, nullptr}, context.finalizer);
            if (statement->Argument() != nullptr &&
                !HasNonthrowingStore(statement->Argument()->TsType(), statement->ReturnType())) {
                // The return conversion happens before crossing finalizers and
                // can itself throw (for example while allocating a boxed value).
                continuation = Add(FlowOperation::NONE, node, {continuation, Exception(context)});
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
                return entry;
            }
            auto *variable = declaration->Id()->AsIdentifier()->Variable();
            if (checker_ != nullptr && (variable == nullptr || variable->TsType() == nullptr)) {
                return ControlFlowBuilder(nullptr, graph_, stopBefore_).Build(node, next, context);
            }
            if (declaration->Parent() != nullptr && declaration->Parent()->Parent() != nullptr &&
                declaration->Parent()->Parent()->IsForOfStatement()) {
                auto store = Add(FlowOperation::WRITE, node, {next},
                                 GetCompletedStoreType(checker_, declaration->TsType(), variable));
                return Add(FlowOperation::DECLARATION, node,
                           {Add(FlowOperation::NONE, node, {store, Exception(context)})});
            }
            auto *initializer = declaration->Init();
            auto initialized = Add(initializer == nullptr ? FlowOperation::DEFAULT_INITIALIZATION : FlowOperation::WRITE,
                                   node, {next}, GetCompletedStoreType(checker_, declaration->TsType(), variable));
            ES2PANDA_ASSERT(checker_ == nullptr || (variable != nullptr && variable->TsType() != nullptr));
            if (initializer != nullptr) {
                if (variable == nullptr || !HasNonthrowingStore(initializer->TsType(), variable->TsType())) {
                    // Storage conversion follows initializer evaluation. A boxing
                    // allocation may fail before this declaration is initialized.
                    initialized = Add(FlowOperation::NONE, node, {initialized, Exception(context)});
                }
            } else {
                // A default is published only after this declaration executes.
                // LEGACY lowering effects: a boxed default can invoke a constructor
                // before its store. Primitive lowering often removes that allocation;
                // until it publishes effects, keep the possible exceptional prefix.
                bool mayAllocate = checker_ == nullptr || variable == nullptr ||
                                   (variable->TsType()->IsObjectType() &&
                                    variable->TsType()->AsObjectType()->IsBoxedPrimitive());
                if (mayAllocate) {
                    initialized = Add(FlowOperation::NONE, node, {initialized, Exception(context)});
                }
            }
            entry = Add(FlowOperation::DECLARATION, node, {Build(declaration->Init(), initialized, context)});
        } else {
            entry = Sequence(node, next, context);
        }
        return node->IsStatement() && !node->IsVariableDeclarator() ? Add(FlowOperation::STATEMENT, node, {entry})
                                                                    : entry;
    }

    Checker *const checker_;
    ControlFlowGraph *const graph_;
    ir::BlockStatement const *const stopBefore_;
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

ControlFlowGraph ControlFlowGraph::BeforeFinally(Checker *checker, ir::TryStatement const *statement)
{
    ES2PANDA_ASSERT(statement->HasFinalizer());
    return ControlFlowGraph(checker, statement, statement->FinallyBlock());
}

ControlFlowGraph::ControlFlowGraph(Checker *checker, ir::AstNode const *root) : ControlFlowGraph(checker, root, nullptr)
{
}

ControlFlowGraph::ControlFlowGraph(Checker *checker, ir::AstNode const *root, ir::BlockStatement const *stopBefore)
    : nodes_ {{FlowOperation::NONE, nullptr, {}}, {FlowOperation::NONE, nullptr, {}}},
      function_(root != nullptr ? util::Helpers::GetContainingFunction(root) : nullptr),
      entry_(ControlFlowBuilder(checker, this, stopBefore).Build(root, NORMAL_EXIT))
{
    if (checker != nullptr && function_ != nullptr && function_->Body() == root &&
        std::any_of(nodes_.begin(), nodes_.end(),
                    [](auto const &node) { return node.operation == FlowOperation::FINALLY_ENTRY; })) {
        // The individual continuations through a finally can establish
        // different facts about the same local. Resolve repeated Boolean
        // reads before reachability, assignment or return inference consumes
        // the edges. Unknown comparisons keep both outcomes.
        FlowConditions conditions(checker, *this, entry_, {});
        for (FlowPoint point = 0; point < nodes_.size(); ++point) {
            auto &node = nodes_[point];
            if ((node.operation == FlowOperation::CONDITION_TRUE || node.operation == FlowOperation::CONDITION_FALSE) &&
                conditions.ContradictsLocalTest(checker, point, node.source->AsExpression(),
                                               node.operation == FlowOperation::CONDITION_TRUE)) {
                node.successors.clear();
            }
        }
    }
    reachable_.resize(nodes_.size());
    std::vector<FlowPoint> work {entry_};
    reachable_[entry_] = true;
    while (!work.empty()) {
        auto point = work.back();
        work.pop_back();
        for (auto successor : nodes_[point].successors) {
            if (!reachable_[successor]) {
                reachable_[successor] = true;
                work.push_back(successor);
            }
        }
    }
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
        if (preserved != nullptr && written == preserved) {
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
        if (node.WrittenVariable() == variable) {
            return false;
        }
        return std::nullopt;
    });
}

bool ControlFlowGraph::ReadsSameValue(ir::Identifier const *left, ir::Identifier const *right) const
{
    auto *binding = left->Variable();
    ES2PANDA_ASSERT(CanRefineVariable(binding) && binding == right->Variable());
    // Both observations must be reached on the same path with no replacement
    // between them. Equal sets of store sites would not suffice in a loop.
    auto observes = [&](ir::Identifier const *later, ir::Identifier const *earlier) {
        return BeforeRead(later, [&](FlowPoint, Node const &node) -> std::optional<bool> {
            if (node.source == earlier && node.operation == FlowOperation::READ) {
                return true;
            }
            if (node.WrittenVariable() == binding) {
                return false;
            }
            return std::nullopt;
        });
    };
    return observes(left, right) || observes(right, left);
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

ControlFlowGraph const &ControlFlowGraphs::For(ir::AstNode const *root)
{
    auto found = graphs_.find(root);
    if (found != graphs_.end()) {
        return *found->second;
    }
    return *graphs_.emplace(root, std::make_unique<ControlFlowGraph>(checker_, root)).first->second;
}
}  // namespace ark::es2panda::checker
