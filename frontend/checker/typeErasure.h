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

#ifndef ES2PANDA_CHECKER_TYPE_ERASURE_H
#define ES2PANDA_CHECKER_TYPE_ERASURE_H

#include "checker/types/typeFlag.h"
#include "util/ustring.h"

#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace ark::es2panda::checker {
class Checker;
class EffectiveTypeQuery;
class GlobalTypeContext;
class Type;
class ArrayType;
class ObjectType;
class UnionType;
class IntersectionType;

// Immutable, compilation-owned representation. Arrays carry one base view and
// their actual emitted dimensions; unions contain canonical representation views.
// These are not source types and must never establish source generic variance.
struct RuntimeType final {
    enum class Kind { INVALID, PRIMITIVE, NOMINAL, ARRAY, UNION, ANY, UNDEFINED, NULL_TYPE, NON_RETURNING };
    // UNDEFINED is the N reference carrier, also used for an uninhabited
    // source value slot. It does not prove source emptiness or non-returning
    // execution. Such proofs belong to the source type relation.
    // NON_RETURNING is available only from a return-use projection and denotes
    // the declaration's novalue convention, not a value descriptor.
    Kind kind;
    TypeFlag primitive {TypeFlag::NONE};
    ObjectType const *nominal {nullptr};
    uint32_t rank {0};
    std::vector<RuntimeType const *> members {};
    // LEGACY assembly spelling, also used by emission dependency tables.
    // Source imports can retain '/' where binary imports use '.'. Persistent
    // artifact identities must use CanonicalRuntimeTypeName instead.
    util::StringView name {};
    bool operator==(RuntimeType const &other) const;
};

// Stable artifact spelling of an already computed runtime projection. This
// canonicalizes namespace separators and aggregate ordering; it is not a source
// type identity or a new type computer. Assembly dependency keys retain name.
std::string CanonicalRuntimeTypeName(RuntimeType const &type);

struct RuntimeArrayConstructor final {
    RuntimeType const *type;
    uint32_t dimensions;
    util::StringView name;
};

// RETURN describes a lowered header. DECLARATION_* project an original source
// header before primitive lowering, without unboxing erased type-parameter bounds.
enum class RuntimeTypeUse { VALUE, RETURN, DECLARATION_PARAMETER, DECLARATION_RETURN };

class RuntimeTypeStorage final {
public:
    explicit RuntimeTypeStorage(GlobalTypeContext const &types);
    ~RuntimeTypeStorage();
    NO_COPY_SEMANTIC(RuntimeTypeStorage);
    NO_MOVE_SEMANTIC(RuntimeTypeStorage);

private:
    friend class RuntimeTypeQuery;
    friend class EffectiveTypeQuery;
    class Impl;
    std::unique_ptr<Impl> impl_;
};

// Borrows shared storage, never a producing checker or an active inference scope.
// All returned references and strings remain valid until compilation destruction.
class RuntimeTypeQuery final {
public:
    explicit RuntimeTypeQuery(GlobalTypeContext const &types);
    static bool IsNullClass(ObjectType const *type);
    RuntimeType const &Get(Type const *type, RuntimeTypeUse use = RuntimeTypeUse::VALUE);
    RuntimeType const &GetForEmission(Type const *type, RuntimeTypeUse use = RuntimeTypeUse::VALUE);
    RuntimeType const &GetArrayElement(Type const *array);
    bool HasKnownArrayClass(ArrayType const *array) const;
    RuntimeArrayConstructor const &GetArrayConstructor(Type const *type, uint32_t dimensions);
    RuntimeArrayConstructor const &GetArrayConstructorForEmission(Type const *type, uint32_t dimensions);
    // Enumeration requires the code-generation join barrier; emission may register
    // entries concurrently before that barrier. Values themselves are immutable.
    std::vector<RuntimeType const *> const &Records() const;
    std::vector<RuntimeArrayConstructor const *> const &ArrayConstructors() const;
    void Invalidate();

private:
    friend class TypeRelation;
    friend class EffectiveTypeQuery;
    std::unique_lock<std::recursive_mutex> Lock() const;
    RuntimeType const &ReadForUse(Type const *type, RuntimeTypeUse use);
    void Register(RuntimeType const &type);
    Type const *UnboxedType(Type const *type) const;
    RuntimeType const &Read(Type const *type);
    Type const *IntersectionCarrier(IntersectionType const *type);
    RuntimeType const &ReadUnion(UnionType const *type);
    RuntimeType const &ReadArrayElement(Type const *type);
    bool HasLayoutCycle(Type const *type, Type const *reference);
    RuntimeType const &ReferenceUpperBound(Type const *type);
    RuntimeType const &Union(std::vector<RuntimeType const *> members);
    RuntimeType const &Intern(RuntimeType value, std::string const &name);
    RuntimeType const &Atom(RuntimeType::Kind kind);
    RuntimeType const &Array(RuntimeType const &element, uint32_t rank);
    GlobalTypeContext const &types_;
    RuntimeTypeStorage::Impl &storage_;
    std::vector<Type const *> active_ {};
    bool provisional_ {false};
};

// LEGACY carrier/lookup upper-bound walker. It is not the source Awaited
// computer and must not establish subtype, identity or exclusion proofs. In
// particular it widens qualified inputs and discards input nullish subtraction
// before exposing Promise payloads; recursively computed source utilities and
// compound payloads still need a complete operation-specific projection.
// A null leaf denotes unfinished construction. Relation source proofs use their
// own factored projection obligations in the Boolean source proof engine.
void VisitAwaitedConstituents(GlobalTypeContext const &types, Type const *type,
                             std::function<void(Type const *)> const &visitor);

struct InstanceofCheck final {
    Type const *target;
    // A null carrier checks only null and undefined. An Any carrier accepts
    // all other reference values.
    RuntimeType const *carrier;
    bool acceptsNull;
    bool acceptsUndefined;
};

struct ReferenceCastCheck final {
    enum class Kind { NO_CHECK, CHECK_CAST, THROW_ON_SUCCESS };
    Type const *target;
    Type const *carrier;
    Kind kind;
    bool rejectsUndefined;
    // Only large arrows need a value check in addition to the VM descriptor.
    std::vector<size_t> functionArities {};
    std::vector<Type const *> alternatives {};
};

InstanceofCheck GetInstanceofCheck(Checker const *checker, Type const *target);
ReferenceCastCheck GetReferenceCastCheck(Checker const *checker, Type const *source, Type const *target);

// Source upper bounds on the values that pass the emitted checks.
class EffectiveTypeQuery final {
public:
    explicit EffectiveTypeQuery(Checker *checker);
    // Effective source type of a value, including undefined in reference slots.
    Type *GetErasedType(Type const *type);
    Type *GetInstanceofUpperBound(Type *type);
    Type *GetCastUpperBound(Type const *source, Type *target);
    // Carrier annotations for generated declarations only. They describe VM
    // slots, not source permissions or the type established by a cast/test.
    Type *GetRuntimeHeaderType(Type const *type, RuntimeTypeUse use);

private:
    enum class ValueUse { ERASURE, RUNTIME_CHECK };
    Type *ReadValue(RuntimeTypeQuery &runtime, Type const *source, ValueUse use);
    Type *ReadNominal(ObjectType const *type);
    enum class SlotUse { HEADER, ERASED_VALUE };
    Type *ReadSlot(RuntimeType const &type, SlotUse use);
    Checker *const checker_;
    RuntimeTypeStorage::Impl &storage_;
};

}  // namespace ark::es2panda::checker
#endif
