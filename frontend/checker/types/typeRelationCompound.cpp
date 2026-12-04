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
#include <optional>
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

static bool IsTruthyOrNullishAtom(Checker *checker, Type const *type)
{
    if (type == nullptr) {
        return false;
    }
    if (type->IsNullType() || type->IsUndefinedType() || type->IsVoidType() || type->IsNeverType()) {
        return true;
    }
    auto const *root = checker->GlobalObjectType();
    if (!type->IsObjectType()) {
        return false;
    }
    // ets.istrue reads a payload for value classes. A completed chain of
    // ordinary source classes instead guarantees reference truthiness.
    std::unordered_set<ObjectType const *> visited;
    auto const *object = type->AsObjectType()->GetConstOriginalBaseType();
    if (object == root) {
        return false;
    }
    while (object != nullptr && object != root) {
        if (!object->IsHeaderComplete() || !visited.insert(object).second) {
            QueryCacheScope::MarkIncomplete();
            return false;
        }
        auto const *declaration = object->GetDeclNode();
        if (!object->HasObjectFlag(ObjectFlags::CLASS) ||
            object->HasObjectFlag(ObjectFlags::VALUE_TYPED | ObjectFlags::ENUM_OBJECT | ObjectFlags::INTERFACE) ||
            declaration == nullptr || !declaration->IsClassDefinition() ||
            declaration->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            return false;
        }
        auto const *super = object->SuperType();
        object = super == nullptr ? nullptr : super->GetConstOriginalBaseType();
    }
    return object == root;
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
        if (type->IsTypeAliasType()) {
            auto *target = type->AsTypeAliasType()->GetTargetType();
            if (target == nullptr) {
                relation_.PreventCaching();
                result = Atom(type);
            } else {
                result = Build(target);
            }
        } else if (type->IsAwaitedType())
            result = BuildLegacyAwaited(type->AsAwaitedType()->GetUnderlying());
        else if (type->IsNeverType())
            result = 0;
        else if (type->IsAnyType())
            result = 1;
        else if (type->IsVoidType())
            result = Atom(relation_.checker_->GlobalUndefinedType());
        else if (type->IsUnionType()) {
            result = BuildJunction(type->AsUnionType()->ConstituentTypes(), false,
                                   [this](auto *part) { return Build(part); });
        } else if (type->IsIntersectionType()) {
            result = BuildJunction(type->AsIntersectionType()->ConstituentTypes(), true,
                                   [this](auto *part) { return Build(part); });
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
        return !CanSatisfy(And(first, Not(second)), Judgment::IDENTITY) &&
               !CanSatisfy(And(second, Not(first)), Judgment::IDENTITY);
    }

    bool PreservesIdentityInUnion(Formula member, Formula other)
    {
        return !CanSatisfy(And(member, Not(other)), Judgment::IDENTITY);
    }

    bool Subtype(Formula sub, Formula super)
    {
        return !CanSatisfy(And(sub, Not(super)), Judgment::SUBTYPE);
    }

    std::vector<ArrowType const *> ArrowTypes(Formula source)
    {
        // Complete binder/projection bounds before enumerating existing atoms.
        // This reuses the same representation as inclusion; no second compound
        // traversal or distribution policy belongs in invocation checking.
        GetConstraints(Judgment::SUBTYPE);
        std::vector<ArrowType const *> candidates;
        for (auto const &atom : atoms_) {
            if (atom.type != nullptr && atom.type->IsArrowType() &&
                std::none_of(candidates.begin(), candidates.end(), [&](auto *other) {
                    return relation_.IsIdenticalTo(atom.type, other);
                })) {
                candidates.push_back(atom.type->AsArrowType());
            }
        }
        candidates.erase(std::remove_if(candidates.begin(), candidates.end(),
                                         [&](auto *arrow) { return !Subtype(source, Build(arrow)); }),
                         candidates.end());
        return candidates;
    }

    template <typename Predicate>
    bool IsCoveredByAtoms(Formula value, Predicate matches)
    {
        return !CanSatisfy(value, Judgment::SUBTYPE, matches);
    }

    NullishDomain GetNullishDomain(Formula value)
    {
        auto null = Atom(relation_.checker_->GlobalNullType());
        auto undefined = Atom(relation_.checker_->GlobalUndefinedType());
        auto &constraints = GetConstraints(Judgment::SUBTYPE);
        auto admitted = And(value, constraints.bounds);
        return {constraints.implications.CanSatisfy(nodes_, And(admitted, null)),
                constraints.implications.CanSatisfy(nodes_, And(admitted, undefined)),
                constraints.implications.CanSatisfy(nodes_, And(admitted, Not(Or(null, undefined))))};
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
    Formula CombineFormulas(Formula const *formulas, size_t count, bool conjunction)
    {
        if (count < 2) {
            return count == 0 ? static_cast<Formula>(conjunction) : formulas[0];
        }
        // Extending a prefix of a wide union of atoms rebuilds its whole
        // decision chain at each step. Combine disjoint spans of operands so
        // only logarithmically many intermediate chains contain each atom.
        auto middle = count / 2;
        auto left = CombineFormulas(formulas, middle, conjunction);
        auto right = CombineFormulas(formulas + middle, count - middle, conjunction);
        return Apply(left, right, conjunction);
    }

    template <typename BuildPart>
    Formula BuildJunction(ArenaVector<Type *> const &parts, bool conjunction, BuildPart buildPart)
    {
        // Build terms in source order so the reduction cannot change the
        // variable order prepared for products of unions.
        std::vector<Formula> formulas;
        formulas.reserve(parts.size());
        for (auto *part : parts) {
            formulas.push_back(buildPart(part));
        }
        return CombineFormulas(formulas.data(), formulas.size(), conjunction);
    }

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
                return BuildJunction(operand->AsUnionType()->ConstituentTypes(), false,
                                     [this](auto *part) { return BuildLegacyAwaited(part); });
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
                auto const &parts = intersection ? type->AsIntersectionType()->ConstituentTypes()
                                                 : type->AsUnionType()->ConstituentTypes();
                return BuildJunction(parts, intersection, [this](auto *part) { return BuildReadonly(part); });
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
    // An atomic constraint either implies membership in another atom or
    // excludes it. Propagate these binary clauses along a diagram path rather
    // than constructing a second diagram for their conjunction. At a true
    // leaf all still unassigned atoms can be false: each clause has a negative
    // premise, and every forced membership has already been propagated.
    class AtomicImplications final {
    public:
        explicit AtomicImplications(size_t variables) : edges_(2 * variables), values_(variables, UNASSIGNED) {}

        void Add(size_t from, size_t to, bool included)
        {
            auto premise = Literal(from, true);
            auto consequence = Literal(to, included);
            edges_[premise].push_back(consequence);
            edges_[consequence ^ 1U].push_back(premise ^ 1U);
        }

        bool CanSatisfy(std::vector<Node> const &nodes, Formula value)
        {
            while (value >= 2U) {
                auto const &node = nodes[value];
                auto assignment = values_[node.variable];
                if (assignment != UNASSIGNED) {
                    value = assignment == 1 ? node.high : node.low;
                    continue;
                }
                if (TryBranch(nodes, node.low, Literal(node.variable, false))) {
                    return true;
                }
                return TryBranch(nodes, node.high, Literal(node.variable, true));
            }
            return value == 1;
        }

    private:
        static constexpr int8_t UNASSIGNED = -1;

        static size_t Literal(size_t variable, bool included)
        {
            return 2 * variable + static_cast<size_t>(included);
        }

        bool Assign(size_t literal)
        {
            auto &value = values_[literal / 2U];
            auto next = static_cast<int8_t>(literal & 1U);
            if (value != UNASSIGNED) {
                return value == next;
            }
            value = next;
            assigned_.push_back(literal);
            return true;
        }

        bool TryBranch(std::vector<Node> const &nodes, Formula value, size_t literal)
        {
            if (value == 0) {
                return false;
            }
            auto checkpoint = assigned_.size();
            bool consistent = Assign(literal);
            for (size_t i = checkpoint; consistent && i < assigned_.size(); ++i) {
                for (auto next : edges_[assigned_[i]]) {
                    if (!Assign(next)) {
                        consistent = false;
                        break;
                    }
                }
            }
            bool satisfied = consistent && CanSatisfy(nodes, value);
            while (assigned_.size() > checkpoint) {
                values_[assigned_.back() / 2U] = UNASSIGNED;
                assigned_.pop_back();
            }
            return satisfied;
        }

        std::vector<std::vector<size_t>> edges_;
        std::vector<int8_t> values_;
        std::vector<size_t> assigned_;
    };

    enum class Judgment { IDENTITY, SUBTYPE };

    struct Constraints {
        Formula bounds;
        size_t atomCount;
        Judgment judgment;
        AtomicImplications implications;
    };

    Constraints &GetConstraints(Judgment judgment)
    {
        if (!constraints_.has_value() || constraints_->judgment != judgment ||
            constraints_->atomCount != atoms_.size()) {
            auto bounds = BuildTypeBounds();
            auto implications = BuildImplications(judgment);
            constraints_ = Constraints {bounds, atoms_.size(), judgment, std::move(implications)};
        }
        return *constraints_;
    }

    template <typename Predicate>
    bool CanSatisfy(Formula value, Judgment judgment, Predicate excluded)
    {
        if (value == 0) {
            return false;
        }
        auto &constraints = GetConstraints(judgment);
        for (size_t i = 0; value != 0 && i < atoms_.size(); ++i) {
            auto atom = atoms_[i];
            if (atom.projection == Projection::TYPE && excluded(atom.type)) {
                value = And(value, Not(Make(i, 0, 1)));
            }
        }
        return value != 0 && constraints.implications.CanSatisfy(nodes_, And(value, constraints.bounds));
    }

    bool CanSatisfy(Formula value, Judgment judgment)
    {
        if (value == 0) {
            return false;
        }
        auto &constraints = GetConstraints(judgment);
        return constraints.implications.CanSatisfy(nodes_, And(value, constraints.bounds));
    }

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
    void AddNullishImplications(AtomicImplications &result, size_t null, size_t undefined)
    {
        result.Add(null, undefined, false);
        for (size_t i = 0; i < atoms_.size(); ++i) {
            auto term = atoms_[i];
            auto *type = term.type;
            bool concrete =
                type != nullptr && term.projection != Projection::LEGACY_AWAITED &&
                (type->IsObjectType() || type->IsArrayType() || type->IsTupleType() || type->IsArrowType() ||
                 type->IsEnumType() || type->HasTypeFlag(TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN));
            if (concrete && !type->IsNullType() && !type->IsUndefinedType() && !type->IsVoidType()) {
                result.Add(i, null, false);
                result.Add(i, undefined, false);
            }
        }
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
            result = BuildJunction(type->AsUnionType()->ConstituentTypes(), false,
                                   [this, awaited](auto *part) { return BuildReturnTypeUpperBound(part, awaited); });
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
            result = BuildJunction(type->AsUnionType()->ConstituentTypes(), false,
                                   [this, excluded](auto *part) { return BuildAwaitedUpperBound(part, excluded); });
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
            else if (projection.kind == LegacyAwaitedInput::Kind::ANY ||
                     projection.kind == LegacyAwaitedInput::Kind::UNKNOWN)
                result = 1;
            else
                result = Filter(Build(type), excluded);
        }
        projecting_.erase(type);
        return result;
    }
    Formula BuildTypeBounds()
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
        return theory;
    }

    AtomicImplications BuildImplications(Judgment judgment)
    {
        auto null = nodes_[Atom(relation_.checker_->GlobalNullType())].variable;
        auto undefined = nodes_[Atom(relation_.checker_->GlobalUndefinedType())].variable;
        AtomicImplications result(atoms_.size());
        AddNullishImplications(result, null, undefined);
        for (size_t i = 0; i < atoms_.size(); ++i) {
            for (size_t j = i + 1; j < atoms_.size(); ++j) {
                auto first = atoms_[i];
                auto second = atoms_[j];
                if (first.projection == Projection::TYPE && second.projection == Projection::TYPE &&
                    HaveDisjointAtomicTypes(relation_, first.type, second.type)) {
                    result.Add(i, j, false);
                }
                bool forward = HasAtomicImplication(first, second, judgment);
                bool backward = HasAtomicImplication(second, first, judgment);
                // LEGACY mutual arrow subtyping permits compatible invocation
                // views with different physical argument layouts. Identity and
                // union pruning preserve that distinction and use only strict
                // atomic inclusion, whereas subtyping retains both directions.
                if (forward && (judgment == Judgment::SUBTYPE || !backward)) {
                    result.Add(i, j, true);
                }
                if (backward && (judgment == Judgment::SUBTYPE || !forward)) {
                    result.Add(j, i, true);
                }
            }
        }
        return result;
    }

    bool HasAtomicImplication(AtomTerm sub, AtomTerm super, Judgment judgment)
    {
        if (sub.type == nullptr || super.type == nullptr) {
            return false;
        }
        if (judgment == Judgment::SUBTYPE && sub.projection != Projection::LEGACY_AWAITED &&
            (sub.type->IsTypeParameter() || sub.type->IsReturnTypeUtilityType()) && !super.type->IsReadonlyType()) {
            return false;
        }
        return AtomicSubtype(sub, super);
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
    std::optional<Constraints> constraints_;
};

std::vector<ArrowType const *> TypeRelation::GetArrowTypes(Type const *source)
{
    checker_->Types().CheckType(source);
    if (source == nullptr) {
        PreventCaching();
        return {};
    }
    if (ContainsTypeError(source) || source->IsMethodType() || source->IsExtensionFuncHelperType()) {
        return {};
    }
    if (source->IsArrowType()) {
        return {source->AsArrowType()};
    }
    if (IsAtomicSubtypeOperand(source) || source->IsPrimitiveType() || source->IsNeverType() ||
        source->IsAnyType()) {
        return {};
    }
    if (auto found = arrowTypes_.find(source); found != arrowTypes_.end()) {
        return found->second;
    }
    QueryCacheScope publication;
    CompoundTypeRelation compound(*this);
    compound.PrepareOperands({source});
    auto result = compound.ArrowTypes(compound.Build(source));
    publication.CacheResult(arrowTypes_, source, result);
    return result;
}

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

bool TypeRelation::HasOnlyTruthyNonNullishValues(Type const *type)
{
    checker_->Types().CheckType(type);
    if (type == nullptr) {
        return false;
    }
    if (auto it = truthyNonNullish_.find(type); it != truthyNonNullish_.end()) {
        return it->second;
    }
    QueryCacheScope publication;
    auto matches = [this](auto *atom) { return IsTruthyOrNullishAtom(checker_, atom); };
    auto result = [&]() {
        if (matches(type)) {
            return true;
        }
        CompoundTypeRelation compound(*this);
        compound.PrepareOperands({type});
        return compound.IsCoveredByAtoms(compound.Build(type), matches);
    }();
    publication.CacheResult(truthyNonNullish_, type, result);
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
        if (projection.kind == LegacyAwaitedInput::Kind::ANY) {
            return checker_->GlobalAnyType();
        }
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
        CompoundTypeRelation compound(*this);
        compound.PrepareOperands({type});
        auto formula = compound.Build(type);
        if (compound.Identical(formula, compound.Build(checker_->GlobalNeverType())))
            return checker_->GlobalNeverType();
        std::unordered_set<Type const *> visited;
        auto find = [&](auto &&self, Type const *value) -> Type const * {
            if (!visited.insert(value).second)
                return nullptr;
            // Prefer a published alias target to its transparent wrapper. The
            // wrapper is not the canonical materialized value requested here.
            if (value->IsTypeAliasType() && value->AsTypeAliasType()->GetTargetType() != nullptr)
                return self(self, value->AsTypeAliasType()->GetTargetType());
            if (value != type && compound.Identical(formula, compound.Build(value)))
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
