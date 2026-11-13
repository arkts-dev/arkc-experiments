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
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "util/ustring.h"

namespace ark::es2panda::checker {
class Checker;
class Type;
class ObjectType;
class FunctionType;
class TupleType;
class ArrayType;
class Signature;

using ComputedAbstracts =
    std::unordered_map<ObjectType *, std::pair<std::vector<FunctionType *>, std::unordered_set<ObjectType *>>>;
using ObjectInstantiationMap = std::unordered_map<ObjectType *, std::unordered_map<std::string, ObjectType *>>;
template <typename T>
using TypeInstantiationCacheMap = std::unordered_map<std::string, T *>;
using GlobalArraySignatureMap = std::unordered_map<const ArrayType *, Signature *>;
using FunctionSignatureMap = std::unordered_map<FunctionType *, FunctionType *>;
using FunctionInterfaceMap = std::unordered_map<FunctionType *, ObjectType *>;
using FunctionalInterfaceMap = std::unordered_map<util::StringView, ObjectType *>;
using TypeMapping = std::unordered_map<Type const *, Type *>;

// Query storage for one input view. Existing checker query implementations are
// the producers; no cross-revision reuse or concurrent query execution is added.
// Keys, invalidation, and adoption from unchanged declarations remain explicit
// at those query sites. Relation-attempt and constraint worklists are not stored
// here, and cache ownership does not imply that mutable Type values are frozen.
class QuerySystem final {
public:
    QuerySystem() = default;
    NO_COPY_SEMANTIC(QuerySystem);
    NO_MOVE_SEMANTIC(QuerySystem);

private:
    friend class Checker;
    friend Type *CreateUnionType(Checker *, Span<Type *const>, bool);
    ObjectInstantiationMap objectInstantiationMap_;
    TypeInstantiationCacheMap<FunctionType> functionTypeInstantiationMap_;
    TypeInstantiationCacheMap<TupleType> tupleInstantiationCacheMap_;
    TypeInstantiationCacheMap<Type> unionInstantiationCacheMap_;
    FunctionSignatureMap invokeToArrowSignatures_;
    FunctionInterfaceMap arrowToFuncInterfaces_;
    GlobalArraySignatureMap globalArraySignatures_;
    std::unordered_set<util::StringView> unionAssemblerTypes_;
    ComputedAbstracts cachedComputedAbstracts_;
    std::unordered_map<Type *, Type *> constantBuiltinTypesCache_;
    FunctionalInterfaceMap functionalInterfaceCache_;
    TypeMapping apparentTypes_;
};
}  // namespace ark::es2panda::checker

#endif
