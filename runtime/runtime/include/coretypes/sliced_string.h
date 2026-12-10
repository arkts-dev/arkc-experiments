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

#ifndef PANDA_RUNTIME_CORETYPES_SLICED_STRING_H_
#define PANDA_RUNTIME_CORETYPES_SLICED_STRING_H_

#include "runtime/include/coretypes/string.h"

namespace ark::coretypes {
class SlicedString : public String {
public:
    static SlicedString *Cast(String *str)
    {
        ASSERT(str->IsSlicedString());
        return static_cast<SlicedString *>(str);
    }

    static const SlicedString *ConstCast(const String *str)
    {
        ASSERT(str->IsSlicedString());
        return static_cast<const SlicedString *>(str);
    }
    static constexpr uint32_t MIN_SLICED_STRING_LENGTH = 13;
    static constexpr size_t PARENT_OFFSET = String::SIZE;
    static constexpr size_t STARTINDEX_AND_FLAGS_OFFSET = PARENT_OFFSET + sizeof(ObjectPointerType);
    static constexpr size_t SIZE = STARTINDEX_AND_FLAGS_OFFSET + sizeof(uint32_t);
    static constexpr uint32_t REF_FIELDS_COUNT = 1;
    using HasBackingStoreBit = BitField<bool, 0>;
    using ReserveBit = HasBackingStoreBit::NextFlag;
    using StartIndexBits = ReserveBit::NextField<uint32_t, STRING_LENGTH_BITS_NUM>;
    static_assert(StartIndexBits::SIZE == LengthBits::SIZE);

    PANDA_PUBLIC_API String *GetParent() const;
    PANDA_PUBLIC_API void SetParent(String *str);
    uint32_t GetStartIndex() const
    {
        return StartIndexBits::Decode(startIndexAndFlags_);
    }
    void SetStartIndex(uint32_t startIndex)
    {
        ASSERT(startIndex <= MAX_STRING_LENGTH);
        startIndexAndFlags_ = StartIndexBits::Update(startIndexAndFlags_, startIndex);
    }
    static constexpr size_t GetParentOffset()
    {
        return MEMBER_OFFSET(SlicedString, parent_);
    }
    static constexpr size_t GetStartIndexOffset()
    {
        return MEMBER_OFFSET(SlicedString, startIndexAndFlags_);
    }

private:
    FIELD_UNUSED ObjectPointerType parent_;
    uint32_t startIndexAndFlags_;
};
static_assert(SlicedString::GetParentOffset() == SlicedString::PARENT_OFFSET);
static_assert(SlicedString::GetStartIndexOffset() == SlicedString::STARTINDEX_AND_FLAGS_OFFSET);
static_assert(sizeof(SlicedString) == AlignUp(SlicedString::SIZE, alignof(SlicedString)));
}  // namespace ark::coretypes

#endif  // PANDA_RUNTIME_CORETYPES_SLICED_STRING_H_
