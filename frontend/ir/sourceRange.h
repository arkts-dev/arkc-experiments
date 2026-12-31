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

// AST ranges name one program. Store the start and two small deltas inline.
// Unusual positions (including unfinished ranges) use exact, immutable coordinates.
class AstSourceRange final {
public:
    AstSourceRange() noexcept : length_(0), lines_(0) {}

    const parser::Program *Program() const noexcept
    {
        return program_;
    }

    void SetProgram(const parser::Program *program) noexcept
    {
        program_ = program;
    }

    lexer::SourcePosition GetStart() const noexcept
    {
        if (UNLIKELY(line_ == WIDE)) {
            return lexer::SourcePosition {offset_.wide->startIndex, offset_.wide->startLine, program_};
        }
        return lexer::SourcePosition {offset_.index, line_, program_};
    }

    lexer::SourcePosition GetEnd() const noexcept
    {
        if (UNLIKELY(line_ == WIDE)) {
            return lexer::SourcePosition {offset_.wide->endIndex, offset_.wide->endLine, program_};
        }
        return lexer::SourcePosition {static_cast<size_t>(offset_.index) + length_, static_cast<size_t>(line_) + lines_,
                                      program_};
    }

    lexer::SourceRange GetRange() const noexcept
    {
        return {GetStart(), GetEnd()};
    }

    void SetStart(lexer::SourcePosition const &start) noexcept
    {
        Set(start, GetEnd(), start.Program());
    }

    void SetEnd(lexer::SourcePosition const &end) noexcept
    {
        Set(GetStart(), end, end.Program());
    }

    void SetRange(lexer::SourceRange const &range) noexcept
    {
        Set(range.start, range.end, range.end.Program());
    }

private:
    struct Coordinates {
        size_t startIndex;
        size_t startLine;
        size_t endIndex;
        size_t endLine;
    };

    static constexpr uint16_t WIDE = std::numeric_limits<uint16_t>::max();
    static constexpr unsigned LENGTH_BITS = 11;
    static constexpr unsigned LINE_BITS = 5;

    void Set(lexer::SourcePosition const &start, lexer::SourcePosition const &end,
             parser::Program const *program) noexcept
    {
        program_ = program;
        auto length = end.index - start.index;
        auto lines = end.line - start.line;
        if (LIKELY(start.index <= std::numeric_limits<uint32_t>::max() && start.line < WIDE &&
                   length < (1U << LENGTH_BITS) && lines < (1U << LINE_BITS))) {
            offset_ = Offset(static_cast<uint32_t>(start.index));
            line_ = static_cast<uint16_t>(start.line);
            length_ = length;
            lines_ = lines;
            return;
        }
        SetWide(start, end);
    }

    void SetWide(lexer::SourcePosition const &start, lexer::SourcePosition const &end) noexcept;

    union Offset {
        explicit Offset(uint32_t value) : index(value) {}
        explicit Offset(Coordinates const *value) : wide(value) {}
        uint32_t index;
        EPtr<Coordinates const> wide;
    };

    EPtr<parser::Program const> program_ {};
    Offset offset_ {0U};
    uint16_t line_ {};
    uint16_t length_ : LENGTH_BITS;
    uint16_t lines_ : LINE_BITS;
};

}  // namespace ark::es2panda::ir

#endif  // ES2PANDA_IR_SOURCE_RANGE_H
