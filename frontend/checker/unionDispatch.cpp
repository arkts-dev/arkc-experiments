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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/queryCacheScope.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/typeRelation.h"
#include "checker/unionDispatch.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "util/perfMetrics.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstddef>
#include <optional>
#include <variant>
#include <vector>

namespace ark::es2panda::checker {

// Declaration identity is independent of the receiver application. A common
// operation still needs its complete applied contract checked below; equal
// erased owners or equal member names do not establish that contract.
static checker::ObjectType *CommonOperationOwner(ir::MemberExpression::ComponentAccessorView bindings,
                                                 std::vector<size_t> const &candidates, bool store)
{
    auto const &first = bindings[candidates.front()].second;
    if (auto *match = std::get_if<checker::SignatureMatch const *>(&first)) {
        auto *function = (*match)->source->Function();
        for (auto index : candidates) {
            auto *candidate = std::get_if<checker::SignatureMatch const *>(&bindings[index].second);
            if (candidate == nullptr || (*candidate)->source->Function() != function) {
                return nullptr;
            }
        }
        return function->Signature()->Owner();
    }
    if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&first)) {
        auto *selected = store ? (*accessors)->Setter() : (*accessors)->Getter();
        if (selected == nullptr) {
            return nullptr;
        }
        for (auto index : candidates) {
            auto *candidate = std::get_if<checker::AccessorResolution const *>(&bindings[index].second);
            auto *signature = candidate == nullptr ? nullptr : store ? (*candidate)->Setter() : (*candidate)->Getter();
            if (signature == nullptr || signature->Function() != selected->Function()) {
                return nullptr;
            }
        }
        return selected->Function()->Signature()->Owner();
    }
    auto *field = std::get<varbinder::LocalVariable *>(first);
    if (field == nullptr || field->Declaration()->Node() == nullptr ||
        !field->Declaration()->Node()->IsClassProperty()) {
        return nullptr;  // Array intrinsics and other operation kinds keep their own facet.
    }
    auto *declaration = field->Declaration()->Node();
    for (auto index : candidates) {
        auto *candidate = std::get_if<varbinder::LocalVariable *>(&bindings[index].second);
        if (candidate == nullptr || *candidate == nullptr || (*candidate)->Declaration()->Node() != declaration) {
            return nullptr;
        }
    }
    for (auto *owner = declaration->Parent(); owner != nullptr; owner = owner->Parent()) {
        if (owner->IsClassDefinition() || owner->IsTSInterfaceDeclaration()) {
            return owner->AsTyped()->TsType()->AsObjectType();
        }
    }
    return nullptr;
}

static std::optional<UnionDispatchArm> CommonOperation(checker::Checker *checker,
                                                       ir::MemberExpression::ComponentAccessorView bindings,
                                                       std::vector<size_t> const &candidates, bool store)
{
    // Both length and indexed loads can use the same readonly reference-array
    // view. The checked source operation determines the element type of a load.
    if (!store && std::all_of(candidates.begin(), candidates.end(), [&](size_t i) {
            auto *type = bindings[i].first;
            return type->IsArrayType() && !type->AsArrayType()->IsValueArray();
        })) {
        return UnionDispatchArm {candidates.front(), checker->CreateArrayType(checker->GlobalAnyType(), false, true),
                                 nullptr};
    }
    if (std::all_of(candidates.begin(), candidates.end(), [&](size_t i) { return bindings[i].first->IsTupleType(); })) {
        std::vector<checker::Type *> wrappers;
        auto *first = bindings[candidates.front()].first->AsTupleType();
        for (auto index : candidates) {
            auto *tuple = bindings[index].first->AsTupleType();
            wrappers.push_back(tuple->GetWrapperType());
            if (tuple->GetTupleSize() != first->GetTupleSize()) {
                return std::nullopt;
            }
        }
        auto *view = checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(wrappers),
                                                           first->GetWrapperType());
        if (view != nullptr) {
            return UnionDispatchArm {candidates.front(), view, nullptr};
        }
    }
    auto *owner = CommonOperationOwner(bindings, candidates, store);
    if (owner == nullptr) {
        return std::nullopt;
    }
    checker::QueryCacheScope publication;
    std::vector<checker::Type *> sources;
    for (auto index : candidates) {
        sources.push_back(bindings[index].first);
    }
    auto *receiver = checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(sources), owner);
    if (receiver == nullptr) {
        return std::nullopt;
    }
    auto substitution = checker::BuildApplicationSubstitution(receiver->AsObjectType());
    auto const &first = bindings[candidates.front()].second;
    auto *method = std::get_if<checker::SignatureMatch const *>(&first);
    UnionDispatchArm arm {candidates.front(), receiver, nullptr};
    if (method != nullptr) {
        auto projected = ProjectSelectedMethod(checker, receiver->AsObjectType(), **method);
        if (!projected) {
            return std::nullopt;
        }
        arm.method = projected->applied;
    }
    for (auto index : candidates) {
        auto const &operation = bindings[index].second;
        if (auto *match = std::get_if<checker::SignatureMatch const *>(&operation)) {
            auto *initial = std::get<checker::SignatureMatch const *>(first);
            if ((*match)->typeArguments.size() != initial->typeArguments.size()) {
                return std::nullopt;
            }
            for (size_t i = 0; i < initial->typeArguments.size(); ++i) {
                if (!checker->Relation()->IsIdenticalTo(initial->typeArguments[i], (*match)->typeArguments[i])) {
                    return std::nullopt;
                }
            }
            // The common receiver hides its type arguments. For each actual receiver
            // the checker already knows the result of this same declaration. Only
            // its inputs must agree to emit a single call with those arguments.
            if (!SignatureParametersIdentical(checker->Relation(), (*match)->applied, arm.method)) {
                return std::nullopt;
            }
        } else if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&operation)) {
            auto *selected = store ? (*accessors)->Setter() : (*accessors)->Getter();
            auto *declaration = selected->Function()->Signature();
            if (arm.method == nullptr) {
                arm.method = declaration->Substitute(checker->Relation(), &substitution);
            }
            if (declaration->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE) ||
                (store && !SignatureIsIdenticalTo(checker->Relation(), arm.method, selected))) {
                return std::nullopt;
            }
        } else {
            auto *field = std::get<varbinder::LocalVariable *>(operation);
            auto *declared = field->Declaration()->Node()->AsClassProperty()->TsType();
            if (declared == nullptr ||
                (store && !checker->Relation()->IsIdenticalTo(declared->Substitute(checker->Relation(), &substitution),
                                                              field->TsType()))) {
                return std::nullopt;
            }
        }
    }
    return publication.IsComplete() ? std::optional {arm} : std::nullopt;
}

static bool SameMethodApplication(checker::Checker *checker, checker::SignatureMatch const &first,
                                  checker::SignatureMatch const &second)
{
    auto *relation = checker->Relation();
    if (first.typeArguments.size() != second.typeArguments.size() ||
        !checker::SignatureIsIdenticalTo(relation, first.applied, second.applied)) {
        return false;
    }
    auto *left = first.source->Function();
    auto *right = second.source->Function();
    if (left != right && (!(checker->Overrides(left, right) || checker->Overrides(right, left)) ||
                          !checker::RuntimeSignatureIsIdenticalTo(left->Signature(), right->Signature()))) {
        return false;
    }
    return std::equal(first.typeArguments.begin(), first.typeArguments.end(), second.typeArguments.begin(),
                      [relation](auto *left, auto *right) { return relation->IsIdenticalTo(left, right); });
}

static bool HasMoreSpecificClassCarrier(checker::Checker *checker, checker::Type const *first,
                                        checker::Type const *second)
{
    checker::QueryCacheScope publication;
    checker::RuntimeTypeQuery query(checker->Types());
    auto const &left = query.Get(first);
    auto const &right = query.Get(second);
    using Kind = checker::RuntimeType::Kind;
    if (left.kind != Kind::NOMINAL || right.kind != Kind::NOMINAL ||
        !left.nominal->HasObjectFlag(checker::ObjectFlags::CLASS) ||
        !right.nominal->HasObjectFlag(checker::ObjectFlags::CLASS)) {
        return false;
    }
    return checker::TypeRelation::IsRuntimeSubtypeOf(checker->Types(), left, right) &&
           !checker::TypeRelation::IsRuntimeSubtypeOf(checker->Types(), right, left) && publication.IsComplete();
}

// Each guard must establish its own source facet relative to the remaining
// input, not merely match that facet's erased class. Removing a facet on the
// false edge additionally requires that every value of the facet passes the
// actual guard. The final operation needs no check when the remaining input
// already belongs to its facet. This finite elimination constructs no overlap
// approximation and never treats erased generic applications as source types.
Span<UnionDispatchArm const> PlanUnionDispatch(Checker *checker, Type const *source,
                                              ir::MemberExpression::ComponentAccessorView bindings, bool store)
{
    ES2PANDA_PERF_SCOPE("@union dispatch planning");
    auto *relation = checker->Relation();
    checker::EffectiveTypeQuery effective(checker);
    auto *remaining = const_cast<checker::Type *>(source);
    std::vector<UnionDispatchArm> plan;
    std::vector<size_t> candidates;
    for (size_t i = 0; i < bindings.size(); ++i) {
        candidates.push_back(i);
    }
    std::vector<checker::Type *> tests(bindings.size());
    while (!candidates.empty()) {
        // A method call cannot select a declaration by union order. A strict
        // subclass carrier takes precedence over its erased base. Its test
        // must still prove the selected source facet below. Otherwise prove
        // that overlapping candidates select one applied operation.
        auto canSelect = [&](size_t index) {
            auto *method = std::get_if<checker::SignatureMatch const *>(&bindings[index].second);
            return std::all_of(candidates.begin(), candidates.end(), [&](size_t other) {
                auto *otherMethod = std::get_if<checker::SignatureMatch const *>(&bindings[other].second);
                return index == other || (method == nullptr && otherMethod == nullptr) ||
                       (method != nullptr && otherMethod != nullptr &&
                        SameMethodApplication(checker, **method, **otherMethod)) ||
                       HasMoreSpecificClassCarrier(checker, bindings[index].first, bindings[other].first) ||
                       relation->IsIntersectionSubtypeOf(bindings[index].first, bindings[other].first,
                                                         checker->GlobalNeverType());
            });
        };
        for (auto i : candidates) {
            if (relation->IsSubtypeOf(remaining, bindings[i].first) && canSelect(i)) {
                plan.push_back({i, bindings[i].first, nullptr});
                break;
            }
        }
        if (!plan.empty() && plan.back().test == nullptr) {
            break;
        }
        if (auto common = CommonOperation(checker, bindings, candidates, store);
            common && relation->IsSubtypeOf(remaining, common->receiver)) {
            plan.push_back(*common);
            break;
        }
        size_t next = candidates.size();
        for (size_t position = 0; position < candidates.size(); ++position) {
            auto i = candidates[position];
            if (!canSelect(i)) {
                continue;
            }
            if (tests[i] == nullptr) {
                // Dispatch tests the receiver's VM class. Its source type still
                // determines which member can be read, written or called.
                tests[i] = checker->RemoveUndefinedType(effective.GetErasedType(bindings[i].first));
            }
            auto *test = tests[i];
            if (test->IsTypeError()) {
                continue;
            }
            auto check = checker::GetInstanceofCheck(checker, test);
            auto *accepted = effective.GetInstanceofUpperBound(test);
            if (!accepted->IsTypeError() && relation->IsCoveredByInstanceof(bindings[i].first, check) &&
                relation->IsIntersectionSubtypeOf(remaining, accepted, bindings[i].first)) {
                next = position;
                break;
            }
        }
        if (next == candidates.size()) {
            return {};
        }
        auto selected = candidates[next];
        plan.push_back({selected, bindings[selected].first, tests[selected]});
        candidates.erase(candidates.begin() + static_cast<std::ptrdiff_t>(next));
        remaining = checker->GetNormalizedType(CreateDifferenceType(checker, remaining, bindings[selected].first));
    }
    if (plan.empty() || plan.back().test != nullptr) {
        return {};
    }
    for (auto &arm : plan) {
        auto const &operation = bindings[arm.binding].second;
        if (arm.method != nullptr) {
            continue;
        }
        if (auto *match = std::get_if<SignatureMatch const *>(&operation)) {
            arm.method = (*match)->applied;
        } else if (auto *accessors = std::get_if<AccessorResolution const *>(&operation)) {
            arm.method = store ? (*accessors)->Setter() : (*accessors)->Getter();
            if (arm.method == nullptr || arm.method->IsExtensionAccessor()) {
                return {};
            }
        }
    }
    auto *saved = checker->Allocator()->New<UnionDispatchArm[]>(plan.size());
    std::copy(plan.begin(), plan.end(), saved);
    return {saved, plan.size()};
}

void CheckUnionDispatch(Checker *checker, ir::MemberExpression *member)
{
    auto bindings = member->GetComponentTypeMemberAccessors();
    if (bindings.empty()) {
        return;
    }
    auto flags = GetInitialSearchFlags(member);
    bool const store = (flags & PropertySearchFlags::IS_SETTER) != 0;
    bool const load = !store || (flags & PropertySearchFlags::IS_GETTER) != 0;
    auto *source = member->Object()->TsType();
    Span<UnionDispatchArm const> reads;
    Span<UnionDispatchArm const> writes;
    if (load) {
        reads = PlanUnionDispatch(checker, source, bindings, false);
    }
    if (store) {
        writes = PlanUnionDispatch(checker, source, bindings, true);
    }
    if ((load && reads.empty()) || (store && writes.empty())) {
        auto name = member->IsComputed() ? util::StringView {"index"} : member->Property()->AsIdentifier()->Name();
        checker->LogError(diagnostic::UNRESOLVED_UNION_MEMBER, {name, source}, member->Start());
        return;
    }
    member->SetUnionDispatch(reads, writes);
}

}  // namespace ark::es2panda::checker
