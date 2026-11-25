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
#include "checker/queryCacheScope.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/types.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"

#include <algorithm>
#include <cstdint>
#include <initializer_list>
#include <map>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::checker {
// The operand constructors below admit direct atomic introduction into a union.
// Binders, captures and deferred operators can have compound bounds, so their
// inclusion requires the compound relation even when no target arm matches.
bool TypeRelation::IsAtomicSubtypeOperand(Type const *type)
{
    // Synthetic declaration types (MethodType and extension helpers) are not
    // value types: even asking IsReferenceType() of them is invalid. Opt in the
    // concrete value constructors instead of treating every nonprimitive as one.
    return type->IsObjectType() || type->IsArrayType() || type->IsTupleType() || type->IsArrowType() ||
           type->IsNullType() || type->IsUndefinedType();
}

// Runtime layout needs only a certificate for explicit nullish members, never a
// second source-type solver. Unknown binders/projections contribute no members;
// in particular an upper bound cannot establish a member of its parameter.
unsigned GetExplicitNullishMembers(GlobalTypeContext const &types, Type const *type)
{
    types.CheckType(type);
    std::vector<Type const *> active;
    auto visit = [&](auto &&self, Type const *value) -> unsigned {
        if (value == nullptr) {
            QueryCacheScope::MarkIncomplete();
            return 0U;
        }
        if (std::find(active.begin(), active.end(), value) != active.end()) {
            return 0U;
        }
        if (value->IsAnyType())
            return 3U;
        if (value->IsNullType())
            return 1U;
        if (value->IsUndefinedType() || value->IsVoidType())
            return 2U;
        active.push_back(value);
        unsigned result = 0U;
        if (value->IsTypeAliasType())
            result = self(self, value->AsTypeAliasType()->GetTargetType());
        else if (value->IsReadonlyType())
            result = self(self, value->AsReadonlyType()->GetUnderlying());
        else if (value->IsUnionType() || value->IsIntersectionType()) {
            bool meet = value->IsIntersectionType();
            result = meet ? 3U : 0U;
            auto const &parts =
                meet ? value->AsIntersectionType()->ConstituentTypes() : value->AsUnionType()->ConstituentTypes();
            for (auto *part : parts) {
                auto members = self(self, part);
                result = meet ? result & members : result | members;
            }
        }
        active.pop_back();
        return result;
    };
    return visit(visit, type);
}

// Distinct String singletons have no common value despite sharing one runtime
// carrier. Two unrelated class declarations cannot have a common subclass. A final
// class can only satisfy interfaces already implemented by its declaration.
// The VM links fixed and value arrays as final classes extending Object with
// no interface table. Resizable Array uses its ordinary nominal hierarchy.
// Generic arguments and access qualifiers cannot create new class ancestry.
static bool HaveDisjointAtomicTypes(TypeRelation &relation, Type const *left, Type const *right)
{
    if (left != nullptr && right != nullptr && left->IsStringLiteralType() && right->IsStringLiteralType()) {
        return left->AsStringType()->GetValue() != right->AsStringType()->GetValue();
    }
    QueryCacheScope hierarchy;
    if (left != nullptr && right != nullptr && (left->IsArrayType() || right->IsArrayType())) {
        auto *array = left->IsArrayType() ? left : right;
        auto *other = left->IsArrayType() ? right : left;
        return other->IsObjectType() && other->AsObjectType()->IsHeaderComplete() &&
               !relation.IsRuntimeSubtypeOf(array, other) && hierarchy.IsComplete();
    }
    auto getClass = [](Type const *type) -> ObjectType const * {
        if (type == nullptr || !type->IsObjectType()) {
            return nullptr;
        }
        auto *base = type->AsObjectType()->GetConstOriginalBaseType();
        return base->HasObjectFlag(ObjectFlags::CLASS) && !base->HasObjectFlag(ObjectFlags::INTERFACE) &&
                       base->IsHeaderComplete()
                   ? base
                   : nullptr;
    };
    auto *first = getClass(left);
    auto *second = getClass(right);
    if (first != nullptr && second != nullptr) {
        bool related = first == second || relation.IsRuntimeSubtypeOf(first, second) ||
                       relation.IsRuntimeSubtypeOf(second, first);
        return !related && hierarchy.IsComplete();
    }
    if (second != nullptr) {
        first = second;
        right = left;
    }
    if (first == nullptr || right == nullptr) {
        return false;
    }
    auto *decl = first->GetDeclNode();
    return decl != nullptr && decl->HasAnyModifier(ir::ModifierFlags::FINAL) && right->IsObjectType() &&
           right->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE) && right->AsObjectType()->IsHeaderComplete() &&
           !relation.IsRuntimeSubtypeOf(first, right) && hierarchy.IsComplete();
}

// Query-local reduced ordered decision diagrams keep the input factored. We do
// not enumerate a disjunctive normal form or allocate semantic types. A repeated
// formula shares a node, and AND/OR/negation are memoized. Worst-case Boolean
// implication is inherently exponential; equal shared formulas and ordinary
// structural laws must not pay an eager exponential distribution cost.
class TypeRelation::CompoundTypeRelation final {
public:
    explicit CompoundTypeRelation(TypeRelation &relation) : relation_(relation) {}
    using Formula = size_t;

    void PrepareOperands(std::initializer_list<Type const *> operands)
    {
        // Introduce the variables of products together with their factors.
        // A sibling union can otherwise assign all A variables before any B
        // variable for (A1|B1) & ... & (An|Bn), yielding an exponential diagram.
        std::unordered_set<Type const *> visited;
        for (auto *operand : operands) {
            PrepareIntersections(operand, visited);
        }
    }

    std::pair<Formula, Formula> BuildOperands(Type const *first, Type const *second)
    {
        PrepareOperands({first, second});
        return {Build(first), Build(second)};
    }

    Formula Build(Type const *type)
    {
        if (type == nullptr) {
            relation_.PreventCaching();
            return Atom(type);
        }
        if (auto it = formulas_.find(type); it != formulas_.end())
            return it->second;
        if (!active_.insert(type).second) {
            // Recursive source constructors remain opaque atoms here. Closing
            // recursive declaration equivalence belongs to the existing nominal/
            // alias proof, not a guessed fixed point of Boolean expansion.
            relation_.PreventCaching();
            return Atom(type);
        }
        Formula result;
        if (type->IsTypeAliasType() && type->AsTypeAliasType()->GetTargetType() != nullptr) {
            result = Build(type->AsTypeAliasType()->GetTargetType());
        } else if (type->IsAwaitedType())
            result = BuildLegacyAwaited(type->AsAwaitedType()->GetUnderlying());
        else if (type->IsNeverType())
            result = 0;
        else if (type->IsAnyType())
            result = 1;
        else if (type->IsVoidType())
            result = Atom(relation_.checker_->GlobalUndefinedType());
        else if (type->IsUnionType()) {
            result = 0;
            for (auto *part : type->AsUnionType()->ConstituentTypes())
                result = Or(result, Build(part));
        } else if (type->IsIntersectionType()) {
            result = 1;
            for (auto *part : type->AsIntersectionType()->ConstituentTypes())
                result = And(result, Build(part));
        } else if (type->IsDifferenceType()) {
            auto *difference = type->AsDifferenceType();
            result = And(Build(difference->Minuend()), Not(Build(difference->Subtrahend())));
        } else
            result = Atom(type);
        active_.erase(type);
        formulas_.emplace(type, result);
        return result;
    }

    bool Identical(Formula first, Formula second)
    {
        if (first == second)
            return true;
        auto difference = Or(And(first, Not(second)), And(second, Not(first)));
        return And(IdentityConstraints(), difference) == 0;
    }
    bool PreservesIdentityInUnion(Formula member, Formula other)
    {
        auto difference = And(member, Not(other));
        return difference == 0 || And(IdentityConstraints(), difference) == 0;
    }
    bool Subtype(Formula sub, Formula super)
    {
        auto counterexample = And(sub, Not(super));
        return counterexample == 0 || And(SubtypeConstraints(), counterexample) == 0;
    }
    NullishDomain GetNullishDomain(Formula value)
    {
        auto null = Atom(relation_.checker_->GlobalNullType());
        auto undefined = Atom(relation_.checker_->GlobalUndefinedType());
        auto admitted = And(value, SubtypeConstraints());
        return {And(admitted, null) != 0, And(admitted, undefined) != 0, And(admitted, Not(Or(null, undefined))) != 0};
    }
    Formula And(Formula first, Formula second)
    {
        return Apply(first, second, true);
    }
    Formula Or(Formula first, Formula second)
    {
        return Apply(first, second, false);
    }

private:
    void PrepareIntersections(Type const *type, std::unordered_set<Type const *> &visited)
    {
        if (type == nullptr || !visited.insert(type).second) {
            return;
        }
        if (type->IsTypeAliasType()) {
            PrepareIntersections(type->AsTypeAliasType()->GetTargetType(), visited);
        } else if (type->IsDifferenceType()) {
            auto *difference = type->AsDifferenceType();
            PrepareIntersections(difference->Minuend(), visited);
            PrepareIntersections(difference->Subtrahend(), visited);
        } else if (type->IsUnionType()) {
            for (auto *member : type->AsUnionType()->ConstituentTypes()) {
                PrepareIntersections(member, visited);
            }
        } else if (type->IsIntersectionType()) {
            for (auto *member : type->AsIntersectionType()->ConstituentTypes()) {
                PrepareIntersections(member, visited);
            }
            Build(type);
        }
    }

    // These are borrowed constructor terms, never allocated semantic Type nodes
    // or relation context flags. A projected binder must survive distribution of
    // Awaited over a union even when no materialized AwaitedType child exists.
    enum class Projection { TYPE, LEGACY_AWAITED, READONLY_BOUND };
    struct AtomTerm {
        Type const *type;
        Projection projection;
    };
    Formula BuildLegacyAwaited(Type const *operand)
    {
        auto *original = operand;
        operand = relation_.GetLegacyAwaitedOperand(operand);
        if (operand == nullptr)
            return InternAtom({original, Projection::LEGACY_AWAITED});
        if (!awaiting_.insert(operand).second) {
            relation_.PreventCaching();
            return InternAtom({operand, Projection::LEGACY_AWAITED});
        }
        auto result = [&]() -> Formula {
            if (operand->IsUnionType()) {
                Formula result = 0;
                for (auto *part : operand->AsUnionType()->ConstituentTypes())
                    result = Or(result, BuildLegacyAwaited(part));
                return result;
            }
            if (operand->IsDifferenceType()) {
                auto *reduced = relation_.FindEquivalentType(operand);
                if (reduced != operand)
                    return BuildLegacyAwaited(reduced);
            }
            auto projection = ClassifyLegacyAwaitedInput(relation_.checker_->Types(), operand);
            if (operand->IsAnyType() || projection.kind == LegacyAwaitedInput::Kind::VALUE)
                return Build(operand);
            return InternAtom({operand, Projection::LEGACY_AWAITED});
        }();
        awaiting_.erase(operand);
        return result;
    }
    // Borrowed qualified upper bounds keep readonly access attached to every
    // alternative. Stripping the qualifier only for an entire safe target made
    // subtype proofs nontransitive when a mutable union alternative was added.
    // These terms are proof witnesses, never semantic Type allocations or new
    // identity rules for materialized readonly nominal/utility views.
    Formula BuildReadonly(Type const *type)
    {
        if (type == nullptr) {
            relation_.PreventCaching();
            return InternAtom({type, Projection::READONLY_BOUND});
        }
        if (!qualifying_.insert(type).second) {
            relation_.PreventCaching();
            return InternAtom({type, Projection::READONLY_BOUND});
        }
        auto result = [&]() -> Formula {
            if (type->IsTypeAliasType())
                return BuildReadonly(type->AsTypeAliasType()->GetTargetType());
            if (type->IsDifferenceType()) {
                auto *difference = type->AsDifferenceType();
                // This supplies only a readonly upper-bound witness. Qualification
                // is not injective, so do not subtract qualified RHS images.
                return Filter(BuildReadonly(difference->Minuend()),
                              GetExplicitNullishMembers(relation_.checker_->Types(), difference->Subtrahend()));
            }
            if (type->IsUnionType() || type->IsIntersectionType()) {
                bool intersection = type->IsIntersectionType();
                Formula value = intersection ? 1 : 0;
                auto const &parts = intersection ? type->AsIntersectionType()->ConstituentTypes()
                                                 : type->AsUnionType()->ConstituentTypes();
                for (auto *part : parts)
                    value = intersection ? And(value, BuildReadonly(part)) : Or(value, BuildReadonly(part));
                return value;
            }
            if (type->HasTypeFlag(TypeFlag::READONLY) ||
                (!type->IsTypeParameter() && !type->IsObjectType() && !type->IsArrayType() && !type->IsTupleType()))
                return Build(type);
            return InternAtom({type, Projection::READONLY_BOUND});
        }();
        qualifying_.erase(type);
        return result;
    }
    // LEGACY covariance of the declared Awaited operator is retained explicitly.
    // It is not a claimed monotonicity law for arbitrary runtime PromiseLike
    // resolution; that contract must be migrated with Promise construction.
    bool AtomicSubtype(AtomTerm sub, AtomTerm super)
    {
        if (sub.type == nullptr || super.type == nullptr)
            return false;
        if (sub.projection == Projection::READONLY_BOUND) {
            if (super.projection == Projection::READONLY_BOUND)
                return relation_.IsSubtypeOf(sub.type, super.type);
            if (super.projection != Projection::TYPE || !relation_.PreservesReadonlyAccess(super.type))
                return false;
            return relation_.IsSubtypeOf(
                sub.type, super.type->IsReadonlyType() ? super.type->AsReadonlyType()->GetUnderlying() : super.type);
        }
        if (sub.projection != super.projection)
            return false;
        return relation_.IsSubtypeOf(sub.type, super.type);
    }
    struct Node {
        size_t variable;
        Formula low;
        Formula high;
    };
    Formula Make(size_t variable, Formula low, Formula high)
    {
        if (low == high)
            return low;
        auto key = std::make_tuple(variable, low, high);
        if (auto it = nodesByKey_.find(key); it != nodesByKey_.end())
            return it->second;
        auto result = nodes_.size();
        nodes_.push_back({variable, low, high});
        nodesByKey_.emplace(key, result);
        return result;
    }
    Formula Atom(Type const *type)
    {
        return InternAtom({type, Projection::TYPE});
    }
    Formula InternAtom(AtomTerm term)
    {
        for (size_t i = 0; i < atoms_.size(); ++i) {
            auto other = atoms_[i];
            if (term.projection == other.projection &&
                (term.type == other.type ||
                 (term.type != nullptr && other.type != nullptr && relation_.IsIdenticalTo(term.type, other.type))))
                return Make(i, 0, 1);
        }
        auto index = atoms_.size();
        atoms_.push_back(term);
        return Make(index, 0, 1);
    }
    Formula Not(Formula value)
    {
        if (value < 2U)
            return 1U - value;
        if (auto it = negations_.find(value); it != negations_.end())
            return it->second;
        auto node = nodes_[value];
        auto low = Not(node.low);
        auto high = Not(node.high);
        auto result = Make(node.variable, low, high);
        negations_.emplace(value, result);
        return result;
    }
    Formula Apply(Formula first, Formula second, bool conjunction)
    {
        if (first == second)
            return first;
        if (conjunction) {
            if (first == 0 || second == 0)
                return 0;
            if (first == 1)
                return second;
            if (second == 1)
                return first;
        } else {
            if (first == 1 || second == 1)
                return 1;
            if (first == 0)
                return second;
            if (second == 0)
                return first;
        }
        if (first > second)
            std::swap(first, second);
        auto key = std::make_tuple(first, second, conjunction);
        if (auto it = applications_.find(key); it != applications_.end())
            return it->second;
        auto left = nodes_[first];
        auto right = nodes_[second];
        auto variable = std::min(left.variable, right.variable);
        auto low = Apply(left.variable == variable ? left.low : first, right.variable == variable ? right.low : second,
                         conjunction);
        auto high = Apply(left.variable == variable ? left.high : first,
                          right.variable == variable ? right.high : second, conjunction);
        auto result = Make(variable, low, high);
        applications_.emplace(key, result);
        return result;
    }
    Formula Implies(Formula first, Formula second)
    {
        return Or(Not(first), second);
    }
    Formula NullishConstraints()
    {
        auto null = Atom(relation_.checker_->GlobalNullType());
        auto undefined = Atom(relation_.checker_->GlobalUndefinedType());
        Formula theory = Not(And(null, undefined));
        for (size_t i = 0; i < atoms_.size(); ++i) {
            auto term = atoms_[i];
            // Intrinsic constructor facts only. Bounds and deferred projections
            // are handled by the same Boolean theory as ordinary inclusion, below;
            // consulting a separate nullish approximation here made the proof
            // depend on two independently implemented inclusion rules.
            auto *type = term.type;
            bool concrete =
                type != nullptr && term.projection != Projection::LEGACY_AWAITED &&
                (type->IsObjectType() || type->IsArrayType() || type->IsTupleType() || type->IsArrowType() ||
                 type->IsEnumType() || type->HasTypeFlag(TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN));
            if (concrete && !type->IsNullType() && !type->IsUndefinedType() && !type->IsVoidType()) {
                auto atom = Make(i, 0, 1);
                theory = And(theory, Implies(atom, Not(Or(null, undefined))));
            }
        }
        return theory;
    }
    Formula IdentityConstraints()
    {
        Formula theory = TypeConstraints();
        // LEGACY boundary: atomic arrow compatibility is a preorder on source
        // invocation views, not extensional equality of value sets. For example,
        // () => R and (x?: Any) => R are mutually subtype-related and both emitted
        // lambdas implement Function0/Function1, but only the second written view
        // permits a supplied argument. Collapsing their identity here changes
        // which calls a program can express; forbidding their inclusion instead
        // would reject supported assignments despite their compatible emitted
        // protocols. A narrower static policy could still be safe.
        //
        // Proper atomic inclusion supplies absorption for identity. Subtyping
        // retains both compatibility directions. A difference between mutually
        // compatible arrows can therefore be below Never without being identical
        // to Never. Reduction and union pruning must preserve identity so the
        // same difference has one meaning at the root and inside another type.
        for (size_t i = 0; i < atoms_.size(); ++i) {
            for (size_t j = 0; j < atoms_.size(); ++j) {
                if (i != j && atoms_[i].type != nullptr && atoms_[j].type != nullptr &&
                    AtomicSubtype(atoms_[i], atoms_[j]) && !AtomicSubtype(atoms_[j], atoms_[i]))
                    theory = And(theory, Implies(Make(i, 0, 1), Make(j, 0, 1)));
            }
        }
        return theory;
    }
    Formula Filter(Formula value, unsigned excluded)
    {
        if ((excluded & 1U) != 0)
            value = And(value, Not(Atom(relation_.checker_->GlobalNullType())));
        if ((excluded & 2U) != 0)
            value = And(value, Not(Atom(relation_.checker_->GlobalUndefinedType())));
        return value;
    }
    // LEGACY source utility projections, deliberately separate from Boolean set
    // construction and proof. ReturnType uses declared arrow return bounds.
    // Awaited retains the inherited declared-Promise policy, including its
    // covariance rule, not raw PromiseLike/VM resolution. See awaitedType.cpp
    // for concrete failures and the coupled migration this policy requires.
    // Unsupported qualified/compound projections use Any as their upper bound;
    // they must not select a nominal Object witness or guess an intersection.
    Formula BuildReturnTypeUpperBound(Type const *type, bool awaited)
    {
        if (type == nullptr) {
            relation_.PreventCaching();
            return 1;
        }
        if (!projecting_.insert(type).second) {
            relation_.PreventCaching();
            return 1;
        }
        Formula result = 1;
        if (type->IsTypeParameter())
            result = BuildReturnTypeUpperBound(type->AsTypeParameter()->GetConstraintType(), awaited);
        else if (type->IsTypeAliasType())
            result = BuildReturnTypeUpperBound(type->AsTypeAliasType()->GetTargetType(), awaited);
        else if (type->IsDifferenceType())
            result = BuildReturnTypeUpperBound(type->AsDifferenceType()->Minuend(), awaited);
        else if (type->IsUnionType()) {
            result = 0;
            for (auto *part : type->AsUnionType()->ConstituentTypes())
                result = Or(result, BuildReturnTypeUpperBound(part, awaited));
        } else if (type->IsArrowType()) {
            auto *value = type->AsArrowType()->ArrowSignature()->ReturnType();
            result = awaited ? BuildAwaitedUpperBound(value, 0U) : Build(value);
        }
        projecting_.erase(type);
        return result;
    }
    Formula BuildAwaitedUpperBound(Type const *type, unsigned excluded)
    {
        if (type == nullptr) {
            relation_.PreventCaching();
            return 1;
        }
        if (!projecting_.insert(type).second) {
            relation_.PreventCaching();
            return 1;
        }
        Formula result;
        if (type->IsTypeParameter())
            result = BuildAwaitedUpperBound(type->AsTypeParameter()->GetConstraintType(), excluded);
        else if (type->IsTypeAliasType())
            result = BuildAwaitedUpperBound(type->AsTypeAliasType()->GetTargetType(), excluded);
        else if (type->IsWildcardType())
            result = BuildAwaitedUpperBound(type->AsWildcardType()->GetUnderlying(), excluded);
        else if (type->IsDifferenceType()) {
            auto *difference = type->AsDifferenceType();
            // Image(A - B) is contained in Image(A), not Image(A) - Image(B).
            // Only known nullish inputs survive this legacy projection unchanged.
            result =
                BuildAwaitedUpperBound(difference->Minuend(), excluded | GetExplicitNullishMembers(relation_.checker_->Types(),
                                                                                           difference->Subtrahend()));
        } else if (type->IsUnionType()) {
            result = 0;
            for (auto *part : type->AsUnionType()->ConstituentTypes())
                result = Or(result, BuildAwaitedUpperBound(part, excluded));
        } else if (type->IsReturnTypeUtilityType()) {
            result = BuildReturnTypeUpperBound(type->AsReturnTypeUtilityType()->GetUnderlying(), true);
        } else if (type->IsAwaitedType())
            result = Filter(Build(type), excluded);
        else {
            auto projection = ClassifyLegacyAwaitedInput(relation_.checker_->Types(), type);
            // LEGACY declared-Promise payload rule; the raw runtime/thenable
            // limitations are documented in awaitedType.cpp. Input subtraction
            // must still never leak into that declared payload.
            if (projection.kind == LegacyAwaitedInput::Kind::PROMISE)
                result = BuildAwaitedUpperBound(projection.payload, 0U);
            else if (projection.kind == LegacyAwaitedInput::Kind::UNKNOWN)
                result = 1;
            else
                result = Filter(Build(type), excluded);
        }
        projecting_.erase(type);
        return result;
    }
    Formula TypeConstraints()
    {
        Formula theory = 1;
        // Parameters remain atoms with one-way upper-bound obligations. There is
        // no converse introduction rule for arbitrary values of a binder's bound.
        for (size_t i = 0; i < atoms_.size(); ++i) {
            auto term = atoms_[i];
            auto *type = term.type;
            if (term.projection == Projection::LEGACY_AWAITED) {
                auto bound = BuildAwaitedUpperBound(type, 0U);
                theory = And(theory, Implies(Make(i, 0, 1), bound));
            } else if (term.projection == Projection::TYPE && type != nullptr &&
                       (type->IsTypeParameter() || type->IsWildcardType())) {
                auto bound = Build(type->IsTypeParameter() ? type->AsTypeParameter()->GetConstraintType()
                                                           : type->AsWildcardType()->GetUnderlying());
                theory = And(theory, Implies(Make(i, 0, 1), bound));
            } else if (term.projection == Projection::READONLY_BOUND) {
                if (type != nullptr && type->IsTypeParameter()) {
                    auto bound = BuildReadonly(type->AsTypeParameter()->GetConstraintType());
                    theory = And(theory, Implies(Make(i, 0, 1), bound));
                }
            } else if (type != nullptr && type->IsReadonlyType()) {
                auto bound = BuildReadonly(type->AsReadonlyType()->GetUnderlying());
                theory = And(theory, Implies(Make(i, 0, 1), bound));
            } else if (type != nullptr && type->IsAwaitedType()) {
                auto bound = BuildAwaitedUpperBound(type->AsAwaitedType()->GetUnderlying(), 0U);
                theory = And(theory, Implies(Make(i, 0, 1), bound));
            } else if (type != nullptr && type->IsReturnTypeUtilityType()) {
                auto bound = BuildReturnTypeUpperBound(type->AsReturnTypeUtilityType()->GetUnderlying(), false);
                theory = And(theory, Implies(Make(i, 0, 1), bound));
            }
        }
        for (size_t i = 0; i < atoms_.size(); ++i) {
            if (atoms_[i].projection != Projection::TYPE) {
                continue;
            }
            for (size_t j = i + 1; j < atoms_.size(); ++j) {
                if (atoms_[j].projection == Projection::TYPE &&
                    HaveDisjointAtomicTypes(relation_, atoms_[i].type, atoms_[j].type)) {
                    theory = And(theory, Not(And(Make(i, 0, 1), Make(j, 0, 1))));
                }
            }
        }
        return And(theory, NullishConstraints());
    }
    Formula SubtypeConstraints()
    {
        Formula theory = TypeConstraints();
        for (size_t i = 0; i < atoms_.size(); ++i) {
            for (size_t j = 0; j < atoms_.size(); ++j) {
                if (i != j && atoms_[i].type != nullptr && atoms_[j].type != nullptr &&
                    (atoms_[i].projection == Projection::LEGACY_AWAITED ||
                     (!atoms_[i].type->IsTypeParameter() && !atoms_[i].type->IsReturnTypeUtilityType()) ||
                     atoms_[j].type->IsReadonlyType()) &&
                    AtomicSubtype(atoms_[i], atoms_[j]))
                    theory = And(theory, Implies(Make(i, 0, 1), Make(j, 0, 1)));
            }
        }
        return theory;
    }
    TypeRelation &relation_;
    std::vector<AtomTerm> atoms_;
    std::vector<Node> nodes_ {{SIZE_MAX, 0, 0}, {SIZE_MAX, 1, 1}};
    std::map<std::tuple<size_t, Formula, Formula>, Formula> nodesByKey_;
    std::map<std::tuple<Formula, Formula, bool>, Formula> applications_;
    std::unordered_map<Formula, Formula> negations_;
    std::unordered_map<Type const *, Formula> formulas_;
    std::unordered_set<Type const *> active_;
    std::unordered_set<Type const *> projecting_;
    std::unordered_set<Type const *> awaiting_;
    std::unordered_set<Type const *> qualifying_;
};

NullishDomain TypeRelation::GetNullishDomain(Type const *type)
{
    checker_->Types().CheckType(type);
    if (auto it = nullishDomains_.find(type); it != nullishDomains_.end())
        return it->second;
    QueryCacheScope publication;
    if (type != nullptr && type->IsUnionType()) {
        // A disjunction admits a domain when one of its alternatives can admit
        // it. No all-pairs theory of unrelated alternatives is needed. These
        // remain possible-domain bits, never witnesses that a value exists.
        NullishDomain result {false, false, false};
        for (auto *member : type->AsUnionType()->ConstituentTypes()) {
            auto domain = GetNullishDomain(member);
            result.nullValue = result.nullValue || domain.nullValue;
            result.undefinedValue = result.undefinedValue || domain.undefinedValue;
            result.other = result.other || domain.other;
        }
        publication.CacheResult(nullishDomains_, type, result);
        return result;
    }
    CompoundTypeRelation compound(*this);
    compound.PrepareOperands({type});
    auto result = compound.GetNullishDomain(compound.Build(type));
    publication.CacheResult(nullishDomains_, type, result);
    return result;
}

bool TypeRelation::CheckCompoundIdentity(Type const *first, Type const *second)
{
    CompoundTypeRelation compound(*this);
    auto [left, right] = compound.BuildOperands(first, second);
    return compound.Identical(left, right);
}

bool TypeRelation::CheckCompoundIdentityInclusion(Type const *sub, Type const *super)
{
    CompoundTypeRelation compound(*this);
    auto [left, right] = compound.BuildOperands(sub, super);
    return compound.PreservesIdentityInUnion(left, right);
}

bool TypeRelation::CheckCompoundSubtype(Type const *sub, Type const *super)
{
    CompoundTypeRelation compound(*this);
    auto [left, right] = compound.BuildOperands(sub, super);
    return compound.Subtype(left, right);
}
bool TypeRelation::IsIntersectionSubtypeOf(Type const *first, Type const *second, Type const *super)
{
    checker_->Types().CheckType(first);
    checker_->Types().CheckType(second);
    checker_->Types().CheckType(super);
    QueryCacheScope publication;
    // Each conjunct is an upper bound of the intersection. Discharge these
    // ordinary inclusions before building a Boolean theory of unrelated arms.
    if (first == super || second == super || IsSubtypeOf(first, super) || IsSubtypeOf(second, super)) {
        return true;
    }
    if (super != nullptr && super->IsNeverType() && HaveDisjointAtomicTypes(*this, first, second)) {
        return true;
    }
    CompoundTypeRelation compound(*this);
    compound.PrepareOperands({first, second, super});
    auto left = compound.Build(first);
    auto right = compound.Build(second);
    auto target = compound.Build(super);
    return compound.Subtype(compound.And(left, right), target);
}

Type const *TypeRelation::GetLegacyAwaitedOperand(Type const *operand)
{
    // Canonicalize only explicit source syntax under the LEGACY declared-Promise
    // policy in awaitedType.cpp. A binder is retained; its upper bound is not
    // an identity substitution for a deferred operation.
    std::vector<Type const *> visited;
    while (operand != nullptr) {
        if (std::find(visited.begin(), visited.end(), operand) != visited.end())
            break;
        visited.push_back(operand);
        if (operand->IsTypeAliasType()) {
            operand = operand->AsTypeAliasType()->GetTargetType();
            continue;
        }
        if (operand->IsAwaitedType()) {
            operand = operand->AsAwaitedType()->GetUnderlying();
            continue;
        }
        auto projection = ClassifyLegacyAwaitedInput(checker_->Types(), operand);
        if (projection.kind == LegacyAwaitedInput::Kind::PROMISE) {
            operand = projection.payload;
            continue;
        }
        return operand;
    }
    PreventCaching();
    return nullptr;
}

Type const *TypeRelation::FindEquivalentType(Type const *type)
{
    checker_->Types().CheckType(type);
    if (!type->IsUnionType() && !type->IsIntersectionType() && !type->IsDifferenceType() && !type->IsAwaitedType() &&
        !type->IsReadonlyType() && !type->IsTypeParameter() && !type->IsWildcardType() &&
        !type->IsReturnTypeUtilityType())
        return type;
    if (auto it = reducedTypes_.find(type); it != reducedTypes_.end())
        return it->second;
    QueryCacheScope publication;
    if (std::find(reducingTypes_.begin(), reducingTypes_.end(), type) != reducingTypes_.end()) {
        PreventCaching();
        return type;
    }
    reducingTypes_.push_back(type);
    struct Pop final {
        std::vector<Type const *> &values;
        ~Pop()
        {
            values.pop_back();
        }
    } pop {reducingTypes_};
    auto *result = [&]() -> Type const * {
        if (type->IsTypeParameter() || type->IsWildcardType()) {
            auto *bound = type->IsTypeParameter() ? type->AsTypeParameter()->GetConstraintType()
                                                  : type->AsWildcardType()->GetUnderlying();
            if (bound == nullptr) {
                PreventCaching();
                return type;
            }
            // Only the empty bound determines the parameter itself. Do not turn
            // T into a nonempty upper bound, nor reopen a Boolean proof merely to
            // rediscover that a published ordinary bound is not empty.
            return FindEquivalentType(bound)->IsNeverType() ? checker_->GlobalNeverType() : type;
        }
        // Every projection preserves the empty input. Keep qualified compound
        // operands symbolic; distributing readonly over meet/subtraction is not
        // an identity law for a non-injective access projection.
        if (type->IsReadonlyType() &&
            CheckCompoundIdentity(type->AsReadonlyType()->GetUnderlying(), checker_->GlobalNeverType()))
            return checker_->GlobalNeverType();
        if (type->IsUnionType()) {
            auto members = GetUnionMembers(type->AsUnionType());
            if (members.empty())
                return checker_->GlobalNeverType();
            if (members.size() == 1)
                return members.front() == type ? type : NormalizeRelationOperand(members.front());
            // Ordinary unions already have an atomic antichain normal form.
            // Rebuilding all-pairs Boolean theories here only revisits unrelated
            // recursive alternatives; no compound cancellation is possible.
            if (std::all_of(members.begin(), members.end(), IsAtomicSubtypeOperand))
                return type;
        }
        if (type->IsAwaitedType()) {
            auto *operand = GetLegacyAwaitedOperand(type->AsAwaitedType()->GetUnderlying());
            if (operand == nullptr)
                return type;
            auto projection = ClassifyLegacyAwaitedInput(checker_->Types(), operand);
            if (projection.kind == LegacyAwaitedInput::Kind::VALUE)
                return NormalizeRelationOperand(operand);
        }
        if (CheckCompoundIdentity(type, checker_->GlobalNeverType()))
            return checker_->GlobalNeverType();
        std::unordered_set<Type const *> visited;
        auto find = [&](auto &&self, Type const *value) -> Type const * {
            if (!visited.insert(value).second)
                return nullptr;
            // Prefer a published alias target to its transparent wrapper. The
            // wrapper is not the canonical materialized value requested here.
            if (value->IsTypeAliasType() && value->AsTypeAliasType()->GetTargetType() != nullptr)
                return self(self, value->AsTypeAliasType()->GetTargetType());
            if (value != type && CheckCompoundIdentity(type, value))
                return value;
            if (value->IsUnionType()) {
                for (auto *part : value->AsUnionType()->ConstituentTypes())
                    if (auto *result = self(self, part))
                        return result;
            } else if (value->IsIntersectionType()) {
                for (auto *part : value->AsIntersectionType()->ConstituentTypes())
                    if (auto *result = self(self, part))
                        return result;
            } else if (value->IsDifferenceType()) {
                auto *difference = value->AsDifferenceType();
                if (auto *result = self(self, difference->Minuend()))
                    return result;
                // A - (A - B) can reduce to an existing B. Search both
                // operands so scalar conversions consume that same normal form.
                return self(self, difference->Subtrahend());
            } else if (value->IsAwaitedType()) {
                if (auto *operand = GetLegacyAwaitedOperand(value->AsAwaitedType()->GetUnderlying()))
                    return self(self, operand);
            } else if (value->IsObjectType()) {
                auto projection = ClassifyLegacyAwaitedInput(checker_->Types(), value);
                if (projection.kind == LegacyAwaitedInput::Kind::PROMISE)
                    return self(self, projection.payload);
            }
            return nullptr;
        };
        auto *result = find(find, type);
        return result == nullptr ? type : result;
    }();
    publication.CacheResult(reducedTypes_, type, result);
    return result;
}

}  // namespace ark::es2panda::checker
