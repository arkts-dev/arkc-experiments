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
#include "checker/declarations.h"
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
    std::unordered_map<ObjectType const *, ObjectType *> erasedApplications;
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
    // from the source union. Compare the resulting VM types directly.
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

static void WalkAwaitedConstituents(GlobalTypeContext const &types, Type const *type,
                                    std::function<void(Type const *)> const &visitor, bool useBounds);

template <typename Visitor>
static bool AnyLayoutChild(GlobalTypeContext const &types, Type const *type, Visitor visit, bool useBounds)
{
    if (type->IsTypeAliasType()) {
        return visit(type->AsTypeAliasType()->GetTargetType());
    }
    if (type->IsTypeParameter()) {
        return visit(type->AsTypeParameter()->GetConstraintType());
    }
    if (type->IsArrayType()) {
        return visit(type->AsArrayType()->ElementType());
    }
    if (type->IsUnionType() || type->IsIntersectionType()) {
        auto const &members = type->IsUnionType() ? type->AsUnionType()->ConstituentTypes()
                                                  : type->AsIntersectionType()->ConstituentTypes();
        return std::any_of(members.begin(), members.end(), visit);
    }
    if (type->IsReadonlyType()) {
        return visit(type->AsReadonlyType()->GetUnderlying());
    }
    if (type->IsDifferenceType()) {
        return visit(type->AsDifferenceType()->Minuend());
    }
    if (type->IsWildcardType()) {
        return visit(type->AsWildcardType()->GetUnderlying());
    }
    if (type->IsAwaitedType()) {
        bool found = false;
        WalkAwaitedConstituents(types, type, [&](auto *value) { found = found || visit(value); }, useBounds);
        return found;
    }
    // Nominal arguments, tuple elements, and arrow parameter and return types
    // do not select the VM class allocated for their enclosing type.
    return false;
}

// FixedArray retains its component class. In singleton<T>(x: T), allocating
// Object[] for [x] would fail the caller's String[] check for singleton<string>.
// Array<T>, in contrast, has one VM class for every T. Follow only inputs that
// select the component descriptor, expanding aliases and nested fixed arrays.
bool RuntimeTypeQuery::HasKnownArrayClass(ArrayType const *array) const
{
    std::unordered_set<Type const *> seen;
    auto unresolved = [&](auto &&self, Type const *part) -> bool {
        // ReturnType<F> remains symbolic until F is substituted. Its erased Any
        // descriptor cannot select the array class expected by a concrete caller.
        if (part == nullptr || part->IsTypeParameter() || part->IsReturnTypeUtilityType()) {
            return true;
        }
        return AnyLayoutChild(types_, part, [&](auto *child) {
            return seen.insert(child).second && self(self, child);
        }, false);
    };
    return !unresolved(unresolved, array->ElementType());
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
        bool cycle = AnyLayoutChild(types_, current, [&](auto *child) { return self(self, child); }, true);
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
    storage_.erasedApplications.clear();
    storage_.referenceCycles.clear();
    storage_.layoutCycles.clear();
}

static void WalkAwaitedConstituents(GlobalTypeContext const &types, Type const *type,
                                    std::function<void(Type const *)> const &visitor, bool useBounds)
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
        else if (current->IsTypeParameter() && !useBounds)
            visitor(current);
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
            if (excluded != 0U && useBounds)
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
            if (projection.kind == LegacyAwaitedInput::Kind::PROMISE) {
                self(self, projection.payload, 0U);
            } else if (projection.kind == LegacyAwaitedInput::Kind::ANY ||
                       (projection.kind == LegacyAwaitedInput::Kind::UNKNOWN && useBounds)) {
                // A carrier may widen an unresolved operand to Any. Array allocation
                // still needs the operand to check whether substitution changes its class.
                visitor(types.GlobalTypes()->GlobalAnyType());
            } else {
                visitor(current);
            }
        }
        active.pop_back();
    };
    visit(visit, type, 0U);
}

void VisitAwaitedConstituents(GlobalTypeContext const &types, Type const *type,
                              std::function<void(Type const *)> const &visitor)
{
    WalkAwaitedConstituents(types, type, visitor, true);
}

EffectiveTypeQuery::EffectiveTypeQuery(Checker *checker)
    : checker_(checker), storage_(*checker->Types().runtimeTypes_->impl_)
{
}

// A descriptor identifies the storage checked by the VM. The source view also
// specifies which operations are available on a value read from that storage.
Type *EffectiveTypeQuery::ReadValue(RuntimeTypeQuery &runtime, Type const *source, ValueUse use)
{
    QueryCacheScope publication;
    auto const &slot = runtime.Get(source);
    if (!publication.IsComplete() || slot.kind == Kind::INVALID) {
        return checker_->GlobalTypeError();
    }
    if (source->IsTypeAliasType()) {
        return ReadValue(runtime, source->AsTypeAliasType()->GetTargetType(), use);
    }
    if (source->IsTypeParameter()) {
        return ReadValue(runtime, source->AsTypeParameter()->GetConstraintType(), use);
    }
    if (source->IsWildcardType()) {
        return ReadValue(runtime, source->AsWildcardType()->GetUnderlying(), use);
    }
    if (source->IsDifferenceType()) {
        auto *difference = source->AsDifferenceType();
        auto *value = ReadValue(runtime, difference->Minuend(), use);
        // The language erases NonNullable<T> to E(T) minus null. A checkcast
        // on the underlying slot does not perform that additional null test.
        return use == ValueUse::ERASURE &&
                       checker_->Relation()->IsSubtypeOf(checker_->GlobalNullType(), difference->Subtrahend())
                   ? checker_->RemoveNullType(value)
                   : value;
    }
    if (source->IsUnionType()) {
        std::vector<Type *> members;
        for (auto *member : source->AsUnionType()->ConstituentTypes()) {
            members.push_back(ReadValue(runtime, member, use));
        }
        return CreateUnionType(checker_, std::move(members));
    }
    if (source->IsReadonlyType()) {
        auto *value = ReadValue(runtime, source->AsReadonlyType()->GetUnderlying(), use);
        return use == ValueUse::RUNTIME_CHECK ? checker_->GetReadonlyType(value) : value;
    }
    if (source->IsArrayType()) {
        auto *array = source->AsArrayType();
        auto *element = const_cast<Type *>(array->ElementType());
        // ValueArray stores its element unboxed. Preserve the checker phase's
        // representation of that element. Only reference slots admit undefined.
        if (!array->IsValueArray()) {
            element = runtime.HasLayoutCycle(element, nullptr)
                          ? ReadSlot(runtime.GetArrayElement(source), SlotUse::ERASED_VALUE)
                          : ReadValue(runtime, element, use);
        }
        auto *value = checker_->CreateArrayType(element, array->IsValueArray(),
                                                use == ValueUse::RUNTIME_CHECK && source->HasTypeFlag(TypeFlag::READONLY));
        return CreateUnionType(checker_, {value, checker_->GlobalUndefinedType()});
    }
    if (use == ValueUse::RUNTIME_CHECK && source->IsObjectType()) {
        auto *projection = source->AsObjectType()->GetUtilityProjection();
        if (projection != nullptr && projection->removeNullish) {
            // LEGACY: a Required<C> literal has C's VM class. A class test sees
            // both ordinary and required instances and cannot establish either
            // set of field write permissions. Object is a common source bound.
            return CreateUnionType(checker_, {checker_->GlobalObjectType(), checker_->GlobalUndefinedType()});
        }
    }
    if (use == ValueUse::RUNTIME_CHECK && source->IsArrowType()) {
        // A FunctionN test checks a named invocation method. It cannot establish
        // the adapters required by structural arrow subtyping. Function is the
        // common source supertype of the tested interface and the arrow.
        return CreateUnionType(checker_, {checker_->GlobalBuiltinFunctionType(), checker_->GlobalUndefinedType()});
    }
    auto *value = ReadSlot(slot, SlotUse::ERASED_VALUE);
    return use == ValueUse::RUNTIME_CHECK && source->HasTypeFlag(TypeFlag::READONLY)
               ? checker_->GetReadonlyType(value)
               : value;
}

Type *EffectiveTypeQuery::GetErasedType(Type const *type)
{
    std::unique_lock<std::recursive_mutex> lock(storage_.mutex);
    QueryCacheScope publication;
    RuntimeTypeQuery runtime(checker_->Types());
    auto *result = ReadValue(runtime, type, ValueUse::ERASURE);
    return publication.IsComplete() ? result : checker_->GlobalTypeError();
}

Type *EffectiveTypeQuery::GetRuntimeHeaderType(Type const *type, RuntimeTypeUse use)
{
    std::unique_lock<std::recursive_mutex> lock(storage_.mutex);
    QueryCacheScope publication;
    ES2PANDA_ASSERT(use == RuntimeTypeUse::DECLARATION_PARAMETER || use == RuntimeTypeUse::DECLARATION_RETURN);
    RuntimeTypeQuery runtime(checker_->Types());
    auto const &slot = runtime.Get(type, use);
    auto annotation = [&](Type const *source, RuntimeType const &representation) -> Type * {
        auto *result = ReadSlot(representation, SlotUse::HEADER);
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
            return publication.IsComplete() ? checker_->CreateTupleType(std::move(elements), false)
                                            : checker_->GlobalTypeError();
        };
        return readTuple(readTuple, type->AsTupleType());
    }
    auto *result = annotation(type, slot);
    return publication.IsComplete() ? result : checker_->GlobalTypeError();
}

Type *EffectiveTypeQuery::ReadSlot(RuntimeType const &type, SlotUse use)
{
    // Generated headers handle undefined according to the declaration. An erased
    // value includes undefined at each reference position, including the element
    // of a fixed array. Primitive value-array storage has no undefined element.
    auto reference = [&](Type *value) {
        return use == SlotUse::ERASED_VALUE
                   ? CreateUnionType(checker_, {value, checker_->GlobalUndefinedType()})
                   : value;
    };
    switch (type.kind) {
        case Kind::INVALID:
            return checker_->GlobalTypeError();
        case Kind::ANY:
            return checker_->GlobalAnyType();
        case Kind::UNDEFINED:
            return checker_->GlobalUndefinedType();
        case Kind::NULL_TYPE:
            return reference(checker_->GlobalNullType());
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
            return reference(ReadNominal(type.nominal));
        case Kind::UNION: {
            std::vector<Type *> members;
            for (auto *member : type.members) {
                members.push_back(ReadSlot(*member, use));
            }
            return CreateUnionType(checker_, std::move(members));
        }
        case Kind::ARRAY: {
            ES2PANDA_ASSERT(type.members[0]->kind != Kind::PRIMITIVE ||
                            type.members[0]->primitive != TypeFlag::VOID);
            auto *element = ReadSlot(*type.members[0], use);
            if (element->IsTypeError()) {
                return element;
            }
            for (uint32_t rank = 0; rank < type.rank; ++rank) {
                ES2PANDA_ASSERT(!element->IsVoidType());
                element = reference(checker_->CreateArrayType(element, rank == 0 && type.members[0]->kind == Kind::PRIMITIVE));
            }
            return element;
        }
        default:
            ES2PANDA_UNREACHABLE();
    }
}

Type *EffectiveTypeQuery::ReadNominal(ObjectType const *type)
{
    QueryCacheScope publication;
    auto *base = type->GetOriginalBaseType();
    if (!base->IsHeaderComplete()) {
        // Declaration construction may not have installed its binders yet.
        // Caching an apparently nongeneric carrier here would survive that
        // installation and silently retain the wrong erased application.
        QueryCacheScope::MarkIncomplete();
        return checker_->GlobalTypeError();
    }
    auto const &parameters = base->TypeArguments();
    if (parameters.empty()) {
        return base;
    }
    if (auto found = storage_.erasedApplications.find(base); found != storage_.erasedApplications.end()) {
        return found->second;
    }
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
    auto *result = base->Substitute(checker_->Relation(), &arguments);
    ResolveApplicationHeader(checker_, result);
    if (!publication.IsComplete()) {
        return checker_->GlobalTypeError();
    }
    storage_.erasedApplications.emplace(base, result);
    return result;
}

InstanceofCheck GetInstanceofCheck(Checker const *checker, Type const *target)
{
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
    auto *relation = checker->Relation();
    if (target->IsVoidType() || relation->IsIdenticalTo(target, checker->GlobalAnyType())) {
        return {target, nullptr, CastKind::NO_CHECK, false};
    }
    if (relation->IsIdenticalTo(target, checker->GlobalUndefinedType())) {
        return {target, checker->GlobalNeverType(), CastKind::CHECK_CAST, false};
    }
    if (relation->IsSubtypeOf(target, checker->GlobalNeverType())) {
        return {target, target, CastKind::THROW_ON_SUCCESS, true};
    }
    bool rejectsUndefined = !relation->IsDisjointFromUndefined(source) && relation->IsDisjointFromUndefined(target);
    return {target, target, CastKind::CHECK_CAST, rejectsUndefined};
}

Type *EffectiveTypeQuery::GetInstanceofUpperBound(Type *type)
{
    checker_->Types().CheckType(type);
    std::unique_lock<std::recursive_mutex> lock(storage_.mutex);
    QueryCacheScope publication;
    auto check = GetInstanceofCheck(checker_, type);
    if (!publication.IsComplete()) {
        return checker_->GlobalTypeError();
    }
    if (check.carrier == nullptr) {
        auto *null = check.acceptsNull ? checker_->GlobalNullType() : checker_->GlobalNeverType();
        return check.acceptsUndefined ? CreateUnionType(checker_, {null, checker_->GlobalUndefinedType()}) : null;
    }
    RuntimeTypeQuery runtime(checker_->Types());
    auto *value = ReadValue(runtime, type, ValueUse::RUNTIME_CHECK);
    if (!publication.IsComplete() || value->IsTypeError())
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
    RuntimeTypeQuery runtime(checker_->Types());
    // checkcast Any has no null guard. The optional nonnull instruction guards
    // undefined; it must not be credited with a source null-exclusion fact.
    auto *value = ReadValue(runtime, check.carrier, ValueUse::RUNTIME_CHECK);
    if (!publication.IsComplete() || value->IsTypeError())
        return checker_->GlobalTypeError();
    return check.rejectsUndefined ? checker_->RemoveUndefinedType(value)
                                  : CreateUnionType(checker_, {value, checker_->GlobalUndefinedType()});
}

}  // namespace ark::es2panda::checker
