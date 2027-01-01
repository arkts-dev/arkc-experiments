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

#ifndef ES2PANDA_LEXER_TOKEN_SOURCE_LOCATION_H
#define ES2PANDA_LEXER_TOKEN_SOURCE_LOCATION_H

#include "libarkbase/macros.h"
#include <cstddef>
#include <cstdint>
#include <iosfwd>
#include <limits>
#include <vector>

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::util {
class StringView;
struct MemoryUsage;
}  // namespace ark::es2panda::util

namespace ark::es2panda::lexer {

class LineIndex;
class SourceLocation;
class SourcePosition final {
public:
    explicit SourcePosition() noexcept = default;
    explicit SourcePosition(const parser::Program *prog) noexcept : program_(prog) {}
    explicit SourcePosition(size_t i, size_t l, const parser::Program *prog) noexcept
        : index(i), line_(l), program_(prog)
    {
    }

    static SourcePosition AtOffset(size_t offset, const parser::Program *program) noexcept
    {
        SourcePosition pos(program);
        pos.index = offset;
        return pos;
    }

    bool HasExplicitLine() const noexcept
    {
        return line_ != FROM_OFFSET;
    }

    size_t Line(const LineIndex *lines = nullptr) const noexcept;

    DEFAULT_COPY_SEMANTIC(SourcePosition);
    DEFAULT_MOVE_SEMANTIC(SourcePosition);
    ~SourcePosition() = default;
    SourceLocation ToLocation() const;
    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    size_t index {};
    // NOLINTEND(misc-non-private-member-variables-in-classes)

    const parser::Program *Program() const;
    void SetProgram(const parser::Program *program);

    bool operator!=(const SourcePosition &other) const
    {
        return index != other.index || program_ != other.program_ || (line_ != other.line_ && Line() != other.Line());
    }

private:
    static constexpr size_t FROM_OFFSET = std::numeric_limits<size_t>::max();
    size_t line_ {FROM_OFFSET};
    const parser::Program *program_ {};
};

class SourceRange final {
public:
    explicit SourceRange() noexcept = default;
    SourceRange(SourcePosition s, SourcePosition e) noexcept : start(s), end(e) {}
    DEFAULT_COPY_SEMANTIC(SourceRange);
    DEFAULT_MOVE_SEMANTIC(SourceRange);
    ~SourceRange() = default;

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    SourcePosition start {};
    SourcePosition end {};
    // NOLINTEND(misc-non-private-member-variables-in-classes)

    bool operator!=(const SourceRange &other) const
    {
        return start != other.start || end != other.end;
    }

    void SetProgram(const parser::Program *program);
};

// Addresses are unique for the lifetime of the AST arena. The first page is
// reserved for missing locations. Each source includes an address for EOF.
class SourceMap final {
public:
    uint32_t Register(const parser::Program *program, size_t size);
    uint32_t SaveRange(const SourceRange &range);
    void DumpMemoryUsage(std::ostream &out) const;

    SourcePosition Position(uint32_t address) const noexcept
    {
        const auto &page = pages_[address / PAGE_BYTES];
        return SourcePosition::AtOffset(address - page.base, page.program);
    }

    const SourceRange &SavedRange(uint32_t index) const noexcept
    {
        return ranges_[index];
    }

private:
    static constexpr uint32_t PAGE_BYTES = 4096;
    struct Page {
        const parser::Program *program;
        uint32_t base;
    };
    std::vector<Page> pages_ {{nullptr, 0}};
    std::vector<SourceRange> ranges_;
};

class SourceLocation final {
public:
    explicit SourceLocation() noexcept = default;
    explicit SourceLocation(size_t l, size_t c, const parser::Program *prog) noexcept : line(l), col(c), program_(prog)
    {
    }
    DEFAULT_COPY_SEMANTIC(SourceLocation);
    DEFAULT_MOVE_SEMANTIC(SourceLocation);
    ~SourceLocation() = default;

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    size_t line {};
    size_t col {};
    // NOLINTEND(misc-non-private-member-variables-in-classes)

    const parser::Program *Program() const;

private:
    const parser::Program *program_ {};
};

class LineIndex final {
public:
    explicit LineIndex(const util::StringView &source) noexcept;
    NO_COPY_SEMANTIC(LineIndex);
    NO_MOVE_SEMANTIC(LineIndex);
    ~LineIndex() = default;

    SourceLocation GetLocation(SourcePosition pos) const noexcept;
    size_t LineNumber(size_t offset) const noexcept;
    void AddMemoryUsage(util::MemoryUsage &usage) const;

private:
    // ASCII columns follow byte offsets directly. Only multibyte runs need adjustment.
    struct Run {
        size_t start;
        size_t width;
        size_t count;
    };

    size_t end_ {};
    std::vector<size_t> lines_;
    std::vector<Run> runs_;
};
}  // namespace ark::es2panda::lexer

#endif
