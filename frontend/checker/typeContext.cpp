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

#include "checker/typeContext.h"
#include "checker/typeErasure.h"
#include "checker/objectMembers.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"

#include <unordered_map>
#include <tuple>

namespace ark::es2panda::checker {
class GlobalTypeContext::TypeInterners final {
public:
    struct ArrayKeyHash final {
        size_t operator()(const std::tuple<Type *, bool, bool> &key) const
        {
            return std::hash<Type *> {}(std::get<0>(key)) ^ (std::hash<bool> {}(std::get<1>(key)) << 1ULL) ^
                   (std::hash<bool> {}(std::get<2>(key)) << 2ULL);
        }
    };
    std::unordered_map<std::tuple<Type *, bool, bool>, ArrayType *, ArrayKeyHash> arrays;
};

GlobalTypeContext::GlobalTypeContext(ArenaAllocator *allocator)
    : allocator_(allocator),
      globalTypes_(allocator->New<GlobalTypesHolder>(*this)),
      interners_(std::make_unique<TypeInterners>()),
      runtimeTypes_(std::make_unique<RuntimeTypeStorage>(*this)),
      objectMembers_(std::make_unique<ObjectMemberStorage>(allocator))
{
}

GlobalTypeContext::~GlobalTypeContext() = default;

void GlobalTypeContext::CheckDomain(const GlobalTypeContext &types) const
{
    if (&types != this) {
        LOG(FATAL, ES2PANDA) << "Types belong to different storage domains";
    }
}

void GlobalTypeContext::CheckType(const Type *type) const
{
    if (type != nullptr) {
        CheckDomain(type->Domain());
    }
}

std::pair<ArrayType *, bool> GlobalTypeContext::InternArray(Type *element, bool isValueArray, bool readonly)
{
    CheckType(element);
    auto key = std::make_tuple(element, isValueArray, readonly);
    auto found = interners_->arrays.find(key);
    if (found != interners_->arrays.end()) {
        return {found->second, false};
    }
    auto *array = allocator_->New<ArrayType>(*this, element, isValueArray, readonly);
    ES2PANDA_ASSERT(array != nullptr);
    interners_->arrays.emplace(key, array);
    return {array, true};
}

ObjectType *GlobalTypeContext::FindObjectInstantiation(ObjectType *source, const std::string &key) const
{
    CheckType(source);
    auto found = queries_.objectInstantiationMap_.find(source);
    if (found == queries_.objectInstantiationMap_.end()) {
        return nullptr;
    }
    auto instance = found->second.find(key);
    return instance == found->second.end() ? nullptr : instance->second;
}

void GlobalTypeContext::CacheObjectInstantiation(ObjectType *source, const std::string &key, ObjectType *value)
{
    CheckType(source);
    CheckType(value);
    queries_.objectInstantiationMap_[source].emplace(key, value);
}

void GlobalTypeContext::ClearArrayInterning()
{
    interners_->arrays.clear();
}
}  // namespace ark::es2panda::checker
