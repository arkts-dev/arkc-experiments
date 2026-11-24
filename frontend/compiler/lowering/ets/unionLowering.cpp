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

#include "checker/checker.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/util.h"
#include "ir/base/spreadElement.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "unionLowering.h"

#include <string>
#include <vector>

namespace ark::es2panda::compiler {

static ir::MemberExpression *UnionMember(ir::AstNode *node)
{
    if (!node->IsMemberExpression()) {
        return nullptr;
    }
    auto *member = node->AsMemberExpression();
    return member->GetComponentTypeMemberAccessors().empty() ? nullptr : member;
}

// Test a stricter erased receiver before a broader one. Source alternatives
// need not be subtypes after generic application even when their erased classes
// inherit: Base<Int> must not steal the operation of Derived : Base<String>.
// This orders concrete runtime predicates; it is not an overlap/type computer.
static std::vector<size_t> DispatchOrder(checker::TypeRelation *relation,
                                         ir::MemberExpression::ComponentAccessorView bindings)
{
    std::vector<std::vector<size_t>> successors(bindings.size());
    std::vector<size_t> predecessors(bindings.size());
    for (size_t i = 0; i < bindings.size(); ++i) {
        for (size_t j = i + 1; j < bindings.size(); ++j) {
            bool below = relation->IsRuntimeSubtypeOf(bindings[i].first, bindings[j].first);
            bool above = relation->IsRuntimeSubtypeOf(bindings[j].first, bindings[i].first);
            if (below != above) {
                auto first = below ? i : j;
                auto second = below ? j : i;
                successors[first].push_back(second);
                ++predecessors[second];
            }
        }
    }
    std::vector<size_t> order;
    std::vector<bool> emitted(bindings.size());
    while (order.size() < bindings.size()) {
        size_t next = 0;
        while (next < bindings.size() && (emitted[next] || predecessors[next] != 0)) {
            ++next;
        }
        ES2PANDA_ASSERT(next < bindings.size());
        order.push_back(next);
        emitted[next] = true;
        for (auto successor : successors[next]) {
            --predecessors[successor];
        }
    }
    return order;
}

static ir::Expression *CreateArmOperation(public_lib::Context *ctx, ir::MemberExpression *member,
                                          checker::Type *receiverType, checker::SignatureMatch const *match,
                                          ir::Identifier *receiver, std::vector<ir::Identifier *> const &arguments,
                                          ir::CallExpression *call, ir::Identifier *storedValue)
{
    auto *allocator = ctx->Allocator();
    std::vector<ir::AstNode *> nodes {receiver->CloneReference(allocator, nullptr),
                                      ctx->AllocNode<ir::OpaqueTypeNode>(receiverType, allocator),
                                      member->Property()->Clone(allocator, nullptr)};
    std::string source = "(@@I1 as @@T2).@@I3";
    if (call != nullptr) {
        ES2PANDA_ASSERT(match != nullptr);
        if (!match->typeArguments.Empty()) {
            source += "<";
            bool first = true;
            for (auto *argument : match->typeArguments) {
                nodes.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(argument, allocator));
                source += first ? "" : ", ";
                first = false;
                source += "@@T" + std::to_string(nodes.size());
            }
            source += ">";
        }
        source += "(";
        for (size_t i = 0; i < arguments.size(); ++i) {
            source += i == 0 ? "" : ", ";
            source += call->Arguments()[i]->IsSpreadElement() ? "..." : "";
            nodes.push_back(arguments[i]->CloneReference(allocator, nullptr));
            source += "@@I" + std::to_string(nodes.size());
        }
        source += ")";
    } else if (storedValue != nullptr) {
        nodes.push_back(storedValue->CloneReference(allocator, nullptr));
        source += " = @@I" + std::to_string(nodes.size());
    }
    return ctx->parser->CreateFormattedExpression(source, nodes);
}

static ir::AstNode *LowerUnionOperation(public_lib::Context *ctx, ir::AstNode *original, ir::MemberExpression *member,
                                        ir::CallExpression *call, ir::AssignmentExpression *assignment)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    CheckedInitializers initializers;
    auto *receiver = CaptureLoweredInput(ctx, member->Object(), statements, initializers);
    std::vector<ir::Identifier *> arguments;
    if (call != nullptr) {
        for (auto *argument : call->Arguments()) {
            auto *input = argument->IsSpreadElement() ? argument->AsSpreadElement()->Argument() : argument;
            arguments.push_back(CaptureLoweredInput(ctx, input, statements, initializers));
        }
    }
    auto *storedValue =
        assignment == nullptr ? nullptr : CaptureLoweredInput(ctx, assignment->Right(), statements, initializers);
    auto bindings = member->GetComponentTypeMemberAccessors();
    auto order = DispatchOrder(checker->Relation(), bindings);
    ir::Expression *dispatch = nullptr;
    std::vector<std::pair<ir::CallExpression *, checker::SignatureMatch const *>> invocations;
    for (size_t i = bindings.size(); i > 0; --i) {
        auto const &[facet, operation] = bindings[order[i - 1]];
        auto *match = std::get_if<checker::SignatureMatch const *>(&operation);
        auto *arm = CreateArmOperation(ctx, member, facet, match == nullptr ? nullptr : *match, receiver, arguments,
                                       call, storedValue);
        if (call != nullptr) {
            invocations.emplace_back(arm->AsCallExpression(), *match);
        }
        if (dispatch == nullptr) {
            dispatch = arm;
            continue;
        }
        auto *erased = checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(facet);
        dispatch = ctx->parser->CreateFormattedExpression(
            "(@@I1 instanceof @@T2) ? (@@E3) : (@@E4)", receiver->CloneReference(allocator, nullptr),
            ctx->AllocNode<ir::OpaqueTypeNode>(erased, allocator), arm, dispatch);
    }
    ES2PANDA_ASSERT(dispatch != nullptr);
    statements.push_back(ctx->parser->CreateFormattedStatement("@@E1;", dispatch));
    auto *result = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    result->SetParent(original->Parent());
    result->SetRange(original->Range());
    // The original checker has validated this exposed operation on every source
    // alternative. Erased tests select its declaration protocol; they do not
    // establish arbitrary generic membership. Only these real member operations
    // consume the localized facet assertions.
    // LEGACY: incomparable/equal erased receiver predicates retain source order.
    // That policy is not a proof of generic membership. An object can implement
    // I<First> and J<Second>, satisfy the source alternative J<Second>, yet match
    // the erased test for I<Second> first. Even with distinct, correctly emitted
    // bridge protocols, invoking I's operation can then reject a valid J input.
    // The remaining erasure obligation needs an operation-specific source proof
    // or diagnostic; changing order alone cannot solve incomparable interfaces.
    // Do not reuse this dispatch as an algebraic intersection or a flow fact.
    // Ordinary checking resolves every binding, then later lowerings adapt each
    // declaration's actual slots. No dummy class, field or signature is installed.
    CheckLoweredNode(checker->Binder(), checker, result, initializers);
    for (auto [invocation, match] : invocations) {
        ES2PANDA_ASSERT(invocation->Signature() != nullptr);
        ES2PANDA_ASSERT(invocation->Signature()->Function() == match->source->Function());
        ES2PANDA_ASSERT(checker::SignatureIsIdenticalTo(checker->Relation(), invocation->Signature(), match->applied));
    }
    ES2PANDA_ASSERT(checker->Relation()->IsSubtypeOf(result->TsType(), original->AsTyped()->TsType()));
    return result;
}

bool UnionLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            auto *member = UnionMember(call->Callee());
            if (member != nullptr && member->TsType()->IsMethodType()) {
                return LowerUnionOperation(ctx, node, member, call, nullptr);
            }
        } else if (node->IsAssignmentExpression()) {
            auto *assignment = node->AsAssignmentExpression();
            if (auto *member = UnionMember(assignment->Left()); member != nullptr) {
                return LowerUnionOperation(ctx, node, member, nullptr, assignment);
            }
        } else if (auto *member = UnionMember(node); member != nullptr) {
            auto *parent = member->Parent();
            if ((parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == member) ||
                (parent->IsCallExpression() && parent->AsCallExpression()->Callee() == member &&
                 member->TsType()->IsMethodType())) {
                return node;
            }
            return LowerUnionOperation(ctx, node, member, nullptr, nullptr);
        }
        return node;
    });
    return true;
}

bool UnionLowering::PostconditionForProgram(const parser::Program *program)
{
    return !program->Ast()->IsAnyChild([](ir::AstNode *node) { return UnionMember(node) != nullptr; });
}

}  // namespace ark::es2panda::compiler
