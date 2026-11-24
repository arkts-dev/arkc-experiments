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

#ifndef ES2PANDA_CHECKER_QUERY_SYSTEM_H
#define ES2PANDA_CHECKER_QUERY_SYSTEM_H

#include "checker/typeCreation.h"
#include "libarkbase/utils/hash.h"
#include "util/ustring.h"

#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::ir {
class ScriptFunction;
}

namespace ark::es2panda::checker {
class Checker;
class Type;
class ObjectType;
class MethodType;
class ArrowType;
class TupleType;
class ArrayType;
class UnionType;
class Signature;
struct RuntimeArrayConstructor;

using ComputedAbstracts =
    std::unordered_map<ObjectType *, std::pair<std::vector<MethodType *>, std::unordered_set<ObjectType *>>>;
using ObjectInstantiationMap = std::unordered_map<ObjectType *, std::unordered_map<std::string, ObjectType *>>;
template <typename T>
using TypeInstantiationCacheMap = std::unordered_map<std::string, T *>;
using GlobalArraySignatureMap = std::unordered_map<RuntimeArrayConstructor const *, Signature const *>;
using ArrowInterfaceMap = std::unordered_map<ArrowType const *, ObjectType *>;
using TypeMapping = std::unordered_map<Type const *, Type *>;

// Compilation-owned semantic caches and backend registrations. Recheck clears
// semantic answers; backend registrations for unchanged lowered types survive.
// Dependency-tracked queries and concurrent publication are not implemented yet.
// Relation attempts and constraint worklists belong to checking execution.
class QuerySystem final {
public:
    QuerySystem() = default;
    NO_COPY_SEMANTIC(QuerySystem);
    NO_MOVE_SEMANTIC(QuerySystem);

private:
    friend class Checker;
    friend class RuntimeTypeQuery;
    friend class GlobalTypeContext;
    friend ObjectType *ArrowToFunctionalInterface(Checker *, ArrowType const *);
    friend Type *CreateIntersectionType(Checker *, Span<Type *const>);
    friend Type *CreateDifferenceType(Checker *, Type *, Type *);
    friend Type *CreateUnionType(Checker *, Span<Type *const>);
    ObjectInstantiationMap objectInstantiationMap_;
    TypeInstantiationCacheMap<TupleType> tupleInstantiationCacheMap_;
    struct UnionKeyHash {
        size_t operator()(std::vector<Type *> const &members) const
        {
            size_t hash = 0;
            for (auto *member : members) {
                hash = ark::MergeHashes(hash, std::hash<Type *> {}(member));
            }
            return hash;
        }
    };
    std::unordered_map<std::vector<Type *>, Type *, UnionKeyHash> unionInstantiationCacheMap_;
    std::unordered_map<std::vector<Type *>, Type *, UnionKeyHash> intersectionInstantiationCacheMap_;
    struct DifferenceKeyHash {
        size_t operator()(std::pair<Type *, Type *> const &key) const
        {
            return ark::MergeHashes(std::hash<Type *> {}(key.first), std::hash<Type *> {}(key.second));
        }
    };
    std::unordered_map<std::pair<Type *, Type *>, Type *, DifferenceKeyHash> differences_;
    ArrowInterfaceMap arrowToFuncInterfaces_;
    GlobalArraySignatureMap globalArraySignatures_;
    ComputedAbstracts cachedComputedAbstracts_;
    TypeMapping apparentTypes_;
    std::unordered_map<ir::ScriptFunction const *, std::vector<ir::ScriptFunction const *>> overrides_;
};
}  // namespace ark::es2panda::checker

#endif
