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
#include "checker/types/globalTypesHolder.h"
#include "checker/types/ets/arrayType.h"

#include <unordered_map>

namespace ark::es2panda::checker {
class GlobalTypeContext::TypeInterners final {
public:
    struct ArrayKeyHash final {
        size_t operator()(const std::pair<Type *, bool> &key) const
        {
            return std::hash<Type *> {}(key.first) ^ (std::hash<bool> {}(key.second) << 1ULL);
        }
    };
    std::unordered_map<std::pair<Type *, bool>, ArrayType *, ArrayKeyHash> arrays;
};

GlobalTypeContext::GlobalTypeContext(ArenaAllocator *allocator)
    : allocator_(allocator),
      globalTypes_(allocator->New<GlobalTypesHolder>(allocator)),
      interners_(std::make_unique<TypeInterners>())
{
}

GlobalTypeContext::~GlobalTypeContext() = default;

void GlobalTypeContext::ResetGlobalTypes()
{
    globalTypes_ = allocator_->New<GlobalTypesHolder>(allocator_);
}

std::pair<ArrayType *, bool> GlobalTypeContext::InternArray(Type *element, bool isValueArray, Type *assemblyElement)
{
    auto key = std::make_pair(element, isValueArray);
    auto found = interners_->arrays.find(key);
    if (found != interners_->arrays.end()) {
        return {found->second, false};
    }
    auto *array = allocator_->New<ArrayType>(element, isValueArray, assemblyElement);
    ES2PANDA_ASSERT(array != nullptr);
    interners_->arrays.emplace(key, array);
    return {array, true};
}

void GlobalTypeContext::ClearArrayInterning()
{
    interners_->arrays.clear();
}
}  // namespace ark::es2panda::checker
