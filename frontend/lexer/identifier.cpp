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

#include "lexer/lexer.h"
#include "generated/keywords.h"
#include "unicode/uchar.h"

#include <array>

namespace ark::es2panda::lexer {
static constexpr bool IsAsciiIdentifierStart(char32_t cp)
{
    return (cp >= 'a' && cp <= 'z') || (cp >= 'A' && cp <= 'Z') || cp == '_' || cp == '$';
}

static constexpr auto ASCII_CONTINUE = [] {
    std::array<bool, LEX_ASCII_MAX_BITS> table {};
    for (char32_t cp = 0; cp < table.size(); ++cp) {
        table[cp] = IsAsciiIdentifierStart(cp) || (cp >= '0' && cp <= '9');
    }
    return table;
}();

bool Lexer::IsIdentifierStart(char32_t cp)
{
    if (cp < LEX_ASCII_MAX_BITS) {
        return IsAsciiIdentifierStart(cp);
    }

    auto uchar = static_cast<UChar32>(cp);
    return u_hasBinaryProperty(uchar, UCHAR_ID_START);
}

static bool IsIdentifierPart(char32_t cp)
{
    if (cp < LEX_ASCII_MAX_BITS) {
        return ASCII_CONTINUE[cp];
    }

    auto uchar = static_cast<UChar32>(cp);
    return (u_hasBinaryProperty(uchar, UCHAR_ID_CONTINUE) || cp == LEX_CHAR_ZWNJ || cp == LEX_CHAR_ZWJ);
}

void Lexer::ScanIdentifier(char32_t first, NextTokenFlags flags)
{
    if (!IsIdentifierStart(first)) {
        LogError(diagnostic::EXPECTED_IDENTIFIER);
    }

    auto &it = Iterator();
    auto &token = GetToken();
    util::UString decoded(Allocator());
    size_t start = token.Start().index;
    if ((token.flags_ & TokenFlags::HAS_ESCAPE) != 0) {
        decoded.Append(first);
        start = it.Index();
    }

    while (true) {
        auto cp = it.Peek();
        while (cp < LEX_ASCII_MAX_BITS && ASCII_CONTINUE[cp]) {
            it.Forward(1);
            cp = it.Peek();
        }
        if (cp == LEX_CHAR_BACKSLASH) {
            decoded.Append(SourceView(start, it.Index()));
            token.flags_ |= TokenFlags::HAS_ESCAPE;
            it.Forward(1);
            cp = it.Peek() == LEX_CHAR_LOWERCASE_U ? ScanUnicodeEscapeSequence()
                                                    : util::StringView::Iterator::INVALID_CP;
            if (!IsIdentifierPart(cp)) {
                LogError(diagnostic::INVALID_IDENTIFIER_CHARACTER);
            }
            start = it.Index();
            decoded.Append(cp);
            continue;
        }
        if (cp == LEX_CHAR_PERCENT && (flags & NextTokenFlags::CHAR_PERCENT_ALLOWED) != 0) {
            it.Forward(1);
            continue;
        }
        size_t width {};
        if (cp < LEX_ASCII_MAX_BITS || !it.HasNext() || !IsIdentifierPart(it.PeekCp(&width))) {
            break;
        }
        it.Forward(width);
    }

    auto text = SourceView(start, it.Index());
    const bool escaped = (token.flags_ & TokenFlags::HAS_ESCAPE) != 0;
    if (escaped) {
        decoded.Append(text);
        text = decoded.View();
    }
    token.src_ = text;
    auto kind = ClassifyIdentifier(text.Utf8());
    if (escaped && kind.type != TokenType::LITERAL_IDENT) {
        LogError(diagnostic::ESCAPE_IN_KEYWORD);
        kind = {TokenType::LITERAL_IDENT, TokenType::LITERAL_IDENT};
    }
    token.type_ = kind.type;
    token.keywordType_ = kind.keyword;
}
}  // namespace ark::es2panda::lexer
