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
#include "checker/typeContext.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "generated/signatures.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>

namespace ark::es2panda::checker {
using Kind = RuntimeType::Kind;

class RuntimeTypeStorage::Impl final {
public:
    explicit Impl(GlobalTypeContext const &owner) : types(owner) {}
    GlobalTypeContext const &types;
    std::recursive_mutex mutex;
    std::unordered_multimap<std::string, RuntimeType> representations;
    std::unordered_map<Type const *, RuntimeType const *> projections;
    std::unordered_map<Type *, Type *> effectiveTypes;
    std::unordered_map<Type const *, bool> referenceCycles;
    std::unordered_map<Type const *, bool> layoutCycles;
    std::vector<RuntimeType const *> records;
    std::unordered_set<RuntimeType const *> registered;
    using ConstructorKey = std::pair<RuntimeType const *, uint32_t>;
    struct ConstructorKeyHash {
        size_t operator()(ConstructorKey const &key) const
        {
            return std::hash<RuntimeType const *> {}(key.first) ^ (std::hash<uint32_t> {}(key.second) << 1U);
        }
    };
    struct ConstructorEntry final {
        std::string name;
        RuntimeArrayConstructor value;
    };
    std::unordered_map<ConstructorKey, ConstructorEntry, ConstructorKeyHash> arrayConstructors;
    std::vector<RuntimeArrayConstructor const *> constructors;
};

RuntimeTypeStorage::RuntimeTypeStorage(GlobalTypeContext const &types) : impl_(std::make_unique<Impl>(types)) {}
RuntimeTypeStorage::~RuntimeTypeStorage() = default;
RuntimeTypeQuery::RuntimeTypeQuery(GlobalTypeContext const &types)
    : types_(types), storage_(*types.runtimeTypes_->impl_)
{
}

std::unique_lock<std::recursive_mutex> RuntimeTypeQuery::Lock() const
{
    return std::unique_lock<std::recursive_mutex>(storage_.mutex);
}

bool RuntimeType::operator==(RuntimeType const &other) const
{
    return kind != Kind::INVALID && other.kind != Kind::INVALID && kind == other.kind && name == other.name;
}

std::string CanonicalRuntimeTypeName(RuntimeType const &type)
{
    if (type.kind == Kind::ARRAY) {
        ES2PANDA_ASSERT(type.members.size() == 1);
        auto name = CanonicalRuntimeTypeName(*type.members.front());
        for (uint32_t index = 0; index < type.rank; ++index) {
            name += "[]";
        }
        return name;
    }
    if (type.kind == Kind::UNION) {
        std::vector<std::string> members;
        members.reserve(type.members.size());
        for (auto *member : type.members) {
            members.push_back(CanonicalRuntimeTypeName(*member));
        }
        std::sort(members.begin(), members.end());
        members.erase(std::unique(members.begin(), members.end()), members.end());
        if (members.size() == 1) {
            return members.front();
        }
        std::string name = "{U";
        for (auto const &member : members) {
            if (name.size() > 2) {
                name += ',';
            }
            name += member;
        }
        return name + '}';
    }
    // Bytecode class descriptors encode both source namespace spellings with
    // the same separator. A binary import reconstructs the dotted form.
    auto name = type.name.Mutf8();
    std::replace(name.begin(), name.end(), '/', '.');
    return name;
}

RuntimeType const &RuntimeTypeQuery::Intern(RuntimeType value, std::string const &name)
{
    // LEGACY: cache keys retain the assembler spelling used by dependency
    // tracking; CanonicalRuntimeTypeName supplies cross-artifact identity.
    // The borrowed hierarchy belongs to a
    // particular immutable declaration version. Rechecking can produce a new
    // version with the same emitted name. Keep old results alive without letting
    // them supply the hierarchy of the replacement; compound views likewise
    // retain the exact versioned members from which they were projected.
    auto range = storage_.representations.equal_range(name);
    for (auto it = range.first; it != range.second; ++it) {
        auto const &previous = it->second;
        if (previous.kind == value.kind && previous.primitive == value.primitive && previous.rank == value.rank &&
            previous.members == value.members &&
            (value.kind != Kind::NOMINAL ||
             previous.nominal->GetConstOriginalBaseType() == value.nominal->GetConstOriginalBaseType())) {
            return previous;
        }
    }
    auto it = storage_.representations.emplace(name, std::move(value));
    // A cache miss can occur during parallel emission, outside the checker
    // lock that protects the shared frontend heap. Borrow the map's owned key
    // instead of allocating another copy in that heap. Map nodes and their
    // immutable keys remain alive across rehashes and query invalidation.
    it->second.name = util::StringView(it->first);
    return it->second;
}

RuntimeType const &RuntimeTypeQuery::Atom(Kind kind)
{
    using S = compiler::Signatures;
    switch (kind) {
        case Kind::ANY:
            return Intern({kind}, std::string(S::ANY_ASSEMBLY_TYPE));
        case Kind::UNDEFINED:
            return Intern({kind}, std::string(S::UNDEFINED_ASSEMBLY_TYPE));
        case Kind::NULL_TYPE:
            return Intern({kind}, std::string(S::NULL_ASSEMBLY_TYPE));
        case Kind::INVALID:
            return Intern({kind}, ERROR_TYPE);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

RuntimeType const &RuntimeTypeQuery::Array(RuntimeType const &element, uint32_t rank)
{
    if (element.kind == Kind::ARRAY)
        return Array(*element.members[0], element.rank + rank);
    RuntimeType result {Kind::ARRAY};
    result.rank = rank;
    result.members.push_back(&element);
    auto name = element.name.Mutf8();
    for (uint32_t i = 0; i < rank; ++i)
        name += "[]";
    return Intern(std::move(result), name);
}

Type const *RuntimeTypeQuery::IntersectionCarrier(IntersectionType const *type)
{
    for (auto *candidate : type->ConstituentTypes()) {
        auto const &view = Read(candidate);
        if (std::all_of(type->ConstituentTypes().begin(), type->ConstituentTypes().end(),
                        [&](auto *other) { return TypeRelation::IsRuntimeSubtypeOf(types_, view, Read(other)); }))
            return candidate;
    }
    // A storage carrier is not a proof of the simultaneous source memberships.
    // Never select Object merely because all constituents are reference types.
    return nullptr;
}

RuntimeType const &RuntimeTypeQuery::ReadUnion(UnionType const *type)
{
    std::vector<RuntimeType const *> members;
    auto append = [&](auto &&self, RuntimeType const &view) -> void {
        if (view.kind == Kind::UNION) {
            for (auto *member : view.members)
                self(self, *member);
        } else if (view.kind != Kind::UNDEFINED) {
            members.push_back(&view);
        }
    };
    for (auto *member : type->ConstituentTypes())
        append(append, Read(member));
    return Union(std::move(members));
}

RuntimeType const &RuntimeTypeQuery::Union(std::vector<RuntimeType const *> members)
{
    if (members.empty())
        return Atom(Kind::UNDEFINED);
    if (std::any_of(members.begin(), members.end(), [](auto *member) { return member->kind == Kind::INVALID; }))
        return Atom(Kind::INVALID);
    std::sort(members.begin(), members.end(), [](auto *a, auto *b) { return a->name < b->name; });
    members.erase(std::unique(members.begin(), members.end(), [](auto *a, auto *b) { return *a == *b; }),
                  members.end());
    // Erasing parameters can expose nominal subtype redundancy that was absent
    // from the source union. Use the relation's runtime judgment, never a second
    // apparent-type construction/normalization of semantic types.
    for (size_t i = 0; i < members.size();) {
        bool redundant = false;
        for (size_t j = 0; j < members.size(); ++j) {
            if (i != j && TypeRelation::IsRuntimeSubtypeOf(types_, *members[i], *members[j])) {
                redundant = true;
                break;
            }
        }
        if (redundant)
            members.erase(members.begin() + i);
        else
            ++i;
    }
    if (members.size() == 1)
        return *members[0];
    std::string name = "{U";
    for (auto *member : members) {
        if (name.size() > 2) {
            name += ',';
        }
        name += member->name.Mutf8();
    }
    name += '}';
    RuntimeType result {Kind::UNION};
    result.members = std::move(members);
    return Intern(std::move(result), name);
}

static TypeFlag PrimitiveKind(Type const *type)
{
    return static_cast<TypeFlag>(type->TypeFlags() &
                                 (TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN | TypeFlag::VOID));
}

Type const *RuntimeTypeQuery::UnboxedType(Type const *type) const
{
    if (type == nullptr || !type->IsObjectType() || !type->IsUnboxableObject())
        return type;
    auto *globals = types_.GlobalTypes();
    switch (type->AsObjectType()->UnboxableKind()) {
#define UNBOXED_VIEW(flag, name) \
    case ObjectFlags::flag:      \
        return globals->name();
        UNBOXED_VIEW(BUILTIN_BOOLEAN, GlobalBooleanType)
        UNBOXED_VIEW(BUILTIN_BYTE, GlobalByteType)
        UNBOXED_VIEW(BUILTIN_SHORT, GlobalShortType)
        UNBOXED_VIEW(BUILTIN_CHAR, GlobalCharType)
        UNBOXED_VIEW(BUILTIN_INT, GlobalIntType)
        UNBOXED_VIEW(BUILTIN_LONG, GlobalLongType)
        UNBOXED_VIEW(BUILTIN_FLOAT, GlobalFloatType)
        UNBOXED_VIEW(BUILTIN_DOUBLE, GlobalDoubleType)
#undef UNBOXED_VIEW
        default:
            ES2PANDA_UNREACHABLE();
    }
}

// Layout references have immutable declaration/application identities. Variance
// annotations share a parameter's original binder; they do not change a cycle.
// This comparison only identifies references, not general source type equality.
bool RuntimeTypeQuery::HasLayoutCycle(Type const *type, Type const *reference)
{
    auto &cache = reference != nullptr ? storage_.referenceCycles : storage_.layoutCycles;
    if (auto found = cache.find(type); found != cache.end()) {
        return found->second;
    }
    auto sameReference = [](Type const *left, Type const *right) {
        if (left == right) {
            return true;
        }
        if (left->IsTypeParameter() && right->IsTypeParameter()) {
            return left->AsTypeParameter()->GetOriginal() == right->AsTypeParameter()->GetOriginal();
        }
        if (!left->IsTypeAliasType() || !right->IsTypeAliasType()) {
            return false;
        }
        auto *first = left->AsTypeAliasType();
        auto *second = right->AsTypeAliasType();
        auto *firstBase = first->base_ == nullptr ? first : first->base_;
        auto *secondBase = second->base_ == nullptr ? second : second->base_;
        auto const &firstArgs = first->typeArguments_;
        auto const &secondArgs = second->typeArguments_;
        return firstBase == secondBase && firstArgs.size() == secondArgs.size() &&
               std::equal(firstArgs.begin(), firstArgs.end(), secondArgs.begin(), [](auto *a, auto *b) {
                   return a == b || (a->IsTypeParameter() && b->IsTypeParameter() &&
                                     a->AsTypeParameter()->GetOriginal() == b->AsTypeParameter()->GetOriginal());
               });
    };
    std::vector<Type const *> active;
    std::unordered_set<Type const *> finished;
    bool incomplete = false;
    auto visit = [&](auto &&self, Type const *current, bool first = false) -> bool {
        if (current == nullptr) {
            incomplete = true;
            return false;
        }
        if (!first && reference != nullptr && sameReference(current, reference)) {
            return true;
        }
        if (std::any_of(active.begin(), active.end(), [&](auto *entry) { return sameReference(entry, current); })) {
            return reference == nullptr;
        }
        if (finished.count(current) != 0) {
            return false;
        }
        active.push_back(current);
        bool cycle = [&]() {
            if (current->IsTypeAliasType()) {
                return self(self, current->AsTypeAliasType()->targetType_);
            }
            if (current->IsTypeParameter()) {
                return self(self, current->AsTypeParameter()->GetConstraintType());
            }
            if (current->IsArrayType()) {
                return self(self, current->AsArrayType()->ElementType());
            }
            if (current->IsUnionType() || current->IsIntersectionType()) {
                auto const &members = current->IsUnionType() ? current->AsUnionType()->ConstituentTypes()
                                                             : current->AsIntersectionType()->ConstituentTypes();
                return std::any_of(members.begin(), members.end(), [&](auto *member) { return self(self, member); });
            }
            if (current->IsReadonlyType()) {
                return self(self, current->AsReadonlyType()->GetUnderlying());
            }
            if (current->IsDifferenceType()) {
                return self(self, current->AsDifferenceType()->Minuend());
            }
            if (current->IsWildcardType()) {
                return self(self, current->AsWildcardType()->GetUnderlying());
            }
            if (current->IsAwaitedType()) {
                bool cycle = false;
                VisitAwaitedConstituents(types_, current, [&](auto *value) { cycle |= self(self, value); });
                return cycle;
            }
            // Nominal generic arguments and arrow signatures do not occur in
            // their runtime class layout. Following them invents false cycles.
            return false;
        }();
        active.pop_back();
        finished.insert(current);
        return cycle;
    };
    bool cycle = visit(visit, type, true);
    if (cycle || !incomplete) {
        cache.emplace(type, cycle);
    } else {
        provisional_ = true;
        QueryCacheScope::MarkIncomplete();
    }
    return cycle;
}

// Recursive layouts need a finite reference carrier, not a query-stack-dependent
// truncation. Follow aliases, bounds and unions, but stop at value constructors:
// arrays and objects are non-null references regardless of their contents. A
// recurrence adds no new leaf. Missing bounds remain provisional and contribute
// Any; they must not turn an unfinished nullable type into a non-null Object.
RuntimeType const &RuntimeTypeQuery::ReferenceUpperBound(Type const *type)
{
    std::vector<Type const *> seen;
    std::vector<RuntimeType const *> members;
    auto append = [&](auto &&self, Type const *current, unsigned excluded = 0U) -> void {
        if (current == nullptr) {
            members.push_back(&Read(nullptr));
            return;
        }
        if (std::find(seen.begin(), seen.end(), current) != seen.end()) {
            // An unguarded recurrence supplies no finite reference witness.
            // It is not bottom and must not freeze a Never element descriptor.
            members.push_back(&Read(nullptr));
            return;
        }
        seen.push_back(current);
        if (current->IsTypeAliasType()) {
            self(self, current->AsTypeAliasType()->GetTargetType(), excluded);
        } else if (current->IsTypeParameter()) {
            self(self, current->AsTypeParameter()->GetConstraintType(), excluded);
        } else if (current->IsUnionType() || current->IsIntersectionType()) {
            // A union of finite constituent covers also covers their intersection.
            // This is a layout upper bound, not a source intersection computer;
            // falling back to Object here would lose a permitted null value.
            auto const &parts = current->IsUnionType() ? current->AsUnionType()->ConstituentTypes()
                                                       : current->AsIntersectionType()->ConstituentTypes();
            for (auto *member : parts)
                self(self, member, excluded);
        } else if (current->IsDifferenceType()) {
            self(self, current->AsDifferenceType()->Minuend(),
                 excluded | GetExplicitNullishMembers(types_, current->AsDifferenceType()->Subtrahend()));
        } else if (current->IsReadonlyType()) {
            self(self, current->AsReadonlyType()->GetUnderlying(), excluded);
        } else if (current->IsWildcardType()) {
            self(self, current->AsWildcardType()->GetUnderlying(), excluded);
        } else if (current->IsAwaitedType()) {
            VisitAwaitedConstituents(types_, current, [&](auto *value) { self(self, value, excluded); });
        } else if (current->IsAnyType() && excluded != 3U) {
            members.push_back(&Atom(Kind::ANY));
        } else if (current->IsNullType()) {
            if ((excluded & 1U) == 0U) {
                members.push_back(&Atom(Kind::NULL_TYPE));
            }
        } else if (!current->IsUndefinedType() && !current->IsNeverType()) {
            members.push_back(&Read(types_.GlobalTypes()->GlobalObjectType()));
        }
        seen.pop_back();
    };
    append(append, type);
    return Union(std::move(members));
}

RuntimeType const &RuntimeTypeQuery::ReadArrayElement(Type const *type)
{
    if (type == nullptr) {
        return Read(type);
    }
    // Choose a finite reference upper bound from the completed layout graph,
    // never from which query happened to run first.
    // Array constructors themselves remain explicit, preserving nested ranks.
    if (type->IsTypeAliasType()) {
        return HasLayoutCycle(type, type) ? ReferenceUpperBound(type)
                                          : ReadArrayElement(type->AsTypeAliasType()->targetType_);
    }
    if (type->IsTypeParameter()) {
        return HasLayoutCycle(type, type) ? ReferenceUpperBound(type)
                                          : ReadArrayElement(type->AsTypeParameter()->GetConstraintType());
    }
    if ((type->IsUnionType() || type->IsIntersectionType()) && HasLayoutCycle(type, nullptr)) {
        return ReferenceUpperBound(type);
    }
    if (type->IsReadonlyType()) {
        return ReadArrayElement(type->AsReadonlyType()->GetUnderlying());
    }
    if (type->IsDifferenceType()) {
        return ReadArrayElement(type->AsDifferenceType()->Minuend());
    }
    if (type->IsWildcardType()) {
        return ReadArrayElement(type->AsWildcardType()->GetUnderlying());
    }
    if (type->IsAwaitedType()) {
        if (HasLayoutCycle(type, type)) {
            return ReferenceUpperBound(type);
        }
        std::vector<RuntimeType const *> values;
        VisitAwaitedConstituents(types_, type, [&](auto *value) { values.push_back(&ReadArrayElement(value)); });
        return Union(std::move(values));
    }
    return Read(type);
}

RuntimeType const &RuntimeTypeQuery::GetArrayElement(Type const *array)
{
    auto lock = Lock();
    auto const &layout = Get(array);
    ES2PANDA_ASSERT(layout.kind == Kind::ARRAY);
    return layout.rank == 1U ? *layout.members[0] : Array(*layout.members[0], layout.rank - 1U);
}

RuntimeType const &RuntimeTypeQuery::Read(Type const *type)
{
    QueryCacheScope publication;
    types_.CheckType(type);
    if (type == nullptr) {
        provisional_ = true;
        QueryCacheScope::MarkIncomplete();
        return Atom(Kind::ANY);
    }
    if (auto it = storage_.projections.find(type); it != storage_.projections.end())
        return *it->second;
    if (std::find(active_.begin(), active_.end(), type) != active_.end()) {
        // Recursive aliases denote potentially unbounded layouts. The recurrence
        // is opaque in the finite runtime view; do not memoize path-local cuts.
        provisional_ = true;
        QueryCacheScope::MarkIncomplete();
        return Atom(Kind::ANY);
    }
    active_.push_back(type);
    auto const &result = [&]() -> RuntimeType const & {
        if (type->IsTypeError())
            return Atom(Kind::INVALID);
        if (type->IsTypeAliasType())
            return Read(type->AsTypeAliasType()->targetType_);
        if (type->IsTypeParameter())
            return Read(type->AsTypeParameter()->GetConstraintType());
        if (type->IsWildcardType())
            return Read(type->AsWildcardType()->GetUnderlying());
        if (type->IsReadonlyType())
            return Read(type->AsReadonlyType()->GetUnderlying());
        if (type->IsDifferenceType()) {
            // Runtime descriptors have no subtraction operator. The minuend is
            // a carrier cover; source exclusions remain relation obligations.
            return Read(type->AsDifferenceType()->Minuend());
        }
        if (type->IsAwaitedType()) {
            std::vector<RuntimeType const *> values;
            VisitAwaitedConstituents(types_, type, [&](Type const *value) { values.push_back(&Read(value)); });
            return Union(std::move(values));
        }
        if (type->IsReturnTypeUtilityType() || type->IsAnyType())
            return Atom(Kind::ANY);
        if (type->IsNeverType() || type->IsUndefinedType())
            return Atom(Kind::UNDEFINED);
        if (type->IsNullType())
            return Atom(Kind::NULL_TYPE);
        if (type->IsPrimitiveType()) {
            RuntimeType value {Kind::PRIMITIVE};
            value.primitive = PrimitiveKind(type);
            using S = compiler::Signatures;
            switch (value.primitive) {
#define PRIMITIVE_VIEW(flag, name) \
    case TypeFlag::flag:           \
        return Intern(std::move(value), std::string(S::name));
                PRIMITIVE_VIEW(BYTE, PRIMITIVE_BYTE)
                PRIMITIVE_VIEW(SHORT, PRIMITIVE_SHORT)
                PRIMITIVE_VIEW(INT, PRIMITIVE_INT)
                PRIMITIVE_VIEW(LONG, PRIMITIVE_LONG)
                PRIMITIVE_VIEW(FLOAT, PRIMITIVE_FLOAT)
                PRIMITIVE_VIEW(DOUBLE, PRIMITIVE_DOUBLE)
                PRIMITIVE_VIEW(CHAR, PRIMITIVE_CHAR)
                PRIMITIVE_VIEW(BOOLEAN, PRIMITIVE_BOOLEAN)
                PRIMITIVE_VIEW(VOID, PRIMITIVE_VOID)
#undef PRIMITIVE_VIEW
                default:
                    ES2PANDA_UNREACHABLE();
            }
        }
        if (type->IsArrayType()) {
            auto *array = type->AsArrayType();
            auto *element = array->ElementType();
            // ValueArray is the unboxed storage form. FixedArray retains its
            // declared element representation; nested dimensions project once.
            if (array->IsValueArray())
                element = UnboxedType(element);
            return Array(ReadArrayElement(element), 1);
        }
        if (type->IsIntersectionType()) {
            auto *carrier = IntersectionCarrier(type->AsIntersectionType());
            return carrier == nullptr ? Atom(Kind::ANY) : Read(carrier);
        }
        if (type->IsUnionType())
            return ReadUnion(type->AsUnionType());
        if (type->IsTupleType())
            return Read(type->AsTupleType()->GetWrapperType());
        if (type->IsArrowType()) {
            auto *function = type->AsArrowType();
            auto *signature = function->ArrowSignature();
            bool tupleRest = signature->HasRestParameter() && signature->RestVar()->TsType()->IsTupleType();
            auto arity = signature->MinimumParameterCount();
            return Read(
                types_.GlobalTypes()->GlobalFunctionBuiltinType(arity, signature->HasRestParameter() && !tupleRest));
        }
        // Literal and builtin object forms share the builtin declaration. Do
        // not recurse through Read(builtin): the builtin itself also satisfies
        // IsStringType/IsBigIntType, so that would turn it into a cycle cut (any).
        auto *nominal = type;
        if (type->IsStringType())
            nominal = types_.GlobalTypes()->GlobalStringBuiltinType();
        else if (type->IsBigIntType())
            nominal = types_.GlobalTypes()->GlobalBigIntBuiltinType();
        if (nominal == nullptr)
            return Read(nullptr);
        ES2PANDA_ASSERT(nominal->IsObjectType());
        RuntimeType value {Kind::NOMINAL};
        value.nominal = nominal->AsObjectType();
        if (!value.nominal->IsHeaderComplete()) {
            provisional_ = true;
            QueryCacheScope::MarkIncomplete();
        }
        auto name = value.nominal->internalName_.Mutf8();
        return Intern(std::move(value), name);
    }();
    active_.pop_back();
    if (!provisional_ && publication.IsComplete())
        storage_.projections.emplace(type, &result);
    return result;
}

// Descriptor lifetime and emission registration are distinct. Provisional
// projections can be borrowed during recursive construction, but their compound
// records must never be emitted just because Intern allocated storage for them.
void RuntimeTypeQuery::Register(RuntimeType const &type)
{
    if ((type.kind != Kind::ARRAY && type.kind != Kind::UNION) || !storage_.registered.insert(&type).second)
        return;
    for (auto *member : type.members)
        Register(*member);
    storage_.records.push_back(&type);
}

RuntimeType const &RuntimeTypeQuery::Get(Type const *type, RuntimeTypeUse use)
{
    auto lock = Lock();
    return ReadForUse(type, use);
}

RuntimeType const &RuntimeTypeQuery::GetForEmission(Type const *type, RuntimeTypeUse use)
{
    auto lock = Lock();
    QueryCacheScope publication;
    auto const &result = ReadForUse(type, use);
    if (!provisional_ && publication.IsComplete())
        Register(result);
    return result;
}

RuntimeType const &RuntimeTypeQuery::ReadForUse(Type const *type, RuntimeTypeUse use)
{
    types_.CheckType(type);
    if (active_.empty())
        provisional_ = false;
    if (use == RuntimeTypeUse::ANNOTATION) {
        // Annotation literal collections use VM arrays even when the declaration
        // uses resizable Array. This wire-format context is distinct from the
        // ordinary nominal representation of Array<T>; emission must not peel
        // semantic types or invent a second set of rank rules itself.
        uint32_t rank = 0;
        auto *element = type;
        std::vector<Type const *> seen;
        while (element != nullptr) {
            if (std::find(seen.begin(), seen.end(), element) != seen.end()) {
                provisional_ = true;
                QueryCacheScope::MarkIncomplete();
                return rank == 0 ? Atom(Kind::ANY) : Array(Atom(Kind::ANY), rank);
            }
            seen.push_back(element);
            if (element->IsTypeAliasType())
                element = element->AsTypeAliasType()->targetType_;
            else if (element->IsTypeParameter())
                element = element->AsTypeParameter()->GetConstraintType();
            else if (element->IsReadonlyType())
                element = element->AsReadonlyType()->GetUnderlying();
            else if (element->IsArrayType()) {
                ++rank;
                element = element->AsArrayType()->ElementType();
            } else if (element->IsResizableArrayType()) {
                ++rank;
                element = element->AsResizableArrayType()->ElementType();
            } else
                break;
        }
        auto const &base = Read(element);
        return rank == 0 ? base : Array(base, rank);
    }
    if (use == RuntimeTypeUse::DECLARATION_PARAMETER || use == RuntimeTypeUse::DECLARATION_RETURN) {
        // Inspect the declaration before erasing its bounds. A concrete Int header
        // uses i32; T extends Int uses a reference slot. Erasing T and then unboxing
        // the bound would silently change the calling convention and lose bridges.
        if (use == RuntimeTypeUse::DECLARATION_RETURN && type != nullptr && type->IsUndefinedType())
            return Read(types_.GlobalTypes()->GlobalVoidType());
        type = UnboxedType(type);
        use = use == RuntimeTypeUse::DECLARATION_RETURN ? RuntimeTypeUse::RETURN : RuntimeTypeUse::VALUE;
    }
    // never in a return position is nonreturning. Undefined is a reachable boxed
    // value (N), while void is the unboxed no-result convention (void). Keeping
    // that distinction preserves effects and materialization at boxing boundaries.
    auto *declared = type;
    if (use == RuntimeTypeUse::RETURN && declared != nullptr && declared->IsTypeAliasType()) {
        std::vector<Type const *> aliases;
        while (declared != nullptr && declared->IsTypeAliasType()) {
            if (std::find(aliases.begin(), aliases.end(), declared) != aliases.end())
                break;
            aliases.push_back(declared);
            declared = declared->AsTypeAliasType()->targetType_;
        }
    }
    if (use == RuntimeTypeUse::RETURN && declared != nullptr && declared->IsNeverType()) {
        return Intern({Kind::NON_RETURNING}, std::string(compiler::Signatures::NOVALUE_ASSEMBLY_TYPE));
    }
    return Read(type);
}

std::vector<RuntimeType const *> const &RuntimeTypeQuery::Records() const
{
    return storage_.records;
}

RuntimeArrayConstructor const &RuntimeTypeQuery::GetArrayConstructor(Type const *type, uint32_t dimensions)
{
    auto lock = Lock();
    auto const &view = Get(type);
    ES2PANDA_ASSERT(view.kind == Kind::ARRAY && dimensions > 0 && dimensions <= view.rank);
    auto key = std::make_pair(&view, dimensions);
    if (auto found = storage_.arrayConstructors.find(key); found != storage_.arrayConstructors.end()) {
        return found->second.value;
    }
    // Allocation arity is operation-specific: new T[n] can allocate only the
    // outer dimension of an array whose element is itself an array. It must
    // never be inferred from rank or cached solely by the source array type.
    auto name = view.name.Mutf8() + std::string(compiler::Signatures::METHOD_SEPARATOR) +
                std::string(compiler::Signatures::CTOR) + std::string(compiler::Signatures::MANGLE_BEGIN) +
                view.name.Mutf8() + std::string(compiler::Signatures::MANGLE_SEPARATOR);
    for (uint32_t i = 0; i < dimensions; ++i)
        name += std::string(compiler::Signatures::PRIMITIVE_INT) + std::string(compiler::Signatures::MANGLE_SEPARATOR);
    name += std::string(compiler::Signatures::PRIMITIVE_VOID) + std::string(compiler::Signatures::MANGLE_SEPARATOR);
    auto entry = RuntimeTypeStorage::Impl::ConstructorEntry {std::move(name), {&view, dimensions, util::StringView {}}};
    auto &stored = storage_.arrayConstructors.emplace(key, std::move(entry)).first->second;
    stored.value.name = util::StringView(stored.name);
    return stored.value;
}

RuntimeArrayConstructor const &RuntimeTypeQuery::GetArrayConstructorForEmission(Type const *type, uint32_t dimensions)
{
    auto lock = Lock();
    QueryCacheScope cacheScope;
    auto const &constructor = GetArrayConstructor(type, dimensions);
    if (!provisional_ && cacheScope.IsComplete()) {
        Register(*constructor.type);
        if (std::find(storage_.constructors.begin(), storage_.constructors.end(), &constructor) ==
            storage_.constructors.end()) {
            storage_.constructors.push_back(&constructor);
        }
    }
    return constructor;
}

std::vector<RuntimeArrayConstructor const *> const &RuntimeTypeQuery::ArrayConstructors() const
{
    return storage_.constructors;
}

void RuntimeTypeQuery::Invalidate()
{
    auto lock = Lock();
    storage_.projections.clear();
    storage_.effectiveTypes.clear();
    storage_.referenceCycles.clear();
    storage_.layoutCycles.clear();
}

void VisitAwaitedConstituents(GlobalTypeContext const &types, Type const *type,
                             std::function<void(Type const *)> const &visitor)
{
    using Input = std::pair<Type const *, unsigned>;
    std::vector<Input> active;
    auto visit = [&](auto &&self, Type const *current, unsigned excluded) -> void {
        Input input {current, excluded};
        if (std::find(active.begin(), active.end(), input) != active.end()) {
            visitor(nullptr);
            return;
        }
        active.push_back(input);
        if (current == nullptr)
            visitor(nullptr);
        else if (current->IsTypeAliasType())
            self(self, current->AsTypeAliasType()->GetTargetType(), excluded);
        else if (current->IsTypeParameter())
            self(self, current->AsTypeParameter()->GetConstraintType(), excluded);
        else if (current->IsWildcardType())
            self(self, current->AsWildcardType()->GetUnderlying(), excluded);
        else if (current->IsDifferenceType()) {
            auto *difference = current->AsDifferenceType();
            self(self, difference->Minuend(), excluded | GetExplicitNullishMembers(types, difference->Subtrahend()));
        } else if (current->IsAwaitedType()) {
            // LEGACY lookup cover for a filtered nested Awaited. The source
            // relation/domain computers retain its exact output exclusions.
            if (excluded != 0U)
                visitor(types.GlobalTypes()->GlobalAnyType());
            else
                self(self, current->AsAwaitedType()->GetUnderlying(), 0U);
        } else if (current->IsUnionType()) {
            for (auto *member : current->AsUnionType()->ConstituentTypes())
                self(self, member, excluded);
        } else if ((current->IsNullType() && (excluded & 1U) != 0) ||
                   ((current->IsUndefinedType() || current->IsVoidType()) && (excluded & 2U) != 0)) {
            // Exactly the excluded input atom contributes no result.
        } else {
            auto projection = ClassifyLegacyAwaitedInput(types, current);
            if (projection.kind == LegacyAwaitedInput::Kind::PROMISE)
                self(self, projection.payload, 0U);
            else
                visitor(projection.kind == LegacyAwaitedInput::Kind::UNKNOWN ? types.GlobalTypes()->GlobalAnyType()
                                                                             : current);
        }
        active.pop_back();
    };
    visit(visit, type, 0U);
}

EffectiveTypeQuery::EffectiveTypeQuery(Checker *checker)
    : checker_(checker), storage_(*checker->Types().runtimeTypes_->impl_)
{
}

Type *EffectiveTypeQuery::GetRuntimeHeaderType(Type const *type, RuntimeTypeUse use)
{
    std::unique_lock<std::recursive_mutex> lock(storage_.mutex);
    QueryCacheScope publication;
    ES2PANDA_ASSERT(active_.empty());
    ES2PANDA_ASSERT(use == RuntimeTypeUse::DECLARATION_PARAMETER || use == RuntimeTypeUse::DECLARATION_RETURN);
    complete_ = true;
    RuntimeTypeQuery runtime(checker_->Types());
    auto const &slot = runtime.Get(type, use);
    auto annotation = [&](Type const *source, RuntimeType const &representation) -> Type * {
        auto *result = ReadRuntimeHeader(representation);
        // A reference descriptor omits undefined: both Object | undefined and
        // Object use the Object slot, and null | undefined uses the Null slot.
        // Reconstructing only the descriptor would strengthen the generated
        // source annotation. Its forwarding return cast would then reject a
        // valid undefined result. Retain the declaration's undefined admission
        // alongside its representation; primitive slots have no such value.
        if (!result->IsTypeError() && representation.kind != Kind::PRIMITIVE &&
            !checker_->Relation()->IsDisjointFromUndefined(source)) {
            result = CreateUnionType(checker_, {result, checker_->GlobalUndefinedType()});
        }
        return result;
    };
    if (type->IsTupleType()) {
        // Tuple rest declarations require their positional shape even though
        // the VM slot is an instance of the generic tuple class. Decode its
        // elements as values, without recursively expanding nested tuple aliases.
        auto readTuple = [&](auto &&self, TupleType const *tuple) -> Type * {
            std::vector<Type *> elements;
            for (auto *element : tuple->GetTupleTypesList()) {
                elements.push_back(element->IsTupleType() ? self(self, element->AsTupleType())
                                                         : annotation(element, runtime.Get(element)));
            }
            return checker_->CreateTupleType(std::move(elements), false);
        };
        return readTuple(readTuple, type->AsTupleType());
    }
    return annotation(type, slot);
}

Type *EffectiveTypeQuery::ReadRuntimeHeader(RuntimeType const &type)
{
    // A generated bridge needs an annotation for the actual erased slot, not a
    // substitution of bounds into its source type. For example, substituting
    // Int | undefined into NonNullable<T> produces Int, whereas the declaration's
    // runtime slot still admits the erased union. Substitution would change the
    // adapter's ABI before it ever reaches ordinary method checking.
    //
    // These annotations deliberately omit source readonly permissions and
    // generic refinements. They are used only after validating the source
    // implementation, in generated forwarding declarations excluded from source
    // member groups. Never use them as cast results or smart-cast facts. Array
    // storage is reconstructed from the descriptor: primitive elements require
    // ValueArray, reference elements FixedArray; outer dimensions are references.
    // Scalar annotations use the ordinary boxed source types (undefined for
    // void); the declaration's slot controls their later primitive lowering.
    switch (type.kind) {
        case Kind::INVALID:
            return checker_->GlobalTypeError();
        case Kind::ANY:
            return checker_->GlobalAnyType();
        case Kind::UNDEFINED:
            return checker_->GlobalUndefinedType();
        case Kind::NULL_TYPE:
            return checker_->GlobalNullType();
        case Kind::NON_RETURNING:
            return checker_->GlobalNeverType();
        case Kind::PRIMITIVE:
            switch (type.primitive) {
#define HEADER_PRIMITIVE(flag, name) \
    case TypeFlag::flag:            \
        return checker_->MaybeBoxType(checker_->name());
                HEADER_PRIMITIVE(BYTE, GlobalByteType)
                HEADER_PRIMITIVE(SHORT, GlobalShortType)
                HEADER_PRIMITIVE(INT, GlobalIntType)
                HEADER_PRIMITIVE(LONG, GlobalLongType)
                HEADER_PRIMITIVE(FLOAT, GlobalFloatType)
                HEADER_PRIMITIVE(DOUBLE, GlobalDoubleType)
                HEADER_PRIMITIVE(CHAR, GlobalCharType)
                HEADER_PRIMITIVE(BOOLEAN, GlobalBooleanType)
                HEADER_PRIMITIVE(VOID, GlobalVoidType)
#undef HEADER_PRIMITIVE
                default:
                    ES2PANDA_UNREACHABLE();
            }
        case Kind::NOMINAL:
            return ReadNominal(const_cast<ObjectType *>(type.nominal));
        case Kind::UNION: {
            std::vector<Type *> members;
            for (auto *member : type.members) {
                members.push_back(ReadRuntimeHeader(*member));
            }
            return CreateUnionType(checker_, std::move(members));
        }
        case Kind::ARRAY: {
            ES2PANDA_ASSERT(type.members[0]->kind != Kind::PRIMITIVE ||
                            type.members[0]->primitive != TypeFlag::VOID);
            auto *element = ReadRuntimeHeader(*type.members[0]);
            if (element->IsTypeError()) {
                return element;
            }
            for (uint32_t rank = 0; rank < type.rank; ++rank) {
                ES2PANDA_ASSERT(!element->IsVoidType());
                element = checker_->CreateArrayType(element, rank == 0 && type.members[0]->kind == Kind::PRIMITIVE);
            }
            return element;
        }
        default:
            ES2PANDA_UNREACHABLE();
    }
}

Type *EffectiveTypeQuery::ReadNominal(ObjectType *type)
{
    QueryCacheScope publication;
    auto *base = type->GetOriginalBaseType();
    if (!base->IsHeaderComplete()) {
        // Declaration construction may not have installed its binders yet.
        // Caching an apparently nongeneric carrier here would survive that
        // installation and silently retain the wrong erased application.
        complete_ = false;
        QueryCacheScope::MarkIncomplete();
        return checker_->GlobalTypeError();
    }
    if (auto found = storage_.effectiveTypes.find(base); found != storage_.effectiveTypes.end()) {
        auto *value = found->second;
        return type->HasTypeFlag(TypeFlag::READONLY) ? checker_->GetReadonlyType(value) : value;
    }
    auto const &parameters = base->TypeArguments();
    // A closed covariant bound is the largest usable argument; contravariant
    // parameters use never. Invariant and dependent bounds retain an existential
    // capture of their declaration binder. Replacing T : Comparable<T> with
    // Comparable<*> changes the quantifier and need not be an upper argument
    // under Comparable's own variance. Keep that dependency opaque instead of
    // inventing a free binder or recursively expanding its F-bound.
    Substitution arguments;
    for (auto *parameter : parameters) {
        ES2PANDA_ASSERT(parameter->IsTypeParameter());
        auto *binder = parameter->AsTypeParameter();
        auto *bound = binder->GetConstraintType();
        if (bound == nullptr) {
            complete_ = false;
            QueryCacheScope::MarkIncomplete();
            return checker_->GlobalTypeError();
        }
        Type *argument = nullptr;
        if (binder->GetVariance() == TypeParameter::Variance::IN) {
            argument = checker_->GlobalNeverType();
        } else if (binder->GetVariance() == TypeParameter::Variance::OUT &&
                   !bound->TypeExpressionContains([&](Type const *part) {
                       return part->IsTypeParameter() &&
                              std::any_of(parameters.begin(), parameters.end(), [&](auto *other) {
                                  return other->AsTypeParameter()->GetOriginal() == part->AsTypeParameter()->GetOriginal();
                              });
                   })) {
            argument = bound;
        } else {
            argument = checker_->Allocator()->New<WildcardType>(checker_->Types(), binder);
        }
        arguments.emplace(binder, argument);
    }
    Type *result = base->Substitute(checker_->Relation(), &arguments);
    if (complete_ && publication.IsComplete()) {
        storage_.effectiveTypes.try_emplace(base, result);
    }
    // readonly limits permitted operations; erasing a runtime descriptor must
    // not grant write access to a source view. Required's value refinements are
    // absent from the original declaration, whereas Partial has its own carrier.
    return type->HasTypeFlag(TypeFlag::READONLY) ? checker_->GetReadonlyType(result) : result;
}

Type *EffectiveTypeQuery::ReadReferenceUpperBound(Type *type)
{
    RuntimeTypeQuery query(checker_->Types());
    auto const &bound = query.ReferenceUpperBound(type);
    if (query.provisional_) {
        complete_ = false;
        QueryCacheScope::MarkIncomplete();
        return checker_->GlobalTypeError();
    }
    // ReferenceUpperBound has a deliberately small codomain: Object, null,
    // undefined and Any (or their union). Reuse that authoritative finite cut,
    // then construct source terms. A general runtime descriptor is not a source
    // type: decoding one would lose readonly and value/reference-array shape.
    auto sourceBound = [&](auto &&self, RuntimeType const &value) -> Type * {
        switch (value.kind) {
            case Kind::ANY:
                return checker_->GlobalAnyType();
            case Kind::UNDEFINED:
                return checker_->GlobalUndefinedType();
            case Kind::NULL_TYPE:
                return checker_->GlobalNullType();
            case Kind::NOMINAL:
                ES2PANDA_ASSERT(value.nominal->GetConstOriginalBaseType() == checker_->GlobalObjectType());
                return checker_->GlobalObjectType();
            case Kind::UNION: {
                std::vector<Type *> members;
                for (auto *member : value.members) {
                    members.push_back(self(self, *member));
                }
                return CreateUnionType(checker_, std::move(members));
            }
            default:
                ES2PANDA_UNREACHABLE();
        }
    };
    return sourceBound(sourceBound, bound);
}

Type *EffectiveTypeQuery::ReadArrayElement(Type *type)
{
    if (type == nullptr) {
        return Read(type);
    }
    RuntimeTypeQuery query(checker_->Types());
    if ((type->IsTypeAliasType() || type->IsTypeParameter() || type->IsAwaitedType()) &&
        query.HasLayoutCycle(type, type)) {
        return ReadReferenceUpperBound(type);
    }
    if ((type->IsUnionType() || type->IsIntersectionType()) && query.HasLayoutCycle(type, nullptr)) {
        return ReadReferenceUpperBound(type);
    }
    if (type->IsTypeAliasType()) {
        return ReadArrayElement(type->AsTypeAliasType()->GetTargetType());
    }
    if (type->IsTypeParameter()) {
        return ReadArrayElement(type->AsTypeParameter()->GetConstraintType());
    }
    if (type->IsWildcardType()) {
        return ReadArrayElement(type->AsWildcardType()->GetUnderlying());
    }
    if (type->IsReadonlyType()) {
        return checker_->GetReadonlyType(ReadArrayElement(type->AsReadonlyType()->GetUnderlying()));
    }
    if (type->IsDifferenceType()) {
        // Unlike a direct non-nullish assertion, an array class test has no
        // per-element non-nullish guard. Match the actual element descriptor.
        return ReadArrayElement(type->AsDifferenceType()->Minuend());
    }
    if (type->IsAwaitedType()) {
        std::vector<Type *> values;
        VisitAwaitedConstituents(checker_->Types(), type, [&](auto *value) {
            values.push_back(ReadArrayElement(const_cast<Type *>(value)));
        });
        return CreateUnionType(checker_, std::move(values));
    }
    return Read(type);
}

Type *EffectiveTypeQuery::Read(Type *type)
{
    QueryCacheScope publication;
    if (type == nullptr || type->IsTypeError()) {
        complete_ = false;
        QueryCacheScope::MarkIncomplete();
        return checker_->GlobalTypeError();
    }
    if (auto found = storage_.effectiveTypes.find(type); found != storage_.effectiveTypes.end()) {
        return found->second;
    }
    if (std::find(active_.begin(), active_.end(), type) != active_.end()) {
        // Productive array cycles have already received their finite element
        // bound. An unguarded recurrence is an unfinished/invalid source graph.
        complete_ = false;
        QueryCacheScope::MarkIncomplete();
        return checker_->GlobalTypeError();
    }
    active_.push_back(type);
    auto *result = [&]() -> Type * {
        if (type->IsTypeAliasType()) {
            return Read(type->AsTypeAliasType()->GetTargetType());
        }
        if (type->IsTypeParameter()) {
            return Read(type->AsTypeParameter()->GetConstraintType());
        }
        if (type->IsWildcardType()) {
            return Read(type->AsWildcardType()->GetUnderlying()->GetConstraintType());
        }
        if (type->IsReadonlyType()) {
            return checker_->GetReadonlyType(Read(type->AsReadonlyType()->GetUnderlying()));
        }
        if (type->IsDifferenceType()) {
            // A source difference does not itself emit a singleton guard. Read the
            // normalized carrier when available; a residual carrier can retain
            // excluded atoms. Public predicate queries account for their guards.
            auto *view = checker_->GetApparentType(type);
            return Read(view != type ? view : type->AsDifferenceType()->Minuend());
        }
        if (type->IsAwaitedType()) {
            std::vector<Type *> values;
            VisitAwaitedConstituents(checker_->Types(), type, [&](Type const *value) {
                values.push_back(Read(const_cast<Type *>(value)));
            });
            return CreateUnionType(checker_, std::move(values));
        }
        if (type->IsReturnTypeUtilityType()) {
            // LEGACY: deferred ReturnType currently has an Any apparent/runtime
            // carrier, even when its bound could provide a narrower result.
            // Match the emitted check; do not invent a bound-based guarantee.
            return checker_->GlobalAnyType();
        }
        if (type->IsNeverType() || type->IsVoidType() || type->IsUndefinedType()) {
            return checker_->GlobalUndefinedType();
        }
        if (type->IsStringLiteralType()) {
            auto *string = checker_->GlobalBuiltinStringType();
            return type->HasTypeFlag(TypeFlag::READONLY) ? checker_->GetReadonlyType(string) : string;
        }
        if (type->IsIntersectionType()) {
            auto *view = checker_->GetApparentType(type);
            if (view != type)
                return Read(view);
            RuntimeTypeQuery query(checker_->Types());
            auto *carrier = query.IntersectionCarrier(type->AsIntersectionType());
            return carrier == nullptr ? checker_->GlobalAnyType() : Read(const_cast<Type *>(carrier));
        }
        if (type->IsUnionType()) {
            std::vector<Type *> members;
            for (auto *member : type->AsUnionType()->ConstituentTypes()) {
                members.push_back(Read(member));
            }
            return CreateUnionType(checker_, std::move(members));
        }
        if (type->IsArrayType()) {
            auto *array = type->AsArrayType();
            auto *element = ReadArrayElement(array->ElementType());
            return checker_->CreateArrayType(element, array->IsValueArray(), type->HasTypeFlag(TypeFlag::READONLY));
        }
        if (type->IsTupleType()) {
            auto *tuple = ReadNominal(type->AsTupleType()->GetWrapperType());
            return type->HasTypeFlag(TypeFlag::READONLY) ? checker_->GetReadonlyType(tuple) : tuple;
        }
        if (type->IsArrowType()) {
            // A carrier test establishes a nominal invocation protocol, not the
            // canonical lambda adapters required by structural arrow subtyping.
            // Source classes may implement FunctionRN without its corresponding
            // fixed-arity FunctionN interface. In particular, testing that raw
            // protocol cannot justify an arrow which can then flow to another
            // arity and call an interface absent from the original object.
            // Function is the source upper bound shared by all arrow carriers;
            // retain the exact emitted protocol in RuntimeTypeQuery instead.
            return ReadNominal(checker_->GlobalBuiltinFunctionType());
        }
        if (type->IsObjectType()) {
            return ReadNominal(type->AsObjectType());
        }
        return type;
    }();
    active_.pop_back();
    if (complete_ && publication.IsComplete()) {
        storage_.effectiveTypes.try_emplace(type, result);
    }
    return result;
}

InstanceofCheck GetInstanceofCheck(Checker const *checker, Type const *target)
{
    target = checker->GetApparentType(target);
    auto *relation = checker->Relation();
    bool acceptsNull = !relation->IsDisjointFromNull(target);
    bool acceptsUndefined = !relation->IsDisjointFromUndefined(target);
    auto *carrier = target->IsNeverType() || relation->IsNullishOnly(target)
                        ? nullptr
                        : &RuntimeTypeQuery(checker->Types()).Get(target);
    return {target, carrier, acceptsNull, acceptsUndefined};
}

ReferenceCastCheck GetReferenceCastCheck(Checker const *checker, Type const *source, Type const *target)
{
    using CastKind = ReferenceCastCheck::Kind;
    target = checker->GetApparentType(target);
    if (target->IsVoidType() || target->IsAnyType()) {
        return {target, nullptr, CastKind::NO_CHECK, false};
    }
    if (target->IsUndefinedType()) {
        return {target, checker->GlobalNeverType(), CastKind::CHECK_CAST, false};
    }
    if (target->IsNeverType()) {
        return {target, target, CastKind::THROW_ON_SUCCESS, true};
    }
    auto *relation = checker->Relation();
    bool rejectsUndefined = !relation->IsDisjointFromUndefined(source) && relation->IsDisjointFromUndefined(target);
    return {target, target, CastKind::CHECK_CAST, rejectsUndefined};
}

Type *EffectiveTypeQuery::GetInstanceofUpperBound(Type *type)
{
    checker_->Types().CheckType(type);
    std::unique_lock<std::recursive_mutex> lock(storage_.mutex);
    QueryCacheScope publication;
    ES2PANDA_ASSERT(active_.empty());
    complete_ = true;
    auto check = GetInstanceofCheck(checker_, type);
    if (!publication.IsComplete()) {
        return checker_->GlobalTypeError();
    }
    if (check.carrier == nullptr) {
        auto *null = check.acceptsNull ? checker_->GlobalNullType() : checker_->GlobalNeverType();
        return check.acceptsUndefined ? CreateUnionType(checker_, {null, checker_->GlobalUndefinedType()}) : null;
    }
    auto *value = check.carrier->kind == Kind::ANY ? checker_->GlobalAnyType() : Read(const_cast<Type *>(check.target));
    if (!complete_ || value->IsTypeError())
        return checker_->GlobalTypeError();
    value = check.acceptsNull ? CreateUnionType(checker_, {value, checker_->GlobalNullType()})
                              : checker_->RemoveNullType(value);
    return check.acceptsUndefined ? CreateUnionType(checker_, {value, checker_->GlobalUndefinedType()})
                                  : checker_->RemoveUndefinedType(value);
}

Type *EffectiveTypeQuery::GetCastUpperBound(Type const *source, Type *target)
{
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    std::unique_lock<std::recursive_mutex> lock(storage_.mutex);
    QueryCacheScope publication;
    complete_ = true;
    auto check = GetReferenceCastCheck(checker_, source, target);
    if (!publication.IsComplete()) {
        return checker_->GlobalTypeError();
    }
    if (check.kind == ReferenceCastCheck::Kind::THROW_ON_SUCCESS)
        return checker_->GlobalNeverType();
    if (check.target->IsUndefinedType() || check.target->IsVoidType())
        return checker_->GlobalUndefinedType();
    if (check.kind == ReferenceCastCheck::Kind::NO_CHECK)
        return checker_->GlobalAnyType();
    auto const &carrier = RuntimeTypeQuery(checker_->Types()).Get(check.carrier);
    // checkcast Any has no null guard. The optional nonnull instruction guards
    // undefined; it must not be credited with a source null-exclusion fact.
    auto *value = carrier.kind == Kind::ANY ? checker_->GlobalAnyType() : Read(const_cast<Type *>(check.target));
    if (!complete_ || value->IsTypeError())
        return checker_->GlobalTypeError();
    return check.rejectsUndefined ? checker_->RemoveUndefinedType(value)
                                  : CreateUnionType(checker_, {value, checker_->GlobalUndefinedType()});
}

}  // namespace ark::es2panda::checker
