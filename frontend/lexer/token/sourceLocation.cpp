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

#include <algorithm>

namespace ark::es2panda::lexer {
LineIndex::LineIndex(const util::StringView &source) noexcept
{
    auto iter = util::StringView::Iterator(source);
    lines_.push_back({0, 0});
    while (iter.HasNext()) {
        auto const start = iter.Index();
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
                lines_.push_back({iter.Index(), runs_.size()});
                break;
            default: {
                auto const width = iter.Index() - start;
                if (lines_.back().firstRun == runs_.size() || runs_.back().width != width) {
                    runs_.push_back({width, 1});
                } else {
                    ++runs_.back().count;
                }
            }
        }
    }
}

SourceLocation LineIndex::GetLocation(SourcePosition pos) const noexcept
{
    // Generated positions can extend beyond the indexed source.
    if (pos.line > lines_.size()) {
        return SourceLocation(pos.line + 1U, 1U, pos.Program());
    }
    auto const line = std::min(pos.line, lines_.size() - 1U);
    auto const &entry = lines_[line];
    auto const end = line + 1U == lines_.size() ? runs_.size() : lines_[line + 1U].firstRun;
    size_t bytes = pos.index > entry.start ? pos.index - entry.start : 0U;
    size_t column = 1U;
    for (size_t i = entry.firstRun; i < end; ++i) {
        auto const &run = runs_[i];
        auto const length = run.width * run.count;
        if (bytes < length) {
            column += bytes / run.width;
            break;
        }
        bytes -= length;
        column += run.count;
    }
    return SourceLocation(line + 1U, column, pos.Program());
}

size_t LineIndex::LineNumber(size_t offset) const noexcept
{
    auto const next = std::upper_bound(lines_.begin(), lines_.end(), offset,
                                       [](size_t index, const Line &line) { return index < line.start; });
    return static_cast<size_t>(next - lines_.begin());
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
