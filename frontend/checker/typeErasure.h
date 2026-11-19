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

#include <memory>
#include <mutex>
#include <sstream>
#include <vector>
#include "checker/types/typeFlag.h"
#include "util/ustring.h"

namespace ark::es2panda::checker {
class GlobalTypeContext;
class Type;
class ObjectType;
class UnionType;
class Signature;

// Immutable, compilation-owned representation. Arrays carry one base view and
// their actual emitted dimensions; unions contain canonical representation views.
// These are not source types and must never establish source generic variance.
struct RuntimeType final {
    enum class Kind { INVALID, PRIMITIVE, NOMINAL, ARRAY, UNION, ANY, NEVER, NULL_TYPE };
    Kind kind;
    TypeFlag primitive {TypeFlag::NONE};
    ObjectType const *nominal {nullptr};
    uint32_t rank {0};
    std::vector<RuntimeType const *> members {};
    util::StringView name {};
    bool operator==(RuntimeType const &other) const;
};

struct RuntimeArrayConstructor final {
    RuntimeType const *type;
    uint32_t dimensions;
    util::StringView name;
};

// RETURN describes a lowered header. DECLARATION_* project an original source
// header before primitive lowering, without unboxing erased type-parameter bounds.
enum class RuntimeTypeUse { VALUE, RETURN, DECLARATION_PARAMETER, DECLARATION_RETURN, ANNOTATION };

class RuntimeTypeStorage final {
public:
    explicit RuntimeTypeStorage(GlobalTypeContext const &types);
    ~RuntimeTypeStorage();
    NO_COPY_SEMANTIC(RuntimeTypeStorage);
    NO_MOVE_SEMANTIC(RuntimeTypeStorage);

private:
    friend class RuntimeTypeQuery;
    class Impl;
    std::unique_ptr<Impl> impl_;
};

// Borrows shared storage, never a producing checker or an active inference scope.
// All returned references and strings remain valid until compilation destruction.
class RuntimeTypeQuery final {
public:
    explicit RuntimeTypeQuery(GlobalTypeContext const &types);
    RuntimeType const &Get(Type const *type, RuntimeTypeUse use = RuntimeTypeUse::VALUE);
    RuntimeType const &GetArrayElement(Type const *array);
    void PrintSignature(Signature const *signature, std::stringstream &ss);
    RuntimeArrayConstructor const &GetArrayConstructor(Type const *type, uint32_t dimensions);
    // Enumeration requires the code-generation join barrier; Get may publish
    // entries concurrently before that barrier. Values themselves are immutable.
    std::vector<RuntimeType const *> const &Records() const;
    std::vector<RuntimeArrayConstructor const *> const &ArrayConstructors() const;
    void Invalidate();

private:
    friend class TypeRelation;
    std::unique_lock<std::recursive_mutex> Lock() const;
    Type const *UnboxedType(Type const *type) const;
    RuntimeType const &Read(Type const *type);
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

}  // namespace ark::es2panda::checker
#endif
