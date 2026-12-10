/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#ifndef PANDA_RUNTIME_CORETYPES_TREE_STRING_H_
#define PANDA_RUNTIME_CORETYPES_TREE_STRING_H_

#include "runtime/include/coretypes/string.h"

namespace ark::coretypes {
class TreeString : public String {
public:
    static TreeString *Cast(String *str)
    {
        ASSERT(str->IsTreeString());
        return static_cast<TreeString *>(str);
    }

    static const TreeString *ConstCast(const String *str)
    {
        ASSERT(str->IsTreeString());
        return static_cast<const TreeString *>(str);
    }
    static constexpr uint32_t MIN_TREE_STRING_LENGTH = 13;
    static constexpr size_t LEFT_OFFSET = String::SIZE;
    static constexpr size_t RIGHT_OFFSET = LEFT_OFFSET + sizeof(ObjectPointerType);
    static constexpr size_t SIZE = RIGHT_OFFSET + sizeof(ObjectPointerType);
    static constexpr uint32_t REF_FIELDS_COUNT = 2;

    PANDA_PUBLIC_API String *GetLeftSubString() const;
    PANDA_PUBLIC_API String *GetRightSubString() const;
    PANDA_PUBLIC_API void SetLeftSubString(ManagedThread *thread, String *str);
    PANDA_PUBLIC_API void SetRightSubString(ManagedThread *thread, String *str);
    PANDA_PUBLIC_API bool IsFlat() const;

    static constexpr size_t GetLeftOffset()
    {
        return MEMBER_OFFSET(TreeString, left_);
    }
    static constexpr size_t GetRightOffset()
    {
        return MEMBER_OFFSET(TreeString, right_);
    }

private:
    FIELD_UNUSED ObjectPointerType left_;
    FIELD_UNUSED ObjectPointerType right_;
};
static_assert(TreeString::GetLeftOffset() == TreeString::LEFT_OFFSET);
static_assert(TreeString::GetRightOffset() == TreeString::RIGHT_OFFSET);
static_assert(sizeof(TreeString) == TreeString::SIZE);
}  // namespace ark::coretypes

#endif  // PANDA_RUNTIME_CORETYPES_TREE_STRING_H_
