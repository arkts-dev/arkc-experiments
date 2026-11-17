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
#include "checker/typeErasure.h"
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "util/ustring.h"

namespace ark::es2panda::ir {
class ScriptFunction;
}

namespace ark::es2panda::checker {
class Checker;
class Type;
class ObjectType;
class FunctionType;
class TupleType;
class ArrayType;
class UnionType;
class Signature;

using ComputedAbstracts =
    std::unordered_map<ObjectType *, std::pair<std::vector<FunctionType *>, std::unordered_set<ObjectType *>>>;
using ObjectInstantiationMap = std::unordered_map<ObjectType *, std::unordered_map<std::string, ObjectType *>>;
template <typename T>
using TypeInstantiationCacheMap = std::unordered_map<std::string, T *>;
using GlobalArraySignatureMap = std::unordered_map<const ArrayType *, Signature *>;
using FunctionSignatureMap = std::unordered_map<FunctionType *, FunctionType *>;
using FunctionInterfaceMap = std::unordered_map<FunctionType *, ObjectType *>;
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
    friend FunctionType *MethodToArrow(Checker *, FunctionType *);
    friend ObjectType *ArrowToFunctionalInterface(Checker *, FunctionType *);
    friend Type *CreateUnionType(Checker *, Span<Type *const>, bool);
    ObjectInstantiationMap objectInstantiationMap_;
    TypeInstantiationCacheMap<TupleType> tupleInstantiationCacheMap_;
    TypeInstantiationCacheMap<Type> unionInstantiationCacheMap_;
    FunctionSignatureMap invokeToArrowSignatures_;
    FunctionInterfaceMap arrowToFuncInterfaces_;
    GlobalArraySignatureMap globalArraySignatures_;
    std::unordered_set<util::StringView> unionAssemblerTypes_;
    std::unordered_map<UnionType const *, RuntimeType> runtimeUnionTypes_;
    ComputedAbstracts cachedComputedAbstracts_;
    std::unordered_map<Type *, Type *> constantBuiltinTypesCache_;
    TypeMapping apparentTypes_;
    std::unordered_map<ir::ScriptFunction const *, std::vector<ir::ScriptFunction const *>> overrides_;
};
}  // namespace ark::es2panda::checker

#endif
