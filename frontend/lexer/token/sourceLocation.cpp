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

#include "sourceLocation.h"

#include "lexer/token/letters.h"
#include "parser/program/program.h"
#include "util/memoryUsage.h"

#include <algorithm>

namespace ark::es2panda::lexer {
uint32_t SourceMap::Register(const parser::Program *program, size_t size)
{
    constexpr size_t MAX_PAGES = std::numeric_limits<uint32_t>::max() / PAGE_BYTES + 1U;
    auto count = size / PAGE_BYTES + 1U;
    if (count > MAX_PAGES - pages_.size()) {
        return 0;  // This file uses exact, out-of-line ranges.
    }
    auto base = static_cast<uint32_t>(pages_.size() * PAGE_BYTES);
    pages_.insert(pages_.end(), count, Page {program, base});
    return base;
}

uint32_t SourceMap::SaveRange(const SourceRange &range)
{
    if (ranges_.size() > std::numeric_limits<uint32_t>::max()) {
        std::terminate();
    }
    ranges_.push_back(range);
    return static_cast<uint32_t>(ranges_.size() - 1U);
}

void SourceMap::DumpMemoryUsage(std::ostream &out) const
{
    util::MemoryUsage pages;
    pages.AddElements(pages_);
    pages.Print(out, "source.pages");
    util::MemoryUsage saved;
    saved.AddElements(ranges_);
    saved.Print(out, "source.saved_ranges");
}

void LineIndex::AddMemoryUsage(util::MemoryUsage &usage) const
{
    usage.AddElements(lines_);
    usage.AddElements(runs_);
}

LineIndex::LineIndex(const util::StringView &source) noexcept
{
    auto iter = util::StringView::Iterator(source);
    lines_.push_back(0);
    while (iter.HasNext()) {
        auto const start = iter.Index();
        const bool startsLine = start == lines_.back();
        switch (iter.Next()) {
            case util::StringView::Iterator::INVALID_CP:
                return;
            case LEX_CHAR_CR:
                if (iter.HasNext() && iter.Peek() == LEX_CHAR_LF) {
                    iter.Forward(1);
                }
                [[fallthrough]];
            case LEX_CHAR_LF:
            case LEX_CHAR_PS:
            case LEX_CHAR_LS:
                lines_.push_back(iter.Index());
                break;
            default:
                break;
        }
        end_ = iter.Index();
        const auto width = end_ - start;
        if (width <= 1U) {
            continue;
        }
        if (!startsLine && !runs_.empty() && runs_.back().width == width &&
            runs_.back().start + width * runs_.back().count == start) {
            ++runs_.back().count;
        } else {
            runs_.push_back({start, width, 1});
        }
    }
}

SourceLocation LineIndex::GetLocation(SourcePosition pos) const noexcept
{
    // Generated positions can extend beyond the indexed source.
    const auto sourceLine = pos.Line();
    if (sourceLine > lines_.size()) {
        return SourceLocation(sourceLine + 1U, 1U, pos.Program());
    }
    auto const line = std::min(sourceLine, lines_.size() - 1U);
    const auto start = lines_[line];
    const auto end = line + 1U == lines_.size() ? end_ : lines_[line + 1U] - 1U;
    const auto offset = std::clamp(pos.index, start, end);
    auto column = offset - start + 1U;
    auto run = std::lower_bound(runs_.begin(), runs_.end(), start,
                                [](const Run &r, size_t byte) { return r.start < byte; });
    for (; run != runs_.end() && run->start < offset; ++run) {
        const auto bytes = std::min(offset - run->start, run->width * run->count);
        column -= bytes - bytes / run->width;
    }
    return SourceLocation(line + 1U, column, pos.Program());
}

size_t LineIndex::LineNumber(size_t offset) const noexcept
{
    auto const next = std::upper_bound(lines_.begin(), lines_.end(), offset);
    return static_cast<size_t>(next - lines_.begin());
}

size_t SourcePosition::Line(const LineIndex *lines) const noexcept
{
    if (HasExplicitLine()) {
        return line_;
    }
    if (index == 0 || program_ == nullptr) {
        return 0;
    }
    return (lines == nullptr ? Program()->GetLineIndex() : *lines).LineNumber(index) - 1U;
}

SourceLocation SourcePosition::ToLocation() const
{
    return Program()->GetLineIndex().GetLocation(*this);
}

const parser::Program *SourcePosition::Program() const
{
    if (program_ != nullptr) {
        ES2PANDA_ASSERT(!program_->IsDied());
    }
    return program_;
}

const parser::Program *SourceLocation::Program() const
{
    if (program_ != nullptr) {
        ES2PANDA_ASSERT(!program_->IsDied());
    }
    return program_;
}

void SourcePosition::SetProgram(const parser::Program *program)
{
    program_ = program;
}

void SourceRange::SetProgram(const parser::Program *program)
{
    start.SetProgram(program);
    end.SetProgram(program);
}

}  // namespace ark::es2panda::lexer
