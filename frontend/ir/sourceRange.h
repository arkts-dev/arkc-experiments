/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_SOURCE_RANGE_H
#define ES2PANDA_IR_SOURCE_RANGE_H

#include "lexer/token/sourceLocation.h"
#include "util/eheap.h"

#include <cstdint>
#include <limits>

namespace ark::es2panda::ir {

// AstNode stores the length in its flags word. The offset
// names a source byte or, for WIDE, an immutable pair of exact positions.
class AstSourceRange final {
public:
    explicit AstSourceRange(const lexer::SourceRange &range) noexcept;
    AstSourceRange(uint32_t offset, uint16_t length) noexcept : offset_(offset), length_(length) {}

    uint32_t Offset() const noexcept
    {
        return offset_;
    }

    uint16_t Length() const noexcept
    {
        return length_;
    }

    lexer::SourcePosition GetStart() const noexcept
    {
        const auto &map = EHeap::Sources();
        return UNLIKELY(length_ == WIDE) ? map.SavedRange(offset_).start : map.Position(offset_);
    }

    lexer::SourcePosition GetEnd() const noexcept
    {
        const auto &map = EHeap::Sources();
        return UNLIKELY(length_ == WIDE) ? map.SavedRange(offset_).end : map.Position(offset_ + length_);
    }

    lexer::SourceRange GetRange() const noexcept
    {
        const auto &map = EHeap::Sources();
        if (UNLIKELY(length_ == WIDE)) {
            return map.SavedRange(offset_);
        }
        auto start = map.Position(offset_);
        return {start, lexer::SourcePosition::AtOffset(start.index + length_, start.Program())};
    }

private:
    static constexpr uint16_t WIDE = std::numeric_limits<uint16_t>::max();
    uint32_t offset_ {};
    uint16_t length_ {};
};

}  // namespace ark::es2panda::ir

#endif  // ES2PANDA_IR_SOURCE_RANGE_H
