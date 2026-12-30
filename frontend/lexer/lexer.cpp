/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#include "generated/diagnostic.h"
#include "generated/keywords.h"
#include "generated/signatures.h"
#include "lexer/lexer.h"

#include <charconv>
#include <limits>
#include <optional>

namespace ark::es2panda::lexer {
constexpr int32_t QUOTE_PAIR_MODULO = 2;
LexerPosition::LexerPosition(const util::StringView &source) : iterator_(source) {}

Lexer::Lexer(const parser::ParserContext *parserContext, std::string_view sourceCode,
             util::DiagnosticEngine &diagnosticEngine)
    : Lexer(parserContext->GetProgram()->Allocator(), sourceCode, parserContext->GetProgram(), &diagnosticEngine)
{
}

Lexer::Lexer(ArenaAllocator *allocator, std::string_view source, const parser::Program *program,
             util::DiagnosticEngine *diagnosticEngine)
    : allocator_(allocator), program_(program), source_(source), pos_(source_), diagnosticEngine_(diagnosticEngine)
{
    pos_.token_.loc_.start = SourcePosition {Iterator().Index(), pos_.line_, program_};
    SkipWhiteSpaces();
}

bool Lexer::IsStaticDirective() const
{
    return GetToken().KeywordType() == TokenType::LITERAL_STRING &&
           GetToken().String() == compiler::Signatures::STATIC_PROGRAM_FLAG;
}

// Discovery precedes program creation. Only the full parse owns source diagnostics and suppressions.
ModuleHeader Lexer::ReadModuleHeader(std::string_view source)
{
    auto allocator = EHeap::CreateAllocator();
    Lexer lexer(&allocator, source, nullptr, nullptr);
    lexer.NextToken();
    if (lexer.IsStaticDirective()) {
        lexer.NextToken();
        lexer.TryEatTokenType(TokenType::PUNCTUATOR_SEMI_COLON);
    }
    return lexer.TryEatTokenType(TokenType::KEYW_MODULE) ? lexer.ScanModuleHeader() : ModuleHeader {};
}

ModuleHeader Lexer::ScanModuleHeader()
{
    auto name = ScanModuleName();
    // A word on the next line may begin an ordinary statement.
    bool part = !GetToken().NewLine() && GetToken().Type() == TokenType::LITERAL_IDENT && GetToken().Ident().Is("part");
    if (part) {
        NextToken();
    }
    return {std::move(name), part};
}

std::string Lexer::ScanModuleName(SourcePosition *end)
{
    std::string name;
    do {
        if (GetToken().Type() != TokenType::LITERAL_IDENT) {
            LogError(diagnostic::EXPECTED_NAME, {"module"});
            return {};
        }
        if (!name.empty()) {
            name += '.';
        }
        name += GetToken().Ident().Utf8();
        if (end != nullptr) {
            *end = GetToken().End();
        }
        NextToken();
    } while (TryEatTokenType(TokenType::PUNCTUATOR_PERIOD));
    return name;
}

char32_t Lexer::ScanUnicodeEscapeSequence()
{
    ES2PANDA_ASSERT(Iterator().Peek() == LEX_CHAR_LOWERCASE_U);
    auto constexpr UNICODE_ESCAPE_SEQUENCE_LENGTH = 4;

    Iterator().Forward(1);

    if (Iterator().Peek() == LEX_CHAR_LEFT_BRACE) {
        Iterator().Forward(1);
        return ScanUnicodeCodePointEscape();
    }

    return ScanHexEscape<UNICODE_ESCAPE_SEQUENCE_LENGTH>();
}

//  '\u{...}' escape sequence should have at least one hex digit inside brackets!
char32_t Lexer::ScanUnicodeCodePointEscape()
{
    char32_t code = 0;
    char32_t cp = Iterator().Peek();
    if (!IsHexDigit(cp)) {
        LogError(diagnostic::EXPECTED_HEXADECIMAL_DIGIT);
        code = UNICODE_INVALID_CP;
    }

    while (true) {
        Iterator().Forward(1);

        constexpr auto MULTIPLIER = 16;
        code = code * MULTIPLIER + HexValue(cp);
        if (code > UNICODE_CODE_POINT_MAX) {
            LogError(diagnostic::INVALID_UNICODE_ESCAPE);
            code = UNICODE_INVALID_CP;
            break;
        }

        cp = Iterator().Peek();
        if (!IsHexDigit(cp)) {
            break;
        }
    }

    if (cp != LEX_CHAR_RIGHT_BRACE) {
        LogError(diagnostic::INVALID_UNICODE_ESCAPE);
        code = UNICODE_INVALID_CP;
    }

    Iterator().Forward(1);
    return code;
}

ArenaAllocator *Lexer::Allocator()
{
    return allocator_;
}

void Lexer::Reset(size_t offset)
{
    pos_.iterator_.Reset(offset);
}

void Lexer::BackwardToken(TokenType type, size_t offset)
{
    pos_.token_.type_ = type;
    pos_.iterator_.Reset(GetToken().End().index - offset);
    pos_.nextTokenLine_ = 0;
}

void Lexer::ForwardToken(TokenType type, size_t offset)
{
    pos_.token_.type_ = type;
    pos_.iterator_.Forward(offset);
    SkipWhiteSpaces();
}

char32_t Lexer::Lookahead()
{
    return Iterator().Peek();
}

util::StringView Lexer::SourceView(const util::StringView::Iterator &begin, const util::StringView::Iterator &end) const
{
    return SourceView(begin.Index(), end.Index());
}

util::StringView Lexer::SourceView(size_t begin, size_t end) const
{
    return source_.Substr(begin, end);
}

static void SkipCommentText(util::StringView::Iterator &it, bool multiline)
{
    for (auto cp = it.Peek(); cp < LEX_ASCII_MAX_BITS && cp != LEX_CHAR_LF && cp != LEX_CHAR_CR; cp = it.Peek()) {
        if (multiline && cp == LEX_CHAR_ASTERISK) {
            return;
        }
        it.Forward(1);
    }
}

void Lexer::SkipMultiLineComment()
{
    while (true) {
        SkipCommentText(Iterator(), true);
        switch (Iterator().Next()) {
            case util::StringView::Iterator::INVALID_CP: {
                LogError(diagnostic::UNTERMINATED_BLOCK_COMMENT);
                return;
            }
            case LEX_CHAR_CR: {
                if (Iterator().Peek() == LEX_CHAR_LF) {
                    Iterator().Forward(1);
                }
                [[fallthrough]];
            }
            case LEX_CHAR_LF:
            case LEX_CHAR_LS:
            case LEX_CHAR_PS: {
                pos_.nextTokenLine_++;
                continue;
            }
            case LEX_CHAR_ASTERISK: {
                if (Iterator().Peek() == LEX_CHAR_SLASH) {
                    Iterator().Forward(1);
                    return;
                }

                break;
            }
            default: {
                break;
            }
        }
    }
}

void Lexer::SkipSingleLineComment()
{
    auto const begin = Iterator().Index();
    while (true) {
        SkipCommentText(Iterator(), false);
        auto const end = Iterator().Index();
        switch (Iterator().Next()) {
            case util::StringView::Iterator::INVALID_CP:
            case LEX_CHAR_CR: {
                if (Iterator().Peek() == LEX_CHAR_LF) {
                    Iterator().Forward(1);
                }

                [[fallthrough]];
            }
            case LEX_CHAR_LF:
            case LEX_CHAR_LS:
            case LEX_CHAR_PS: {
                pos_.nextTokenLine_++;
                RecordWarningSuppressions(begin, end);
                return;
            }
            default: {
                break;
            }
        }
    }
}

static void TrimHorizontalWhitespace(std::string_view &text)
{
    auto const begin = text.find_first_not_of(" \t\v\f");
    if (begin == std::string_view::npos) {
        text = {};
        return;
    }
    auto const end = text.find_last_not_of(" \t\v\f");
    text = text.substr(begin, end - begin + 1);
}

static std::optional<uint32_t> ParseWarningId(std::string_view name)
{
    if (name.empty() || name.front() != 'W') {
        return diagnostic::FindWarningIdByName(name);
    }

    name.remove_prefix(1);
    uint32_t id = 0;
    auto const number = std::from_chars(name.data(), name.data() + name.size(), id);
    if (number.ec != std::errc {} || number.ptr != name.data() + name.size()) {
        return std::nullopt;
    }
    return id;
}

template <typename Entry>
static ArenaVector<Entry> ParseWarningSuppressions(std::string_view comment)
{
    TrimHorizontalWhitespace(comment);
    constexpr std::string_view PREFIX = "@SuppressWarnings(";
    if (comment.substr(0, PREFIX.size()) != PREFIX) {
        return {};
    }
    comment.remove_prefix(PREFIX.size());
    ArenaVector<Entry> warnings;
    while (true) {
        TrimHorizontalWhitespace(comment);
        if (comment.empty() || comment.front() != '"') {
            return {};
        }
        comment.remove_prefix(1);
        auto const quote = comment.find('"');
        if (quote == std::string_view::npos) {
            return {};
        }
        const auto name = comment.substr(0, quote);
        warnings.push_back({name, ParseWarningId(name)});
        comment.remove_prefix(quote + 1);
        TrimHorizontalWhitespace(comment);
        if (comment == ")") {
            return warnings;
        }
        if (comment.empty() || comment.front() != ',') {
            return {};
        }
        comment.remove_prefix(1);
    }
}

// Formatted fragments share the program for binding and diagnostics, but have
// their own grammar context and byte offsets.
bool Lexer::IsProgramSource() const
{
    const auto source = source_.Utf8();
    if (program_ == nullptr) {
        return false;
    }
    const auto original = program_->SourceCode();
    return source.data() == original.data() && source.size() == original.size();
}

void Lexer::RecordWarningSuppressions(size_t begin, size_t end)
{
    if (!IsProgramSource()) {
        return;
    }
    auto *program = GetProgram();
    const auto source = source_.Utf8();
    auto warnings = ParseWarningSuppressions<parser::Program::WarningSuppression>(source.substr(begin, end - begin));
    if (warnings.empty()) {
        return;
    }
    auto const lineBegin = Iterator().Index();
    auto lineEnd = lineBegin;
    auto next = Iterator();
    while (true) {
        lineEnd = next.Index();
        auto const cp = next.Next();
        if (cp == util::StringView::Iterator::INVALID_CP || cp == LEX_CHAR_CR || cp == LEX_CHAR_LF ||
            cp == LEX_CHAR_LS || cp == LEX_CHAR_PS) {
            break;
        }
    }
    // Byte ranges preserve physical-line scope even when AST source-line fields
    // are compressed. Repeated lexical lookahead publishes the same source fact.
    program->warningSuppressions_.insert_or_assign(
        lineBegin, parser::Program::LineWarningSuppression {lineEnd, std::move(warnings)});
}

void Lexer::LogUnexpectedToken(lexer::TokenType const tokenType) const
{
    LogError(diagnostic::UNEXPECTED_TOKEN_WITH_SPELLING, {TokenToString(tokenType)});
}

void Lexer::LogError(const diagnostic::DiagnosticKind &diagnostic,
                     const util::DiagnosticMessageParams &diagnosticParams, const lexer::SourcePosition &pos) const
{
    if (diagnosticEngine_ != nullptr) {
        diagnosticEngine_->LogDiagnostic(diagnostic, diagnosticParams, pos);
    }
}

void Lexer::LogError(const diagnostic::DiagnosticKind &diagnostic,
                     const util::DiagnosticMessageParams &diagnosticParams) const
{
    LogError(diagnostic, diagnosticParams, GetToken().Start());
}

void Lexer::CheckNumberLiteralEndImpl()
{
    if (Iterator().Peek() == LEX_CHAR_LOWERCASE_N) {
        GetToken().flags_ |= TokenFlags::NUMBER_BIGINT;
        GetToken().src_ = SourceView(GetToken().Start().index, Iterator().Index());
        Iterator().Forward(1);
    } else {
        GetToken().src_ = SourceView(GetToken().Start().index, Iterator().Index());
    }

    const auto nextCp = Iterator().PeekCp();
    if (IsDecimalDigit(nextCp)) {
        LogError(diagnostic::INVALID_NUMERIC_LITERAL);
        return;
    }
}

void Lexer::ScanDecimalNumbers()
{
    bool allowNumericOnNext = true;

    while (true) {
        switch (Iterator().Peek()) {
            case LEX_CHAR_0:
            case LEX_CHAR_1:
            case LEX_CHAR_2:
            case LEX_CHAR_3:
            case LEX_CHAR_4:
            case LEX_CHAR_5:
            case LEX_CHAR_6:
            case LEX_CHAR_7:
            case LEX_CHAR_8:
            case LEX_CHAR_9: {
                Iterator().Forward(1);
                allowNumericOnNext = true;
                break;
            }
            case LEX_CHAR_UNDERSCORE: {
                Iterator().Backward(1);

                if (Iterator().Peek() == LEX_CHAR_DOT || !allowNumericOnNext) {
                    Iterator().Forward(1);
                    LogError(diagnostic::INVALID_NUMERIC_SEPARATOR);
                }

                GetToken().flags_ |= TokenFlags::NUMBER_HAS_UNDERSCORE;
                Iterator().Forward(2U);
                allowNumericOnNext = false;
                break;
            }
            default: {
                if (!allowNumericOnNext) {
                    LogError(diagnostic::TRAILING_NUMERIC_SEPARATOR);
                }
                return;
            }
        }
    }
}

void Lexer::ScanNumber(bool const leadingMinus, bool allowBigInt)
{
    const bool isPeriod = GetToken().type_ == TokenType::PUNCTUATOR_PERIOD;
    GetToken().type_ = TokenType::LITERAL_NUMBER;
    GetToken().keywordType_ = TokenType::LITERAL_NUMBER;

    if (!isPeriod) {
        ScanDecimalNumbers();
    }

    bool parseExponent = true;
    auto flags = NumberFlags::NONE;

    if (Iterator().Peek() == LEX_CHAR_DOT || isPeriod) {
        flags |= NumberFlags::DECIMAL_POINT;
        allowBigInt = false;
        if (!isPeriod) {
            Iterator().Forward(1);
        }

        auto cp = Iterator().Peek();
        if (IsDecimalDigit(cp) || cp == LEX_CHAR_LOWERCASE_E || cp == LEX_CHAR_UPPERCASE_E) {
            ScanDecimalNumbers();
        } else {
            parseExponent = false;
        }
    }

    auto const signPosition = ScanCharLex(parseExponent, allowBigInt, flags);

    CheckNumberLiteralEnd();

    if ((GetToken().flags_ & TokenFlags::NUMBER_BIGINT) != 0) {
        if (!allowBigInt) {
            LogError(diagnostic::INVALID_BIGINT_LITERAL);
        }

        return;
    }

    util::StringView sv = SourceView(GetToken().Start().index, Iterator().Index());
    std::string utf8 = !leadingMinus ? std::string {sv.Utf8()} : '-' + std::string {sv.Utf8()};
    bool needConversion = leadingMinus;

    if (signPosition) {
        utf8.insert(*signPosition + (!leadingMinus ? 0U : 1U), 1U, '+');
        needConversion = true;
    }

    if ((GetToken().flags_ & TokenFlags::NUMBER_HAS_UNDERSCORE) != 0U) {
        utf8.erase(std::remove(utf8.begin(), utf8.end(), LEX_CHAR_UNDERSCORE), utf8.end());
        needConversion = true;
    }

    GetToken().src_ = needConversion ? util::UString(utf8, Allocator()).View() : sv;

    ConvertNumber(flags);
}

bool Lexer::ScanNumberLeadingZeroImpl(bool leadingMinus)
{
    GetToken().type_ = TokenType::LITERAL_NUMBER;
    GetToken().keywordType_ = TokenType::LITERAL_NUMBER;

    switch (Iterator().Peek()) {
        case LEX_CHAR_LOWERCASE_X:
        case LEX_CHAR_UPPERCASE_X: {
            Iterator().Forward(1);
            constexpr auto RADIX = 16;
            if (!ScanNumberRadix<IsHexDigit, RADIX>(leadingMinus)) {
                return false;
            }
            CheckNumberLiteralEnd();
            return true;
        }
        case LEX_CHAR_LOWERCASE_B:
        case LEX_CHAR_UPPERCASE_B: {
            Iterator().Forward(1);
            constexpr auto RADIX = 2;
            if (!ScanNumberRadix<IsBinaryDigit, RADIX>(leadingMinus)) {
                return false;
            }
            CheckNumberLiteralEnd();
            return true;
        }
        case LEX_CHAR_LOWERCASE_O:
        case LEX_CHAR_UPPERCASE_O: {
            Iterator().Forward(1);
            constexpr auto RADIX = 8;
            if (!ScanNumberRadix<IsOctalDigit, RADIX>(leadingMinus)) {
                return false;
            }
            CheckOctal();
            CheckNumberLiteralEnd();
            return true;
        }
        default: {
            ScanNumberLeadingZeroImplNonAllowedCases();
            break;
        }
    }

    ScanNumber(leadingMinus);
    return true;
}

template <bool RANGE_CHECK(char32_t), int RADIX>
bool Lexer::ScanNumberRadix(bool leadingMinus)
{
    // Accumulate negative literals in the signed range so MIN_VALUE is representable.
    const auto limit = leadingMinus ? std::numeric_limits<int64_t>::min() : std::numeric_limits<int64_t>::max();
    const auto cutoff = limit / RADIX;
    int64_t number {};

    auto cp = Iterator().Peek();
    if (!RANGE_CHECK(cp)) {
        LogError(diagnostic::INVALID_DIGIT);
    }

    bool allowNumericOnNext = true;

    do {
        cp = Iterator().Peek();
        if (RANGE_CHECK(cp)) {
            const auto digit = SignedHexValue(cp) * (leadingMinus ? -1 : 1);
            const bool overflow = leadingMinus ? number < cutoff || (number == cutoff && digit < limit % RADIX)
                                               : number > cutoff || (number == cutoff && digit > limit % RADIX);
            if (overflow) {
                GetToken().number_ = lexer::Number();
                return false;
            }
            number = number * RADIX + digit;
            Iterator().Forward(1);
            allowNumericOnNext = true;
            continue;
        }

        if (cp == LEX_CHAR_UNDERSCORE) {
            if (!allowNumericOnNext) {
                LogError(diagnostic::INVALID_NUMERIC_SEPARATOR);
            }

            GetToken().flags_ |= TokenFlags::NUMBER_HAS_UNDERSCORE;
            Iterator().Forward(1);
            allowNumericOnNext = false;
            continue;
        }

        if (!allowNumericOnNext) {
            Iterator().Backward(1);
            LogError(diagnostic::TRAILING_NUMERIC_SEPARATOR);
        }

        break;
    } while (true);

    if (number >= std::numeric_limits<int32_t>::min() && number <= std::numeric_limits<int32_t>::max()) {
        GetToken().number_ = lexer::Number(static_cast<int32_t>(number));
    } else {
        GetToken().number_ = lexer::Number(number);
    }
    if (leadingMinus && number == 0) {
        GetToken().number_.SetNegativeZero(true);
    }
    GetToken().number_.SetStr(SourceView(GetToken().Start().index, Iterator().Index()));
    return true;
}

void Lexer::ScanNumberLeadingZero(bool leadingMinus)
{
    // 0n is the only allowed bigint literal with leading 0.
    const bool allowBigint = Iterator().Peek() == LEX_CHAR_LOWERCASE_N;
    if (!ScanNumberLeadingZeroImpl(leadingMinus)) {
        LogError(diagnostic::NUMERIC_LITERAL_TOO_LARGE);
    }

    if ((GetToken().flags_ & TokenFlags::NUMBER_BIGINT) != 0 && !allowBigint) {
        LogError(diagnostic::INVALID_BIGINT_LITERAL);
    }
}

std::optional<std::size_t> Lexer::ScanCharLex(bool const parseExponent, bool &allowBigInt, NumberFlags &flags)
{
    std::optional<std::size_t> rc {};

    if (auto const ch = Iterator().Peek(); ch == LEX_CHAR_LOWERCASE_E || ch == LEX_CHAR_UPPERCASE_E) {
        allowBigInt = false;

        if (parseExponent) {
            flags |= NumberFlags::EXPONENT;

            Iterator().Forward(1);

            rc = ScanSignOfNumber();

            if (!IsDecimalDigit(Iterator().Peek())) {
                LogError(diagnostic::INVALID_NUMERIC_LITERAL);
            }
            ScanDecimalNumbers();
        }
    }

    return rc;
}

std::optional<std::size_t> Lexer::ScanSignOfNumber() noexcept
{
    switch (Iterator().Peek()) {
        case LEX_CHAR_UNDERSCORE: {
            break;
        }
        case LEX_CHAR_PLUS:
        case LEX_CHAR_MINUS: {
            Iterator().Forward(1);
            break;
        }
        default: {
            return std::make_optional(Iterator().Index() - GetToken().Start().index);
        }
    }
    return std::nullopt;
}

void Lexer::PushTemplateContext(TemplateLiteralParserContext *ctx)
{
    tlCtx_ = ctx;
}

void Lexer::ScanTemplateStringEnd()
{
    if (Iterator().Peek() == LEX_CHAR_BACK_TICK) {
        Iterator().Forward(1);
        SetTokenEnd();
        SkipWhiteSpaces();
    } else {
        LogError(diagnostic::EXPECTED_TOKEN, {TokenToString(TokenType::PUNCTUATOR_BACK_TICK)});
    }
}

bool Lexer::CheckOctalDigit(char32_t const nextCp)
{
    if (IsOctalDigit(nextCp)) {
        Iterator().Forward(1);

        if (Iterator().Peek() != LEX_CHAR_BACK_TICK) {
            LogError(diagnostic::OCTAL_ESCAPE_IN_TEMPLATE);
            return false;
        }

        Iterator().Backward(1);
    }
    return true;
}

std::tuple<bool, bool, LexerTemplateString> Lexer::ScanTemplateStringCpHelper(char32_t cp,
                                                                              LexerTemplateString templateStr)
{
    switch (cp) {
        case util::StringView::Iterator::INVALID_CP:
            LogError(diagnostic::EXPECTED_TEMPLATE_DELIMITER);
            return {true, false, templateStr};
        case LEX_CHAR_BACK_TICK:
            templateStr.end = Iterator().Index();
            return {true, false, templateStr};
        case LEX_CHAR_CR: {
            Iterator().Forward(1);

            if (Iterator().Peek() != LEX_CHAR_LF) {
                Iterator().Backward(1);
            }

            [[fallthrough]];
        }
        case LEX_CHAR_LF:
            pos_.line_++;
            templateStr.str.Append(LEX_CHAR_LF);
            Iterator().Forward(1);
            return {false, true, templateStr};
        case LEX_CHAR_BACKSLASH: {
            Iterator().Forward(1);

            char32_t nextCp = Iterator().Peek();
            templateStr.validSequence = CheckOctalDigit(nextCp);

            if (nextCp == LEX_CHAR_BACK_TICK || nextCp == LEX_CHAR_BACKSLASH || nextCp == LEX_CHAR_DOLLAR_SIGN) {
                templateStr.str.Append(cp);
                templateStr.str.Append(nextCp);
                Iterator().Forward(1);
                return {false, true, templateStr};
            }

            Iterator().Backward(1);
            return {false, false, templateStr};
        }
        case LEX_CHAR_DOLLAR_SIGN:
            templateStr.end = Iterator().Index();
            Iterator().Forward(1);

            if (Iterator().Peek() == LEX_CHAR_LEFT_BRACE) {
                Iterator().Forward(1);
                templateStr.scanExpression = true;
                SkipWhiteSpaces();
                return {true, false, templateStr};
            }

            templateStr.str.Append(cp);
            return {false, true, templateStr};
        default:
            return {false, false, templateStr};
    }
    return {false, false, templateStr};
}

LexerTemplateString Lexer::ScanTemplateString()
{
    LexerTemplateString templateStr(Allocator());
    size_t cpSize = 0U;

    while (true) {
        char32_t cp = Iterator().PeekCp(&cpSize);

        bool isReturn = false;
        bool isContinue = false;
        std::tie(isReturn, isContinue, templateStr) = ScanTemplateStringCpHelper(cp, templateStr);
        if (isReturn) {
            return templateStr;
        }
        if (isContinue) {
            continue;
        }

        templateStr.str.Append(cp);
        Iterator().Forward(cpSize);
    }

    ES2PANDA_UNREACHABLE();
    return templateStr;
}

void Lexer::ResetTokenEnd()
{
    SetTokenStart();
    pos_.iterator_.Reset(GetToken().End().index);
    pos_.line_ = GetToken().End().line;
    pos_.nextTokenLine_ = 0;
}

bool Lexer::ScanStringUnicodePart(util::UString *str)
{
    const auto savedLine = Pos().Line();
    const auto cp = ScanUnicodeCharacter();
    if (Pos().Line() > savedLine) {
        return true;
    }

    if (cp == util::StringView::Iterator::INVALID_CP) {
        return false;
    }

    str->Append(cp);
    return true;
}

char32_t Lexer::ScanUnicodeCharacterHelper(size_t cpSize, char32_t cp)
{
    Iterator().Forward(cpSize);
    return cp;
}

// CC-OFFNXT(huge_method,G.FUN.01) big switch-case, solid logic
char32_t Lexer::ScanUnicodeCharacter()
{
    size_t cpSize {};
    char32_t cp = Iterator().PeekCp(&cpSize);

    switch (cp) {
        case util::StringView::Iterator::INVALID_CP:
            LogError(diagnostic::UNTERMINATED_STRING);
            break;
        case LEX_CHAR_CR:
            Iterator().Forward(1);
            if (Iterator().Peek() != LEX_CHAR_LF) {
                Iterator().Backward(1);
            }

            [[fallthrough]];
        case LEX_CHAR_LS:
        case LEX_CHAR_PS:
        case LEX_CHAR_LF:
            pos_.line_++;
            return ScanUnicodeCharacterHelper(cpSize, util::StringView::Iterator::INVALID_CP);
        case LEX_CHAR_LOWERCASE_B:
            return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_BS);
        case LEX_CHAR_LOWERCASE_T:
            return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_TAB);
        case LEX_CHAR_LOWERCASE_N:
            return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_LF);
        case LEX_CHAR_LOWERCASE_V:
            return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_VT);
        case LEX_CHAR_LOWERCASE_F:
            return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_FF);
        case LEX_CHAR_LOWERCASE_R:
            return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_CR);
        case LEX_CHAR_LOWERCASE_X:
            Iterator().Forward(1);
            return ScanHexEscape<2U>();
        case LEX_CHAR_LOWERCASE_U:
            return ScanUnicodeEscapeSequence();
        case LEX_CHAR_0: {
            Iterator().Forward(1);
            bool isDecimal = IsDecimalDigit(Iterator().Peek());
            Iterator().Backward(1);

            if (!isDecimal) {
                return ScanUnicodeCharacterHelper(cpSize, LEX_CHAR_NULL);
            }

            [[fallthrough]];
        }
        default:
            if (IsDecimalDigit(Iterator().Peek())) {
                LogError(diagnostic::INVALID_CHARACTER_ESCAPE);
                cp = UNICODE_INVALID_CP;
            }
            break;
    }

    return ScanUnicodeCharacterHelper(cpSize, cp);
}

void Lexer::ScanQuestionPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_QUESTION_MARK;

    switch (Iterator().Peek()) {
        case LEX_CHAR_QUESTION: {
            GetToken().type_ = TokenType::PUNCTUATOR_NULLISH_COALESCING;
            Iterator().Forward(1);

            switch (Iterator().Peek()) {
                case LEX_CHAR_EQUALS: {
                    GetToken().type_ = TokenType::PUNCTUATOR_LOGICAL_NULLISH_EQUAL;
                    Iterator().Forward(1);
                    break;
                }
                default: {
                    break;
                }
            }

            break;
        }
        case LEX_CHAR_DOT: {
            Iterator().Forward(1);

            if (!IsDecimalDigit(Iterator().Peek())) {
                GetToken().type_ = TokenType::PUNCTUATOR_QUESTION_DOT;
                return;
            }

            Iterator().Backward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanLessThanPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_LESS_THAN;

    switch (Iterator().Peek()) {
        case LEX_CHAR_LESS_THAN: {
            GetToken().type_ = TokenType::PUNCTUATOR_LEFT_SHIFT;
            Iterator().Forward(1);

            if (Iterator().Peek() == LEX_CHAR_EQUALS) {
                GetToken().type_ = TokenType::PUNCTUATOR_LEFT_SHIFT_EQUAL;
                Iterator().Forward(1);
            }
            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_LESS_THAN_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanGreaterThanPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_GREATER_THAN;

    switch (Iterator().Peek()) {
        case LEX_CHAR_GREATER_THAN: {
            GetToken().type_ = TokenType::PUNCTUATOR_RIGHT_SHIFT;
            Iterator().Forward(1);

            switch (Iterator().Peek()) {
                case LEX_CHAR_GREATER_THAN: {
                    GetToken().type_ = TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT;
                    Iterator().Forward(1);

                    if (Iterator().Peek() == LEX_CHAR_EQUALS) {
                        GetToken().type_ = TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT_EQUAL;
                        Iterator().Forward(1);
                    }
                    break;
                }
                case LEX_CHAR_EQUALS: {
                    GetToken().type_ = TokenType::PUNCTUATOR_RIGHT_SHIFT_EQUAL;
                    Iterator().Forward(1);
                    break;
                }
                default: {
                    break;
                }
            }
            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_GREATER_THAN_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanAmpersandPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_BITWISE_AND;

    switch (Iterator().Peek()) {
        case LEX_CHAR_AMPERSAND: {
            GetToken().type_ = TokenType::PUNCTUATOR_LOGICAL_AND;
            Iterator().Forward(1);

            switch (Iterator().Peek()) {
                case LEX_CHAR_EQUALS: {
                    GetToken().type_ = TokenType::PUNCTUATOR_LOGICAL_AND_EQUAL;
                    Iterator().Forward(1);
                    break;
                }
                default: {
                    break;
                }
            }

            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_BITWISE_AND_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanVLinePunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_BITWISE_OR;

    switch (Iterator().Peek()) {
        case LEX_CHAR_VLINE: {
            GetToken().type_ = TokenType::PUNCTUATOR_LOGICAL_OR;
            Iterator().Forward(1);

            switch (Iterator().Peek()) {
                case LEX_CHAR_EQUALS: {
                    GetToken().type_ = TokenType::PUNCTUATOR_LOGICAL_OR_EQUAL;
                    Iterator().Forward(1);
                    break;
                }
                default: {
                    break;
                }
            }

            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_BITWISE_OR_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanCircumflexPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_BITWISE_XOR;

    switch (Iterator().Peek()) {
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_BITWISE_XOR_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanPlusPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_PLUS;

    switch (Iterator().Peek()) {
        case LEX_CHAR_PLUS: {
            GetToken().type_ = TokenType::PUNCTUATOR_PLUS_PLUS;
            Iterator().Forward(1);
            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_PLUS_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanMinusPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_MINUS;

    switch (Iterator().Peek()) {
        case LEX_CHAR_MINUS: {
            GetToken().type_ = TokenType::PUNCTUATOR_MINUS_MINUS;
            Iterator().Forward(1);
            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_MINUS_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanSlashPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_DIVIDE;

    switch (Iterator().Peek()) {
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_DIVIDE_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanDotPunctuator(KeywordsUtil &kwu)
{
    GetToken().type_ = TokenType::PUNCTUATOR_PERIOD;

    switch (Iterator().Peek()) {
        case LEX_CHAR_0:
        case LEX_CHAR_1:
        case LEX_CHAR_2:
        case LEX_CHAR_3:
        case LEX_CHAR_4:
        case LEX_CHAR_5:
        case LEX_CHAR_6:
        case LEX_CHAR_7:
        case LEX_CHAR_8:
        case LEX_CHAR_9: {
            ScanNumber((kwu.Flags() & NextTokenFlags::UNARY_MINUS) != std::underlying_type_t<NextTokenFlags>(0U));
            break;
        }
        case LEX_CHAR_QUESTION: {
            GetToken().type_ = TokenType::PUNCTUATOR_PERIOD_QUESTION;
            Iterator().Forward(1);
            break;
        }
        case LEX_CHAR_DOT: {
            Iterator().Forward(1);

            if (Iterator().Peek() == LEX_CHAR_DOT) {
                GetToken().type_ = TokenType::PUNCTUATOR_PERIOD_PERIOD_PERIOD;
                Iterator().Forward(1);
                break;
            }

            Iterator().Backward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanAsteriskPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_MULTIPLY;

    switch (Iterator().Peek()) {
        case LEX_CHAR_ASTERISK: {
            GetToken().type_ = TokenType::PUNCTUATOR_EXPONENTIATION;
            Iterator().Forward(1);

            if (Iterator().Peek() == LEX_CHAR_EQUALS) {
                GetToken().type_ = TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL;
                Iterator().Forward(1);
            }
            break;
        }
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_MULTIPLY_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::ScanPercentPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_MOD;

    switch (Iterator().Peek()) {
        case LEX_CHAR_EQUALS: {
            GetToken().type_ = TokenType::PUNCTUATOR_MOD_EQUAL;
            Iterator().Forward(1);
            break;
        }
        default: {
            break;
        }
    }
}

bool Lexer::IsLineTerminatorOrEos() const
{
    switch (Iterator().PeekCp()) {
        case util::StringView::Iterator::INVALID_CP:
        case LEX_CHAR_LF:
        case LEX_CHAR_CR:
        case LEX_CHAR_LS:
        case LEX_CHAR_PS: {
            return true;
        }
        default: {
            break;
        }
    }

    return false;
}

void Lexer::CheckOctal()
{
    switch (Iterator().Peek()) {
        case LEX_CHAR_8:
        case LEX_CHAR_9: {
            LogError(diagnostic::INVALID_OCTAL_DIGIT);
            break;
        }
        default: {
            break;
        }
    }
}

bool Lexer::CheckArrow()
{
    if (Iterator().Peek() != LEX_CHAR_EQUALS) {
        return false;
    }
    Iterator().Forward(1);

    bool res = Iterator().Peek() == LEX_CHAR_GREATER_THAN;
    Iterator().Backward(1);

    return res;
}

void Lexer::SetTokenStart()
{
    if (pos_.nextTokenLine_ != 0) {
        pos_.line_ += pos_.nextTokenLine_;
        pos_.nextTokenLine_ = 0;
        GetToken().flags_ = TokenFlags::NEW_LINE;
    } else {
        GetToken().flags_ = TokenFlags::NONE;
    }

    pos_.token_.loc_.start = SourcePosition {Iterator().Index(), pos_.line_, program_};
    GetToken().keywordType_ = TokenType::EOS;
}

void Lexer::SetTokenEnd()
{
    pos_.token_.loc_.end = SourcePosition {Iterator().Index(), pos_.line_, program_};
}

bool Lexer::SkipWhiteSpacesHelperSlash(char32_t *cp)
{
    Iterator().Forward(1);
    *cp = Iterator().Peek();
    if (*cp == LEX_CHAR_SLASH || *cp == LEX_CHAR_ASTERISK) {
        Iterator().Forward(1);
        *cp == LEX_CHAR_SLASH ? SkipSingleLineComment() : SkipMultiLineComment();
        return true;
    }

    Iterator().Backward(1);
    return false;
}

bool Lexer::SkipWhiteSpacesHelperDefault(const char32_t &cp)
{
    if (cp < LEX_ASCII_MAX_BITS) {
        return false;
    }

    size_t cpSize {};

    char32_t ch = Iterator().PeekCp(&cpSize);
    switch (ch) {
        case LEX_CHAR_LS:
        case LEX_CHAR_PS:
            pos_.nextTokenLine_++;
            [[fallthrough]];
        case LEX_CHAR_NBSP:
        case LEX_CHAR_ZWNBSP:
        case LEX_CHAR_OGHAM:
        case LEX_CHAR_NARROW_NO_BREAK_SP:
        case LEX_CHAR_MATHEMATICAL_SP:
        case LEX_CHAR_IDEOGRAPHIC_SP:
            Iterator().Forward(cpSize);
            return true;
        default:
            if (ch >= LEX_CHAR_ENQUAD && ch <= LEX_CHAR_ZERO_WIDTH_SP) {
                Iterator().Forward(cpSize);
                return true;
            } else {
                return false;
            }
    }
}

void Lexer::SkipWhiteSpaces()
{
    auto &it = Iterator();
    while (true) {
        auto cp = it.Peek();
        while (cp == LEX_CHAR_SP || cp == LEX_CHAR_TAB) {
            it.Forward(1);
            cp = it.Peek();
        }
        switch (cp) {
            case LEX_CHAR_CR:
                it.Forward(1);
                if (it.Peek() == LEX_CHAR_LF) {
                    it.Forward(1);
                }
                pos_.nextTokenLine_++;
                continue;
            case LEX_CHAR_LF:
                it.Forward(1);
                pos_.nextTokenLine_++;
                continue;
            case LEX_CHAR_VT:
            case LEX_CHAR_FF:
            case LEX_CHAR_NEXT_LINE:
                it.Forward(1);
                continue;
            case LEX_CHAR_SLASH:
                if (!SkipWhiteSpacesHelperSlash(&cp)) {
                    return;
                }
                continue;
            default:
                if (!SkipWhiteSpacesHelperDefault(cp)) {
                    return;
                }
                continue;
        }
    }
}

void Lexer::ScanBackTick()
{
    GetToken().type_ = TokenType::PUNCTUATOR_BACK_TICK;
    SetTokenEnd();
}

void Lexer::ScanColonPunctuator()
{
    GetToken().type_ = TokenType::PUNCTUATOR_COLON;
}

bool Lexer::ScanDollarPunctuator()
{
    return false;
}

// CC-OFFNXT(huge_method,huge_cyclomatic_complexity,G.FUN.01-CPP) big switch-case, solid logic
// NOLINTNEXTLINE(readability-function-size)
void Lexer::ScanToken(Keywords *kws)
{
    KeywordsUtil &kwu = kws->Util();

    auto &it = Iterator();
    while (UNLIKELY(it.Peek() == LEX_CHAR_AT)) {
        const auto start = it.Index();
        it.Forward(1);
        if (it.Peek() != LEX_CHAR_AT) {
            it.Backward(1);
            break;
        }
        // A run of '@' signs cannot start an annotation. Recover at the next token.
        while (it.Peek() == LEX_CHAR_AT) {
            it.Forward(1);
        }
        LogError(diagnostic::UNEXPECTED_TOKEN_WITH_SPELLING, {SourceView(start, it.Index())},
                 SourcePosition {start, pos_.line_ + pos_.nextTokenLine_, program_});
        SkipWhiteSpaces();
    }
    SetTokenStart();

    auto cp = it.Peek();
    it.Forward(1);

    switch (cp) {
        case LEX_CHAR_EXCLAMATION: {
            ScanExclamationPunctuator();
            break;
        }
        case LEX_CHAR_SINGLE_QUOTE: {
            ScanString<LEX_CHAR_SINGLE_QUOTE>();
            break;
        }
        case LEX_CHAR_DOUBLE_QUOTE: {
            ScanString<LEX_CHAR_DOUBLE_QUOTE>();
            break;
        }
        case LEX_CHAR_HASH_MARK: {
            ScanHashMark();
            break;
        }
        case LEX_CHAR_PERCENT: {
            ScanPercentPunctuator();
            break;
        }
        case LEX_CHAR_AMPERSAND: {
            ScanAmpersandPunctuator();
            break;
        }
        case LEX_CHAR_LEFT_PAREN: {
            GetToken().type_ = TokenType::PUNCTUATOR_LEFT_PARENTHESIS;
            break;
        }
        case LEX_CHAR_RIGHT_PAREN: {
            GetToken().type_ = TokenType::PUNCTUATOR_RIGHT_PARENTHESIS;
            break;
        }
        case LEX_CHAR_ASTERISK: {
            ScanAsteriskPunctuator();
            break;
        }
        case LEX_CHAR_PLUS: {
            ScanPlusPunctuator();
            break;
        }
        case LEX_CHAR_COMMA: {
            GetToken().type_ = TokenType::PUNCTUATOR_COMMA;
            break;
        }
        case LEX_CHAR_MINUS: {
            ScanMinusPunctuator();
            break;
        }
        case LEX_CHAR_DOT: {
            ScanDotPunctuator(kwu);
            break;
        }
        case LEX_CHAR_SLASH: {
            ScanSlashPunctuator();
            break;
        }
        case LEX_CHAR_0: {
            if (Iterator().Peek() != LEX_CHAR_DOT) {
                ScanNumberLeadingZero((kwu.Flags() & NextTokenFlags::UNARY_MINUS) !=
                                      std::underlying_type_t<NextTokenFlags>(0U));
                break;
            }
            [[fallthrough]];
        }
        case LEX_CHAR_1:
        case LEX_CHAR_2:
        case LEX_CHAR_3:
        case LEX_CHAR_4:
        case LEX_CHAR_5:
        case LEX_CHAR_6:
        case LEX_CHAR_7:
        case LEX_CHAR_8:
        case LEX_CHAR_9: {
            ScanNumber((kwu.Flags() & NextTokenFlags::UNARY_MINUS) != std::underlying_type_t<NextTokenFlags>(0U));
            break;
        }
        case LEX_CHAR_COLON: {
            ScanColonPunctuator();
            break;
        }
        case LEX_CHAR_SEMICOLON: {
            GetToken().type_ = TokenType::PUNCTUATOR_SEMI_COLON;
            break;
        }
        case LEX_CHAR_LESS_THAN: {
            ScanLessThanPunctuator();
            break;
        }
        case LEX_CHAR_EQUALS: {
            ScanEqualsPunctuator();
            break;
        }
        case LEX_CHAR_GREATER_THAN: {
            ScanGreaterThanPunctuator();
            break;
        }
        case LEX_CHAR_QUESTION: {
            ScanQuestionPunctuator();
            break;
        }
        case LEX_CHAR_AT: {
            GetToken().type_ = TokenType::PUNCTUATOR_AT;
            break;
        }
        case LEX_CHAR_DOLLAR_SIGN:
        case LEX_CHAR_UPPERCASE_E:
        case LEX_CHAR_UPPERCASE_G:
        case LEX_CHAR_UPPERCASE_H:
        case LEX_CHAR_UPPERCASE_J:
        case LEX_CHAR_UPPERCASE_K:
        case LEX_CHAR_UPPERCASE_M:
        case LEX_CHAR_UPPERCASE_P:
        case LEX_CHAR_UPPERCASE_Q:
        case LEX_CHAR_UPPERCASE_R:
        case LEX_CHAR_UPPERCASE_T:
        case LEX_CHAR_UPPERCASE_U:
        case LEX_CHAR_UPPERCASE_V:
        case LEX_CHAR_UPPERCASE_W:
        case LEX_CHAR_UPPERCASE_X:
        case LEX_CHAR_UPPERCASE_Y:
        case LEX_CHAR_UPPERCASE_Z:
        case LEX_CHAR_UNDERSCORE: {
            kwu.ScanIdContinue();
            break;
        }
        case LEX_CHAR_LEFT_SQUARE: {
            GetToken().type_ = TokenType::PUNCTUATOR_LEFT_SQUARE_BRACKET;
            break;
        }
        case LEX_CHAR_BACKSLASH: {
            GetToken().flags_ |= TokenFlags::HAS_ESCAPE;

            if (Iterator().Peek() != LEX_CHAR_LOWERCASE_U) {
                LogError(diagnostic::INVALID_CHARACTER);
                break;
            }

            cp = ScanUnicodeEscapeSequence();
            kwu.ScanIdentifierStart(kws, cp);
            break;
        }
        case LEX_CHAR_RIGHT_SQUARE: {
            GetToken().type_ = TokenType::PUNCTUATOR_RIGHT_SQUARE_BRACKET;
            break;
        }
        case LEX_CHAR_CIRCUMFLEX: {
            ScanCircumflexPunctuator();
            break;
        }
        case LEX_CHAR_BACK_TICK: {
            ScanBackTick();
            return;
        }
        case LEX_CHAR_LOWERCASE_C: {
            if (ScanCharLiteral()) {
                break;
            }
        }
            [[fallthrough]];
        case LEX_CHAR_LOWERCASE_A:
        case LEX_CHAR_LOWERCASE_B:
        case LEX_CHAR_LOWERCASE_D:
        case LEX_CHAR_LOWERCASE_E:
        case LEX_CHAR_LOWERCASE_F:
        case LEX_CHAR_LOWERCASE_G:
        case LEX_CHAR_LOWERCASE_H:
        case LEX_CHAR_LOWERCASE_I:
        case LEX_CHAR_LOWERCASE_J:
        case LEX_CHAR_LOWERCASE_K:
        case LEX_CHAR_LOWERCASE_L:
        case LEX_CHAR_LOWERCASE_M:
        case LEX_CHAR_LOWERCASE_N:
        case LEX_CHAR_LOWERCASE_O:
        case LEX_CHAR_LOWERCASE_P:
        case LEX_CHAR_LOWERCASE_Q:
        case LEX_CHAR_LOWERCASE_R:
        case LEX_CHAR_LOWERCASE_S:
        case LEX_CHAR_LOWERCASE_T:
        case LEX_CHAR_LOWERCASE_U:
        case LEX_CHAR_LOWERCASE_V:
        case LEX_CHAR_LOWERCASE_W:
        case LEX_CHAR_LOWERCASE_X:
        case LEX_CHAR_LOWERCASE_Y:
        case LEX_CHAR_LOWERCASE_Z:
        case LEX_CHAR_UPPERCASE_A:
        case LEX_CHAR_UPPERCASE_B:
        case LEX_CHAR_UPPERCASE_C:
        case LEX_CHAR_UPPERCASE_D:
        case LEX_CHAR_UPPERCASE_F:
        case LEX_CHAR_UPPERCASE_I:
        case LEX_CHAR_UPPERCASE_L:
        case LEX_CHAR_UPPERCASE_N:
        case LEX_CHAR_UPPERCASE_O:
        case LEX_CHAR_UPPERCASE_S: {
            kws->ScanKeyword(cp);
            break;
        }
        case LEX_CHAR_LEFT_BRACE: {
            GetToken().type_ = TokenType::PUNCTUATOR_LEFT_BRACE;

            if (tlCtx_ != nullptr) {
                tlCtx_->ConsumeLeftBrace();
            }

            break;
        }
        case LEX_CHAR_VLINE: {
            ScanVLinePunctuator();
            break;
        }
        case LEX_CHAR_RIGHT_BRACE: {
            GetToken().type_ = TokenType::PUNCTUATOR_RIGHT_BRACE;

            if (tlCtx_ != nullptr && tlCtx_->ConsumeRightBrace()) {
                SetTokenEnd();
                return;
            }

            break;
        }
        case LEX_CHAR_TILDE: {
            GetToken().type_ = TokenType::PUNCTUATOR_TILDE;
            break;
        }
        default: {
            Iterator().Backward(1);
            if (cp == util::StringView::Iterator::INVALID_CP) {
                GetToken().type_ = TokenType::EOS;
                break;
            }

            cp = Iterator().Next();
            kwu.ScanIdentifierStart(kws, cp);
            break;
        }
    }

    SetTokenEnd();
    SkipWhiteSpaces();
}

void Lexer::HasMatchingGreaterThanCheckBracket(int32_t &depth, int32_t &parenSize, int32_t &braceSize,
                                               int32_t &squareSize)
{
    auto cp = Iterator().Peek();
    switch (cp) {
        case LEX_CHAR_LESS_THAN:
            depth++;
            break;
        case LEX_CHAR_GREATER_THAN:
            depth--;
            break;
        case LEX_CHAR_LEFT_PAREN:
            parenSize++;
            break;
        case LEX_CHAR_LEFT_BRACE:
            braceSize++;
            break;
        case LEX_CHAR_LEFT_SQUARE:
            squareSize++;
            break;
        case LEX_CHAR_RIGHT_PAREN:
            parenSize--;
            break;
        case LEX_CHAR_RIGHT_BRACE:
            braceSize--;
            break;
        case LEX_CHAR_RIGHT_SQUARE:
            squareSize--;
            break;
        default:
            break;
    }
}

bool Lexer::HasMatchingGreaterThanInner(std::string_view::const_iterator &savedIter, int32_t &depth, int32_t &parenSize,
                                        int32_t &braceSize, int32_t &squareSize)
{
    auto cp = Iterator().Peek();
    switch (cp) {
        case util::StringView::Iterator::INVALID_CP:
            Iterator().Rewind(savedIter);
            return false;
        case LEX_CHAR_SEMICOLON:
            Iterator().Rewind(savedIter);
            return false;
        case LEX_CHAR_EQUALS: {
            if (!HandleEqualsInTypeParam(savedIter, parenSize, braceSize, squareSize)) {
                return false;
            }
            break;
        }
        case LEX_CHAR_AMPERSAND:
        case LEX_CHAR_CIRCUMFLEX: {
            if (!HandleAmpersandOrCircumflexInTypeParam(savedIter, parenSize, braceSize, squareSize)) {
                return false;
            }
            break;
        }
        case LEX_CHAR_VLINE: {
            if (!HandleVLineInTypeParam(savedIter, parenSize, braceSize, squareSize)) {
                return false;
            }
            break;
        }
        case LEX_CHAR_QUESTION: {
            if (!HandleQuestionInTypeParam(savedIter, parenSize, braceSize, squareSize)) {
                return false;
            }
            break;
        }
        default:
            HasMatchingGreaterThanCheckBracket(depth, parenSize, braceSize, squareSize);
            break;
    }
    return true;
}

bool Lexer::HasMatchingGreaterThan()
{
    // Save the current position of the character iterator
    auto savedIter = Iterator().Save();
    int32_t depth = 1;
    int32_t parenSize = 0;
    int32_t braceSize = 0;
    int32_t squareSize = 0;
    int32_t sigleQuoteSize = 0;
    int32_t doubleQuoteSize = 0;
    while (depth > 0) {
        auto cp = Iterator().Peek();
        if (cp == LEX_CHAR_SINGLE_QUOTE) {
            sigleQuoteSize++;
        } else if (cp == LEX_CHAR_DOUBLE_QUOTE) {
            doubleQuoteSize++;
        }
        if ((sigleQuoteSize % QUOTE_PAIR_MODULO != 0) || (doubleQuoteSize % QUOTE_PAIR_MODULO != 0)) {
            Iterator().Forward(1);
            continue;
        }

        if (!HasMatchingGreaterThanInner(savedIter, depth, parenSize, braceSize, squareSize)) {
            return false;
        }

        if (parenSize < 0 || braceSize < 0 || squareSize < 0) {
            Iterator().Rewind(savedIter);
            return false;
        }
        Iterator().Forward(1);
    }
    // Found a matching '>'
    Iterator().Rewind(savedIter);
    return true;
}

bool Lexer::HandleEqualsInTypeParam(std::string_view::const_iterator &savedIter, int32_t parenSize, int32_t braceSize,
                                    int32_t squareSize)
{
    Iterator().Forward(1);
    auto nextVlineCp = Iterator().Peek();
    Iterator().Backward(1);
    if (nextVlineCp != LEX_CHAR_GREATER_THAN) {
        // It's not =>, it's ==, !=, >=, <=,
        if (parenSize <= 0 && braceSize <= 0 && squareSize <= 0) {
            Iterator().Rewind(savedIter);
            return false;
        }
    }
    return true;
}

bool Lexer::HandleAmpersandOrCircumflexInTypeParam(std::string_view::const_iterator &savedIter, int32_t parenSize,
                                                   int32_t braceSize, int32_t squareSize)
{
    // &, &&, ^, not in any bracket return false
    if (parenSize <= 0 && braceSize <= 0 && squareSize <= 0) {
        Iterator().Rewind(savedIter);
        return false;
    }
    return true;
}

bool Lexer::HandleVLineInTypeParam(std::string_view::const_iterator &savedIter, int32_t parenSize, int32_t braceSize,
                                   int32_t squareSize)
{
    // | can be union type in type parameters (Array<string | number>)
    // But || (logical OR) in expression context should return false
    // Check if next char is also | (||)
    Iterator().Forward(1);
    auto nextVlineCp = Iterator().Peek();
    Iterator().Backward(1);
    if (nextVlineCp == LEX_CHAR_VLINE) {
        // It's || (logical OR), not union type
        if (parenSize <= 0 && braceSize <= 0 && squareSize <= 0) {
            Iterator().Rewind(savedIter);
            return false;
        }
    }
    // Single | might be union type, allow it
    return true;
}

bool Lexer::HandleQuestionInTypeParam(std::string_view::const_iterator &savedIter, int32_t parenSize, int32_t braceSize,
                                      int32_t squareSize)
{
    // Check if it's optional chaining operator (?.)
    Iterator().Forward(1);
    auto nextCp = Iterator().Peek();
    Iterator().Backward(1);
    if (nextCp != LEX_CHAR_DOT) {
        // Not ?., so it's ?? or ?:; return false
        if (parenSize <= 0 && braceSize <= 0 && squareSize <= 0) {
            Iterator().Rewind(savedIter);
            return false;
        }
    }
    return true;
}

void Lexer::ScanNumberLeadingZeroImplNonAllowedCases()
{
    switch (Iterator().Peek()) {
        case LEX_CHAR_0:
        case LEX_CHAR_1:
        case LEX_CHAR_2:
        case LEX_CHAR_3:
        case LEX_CHAR_4:
        case LEX_CHAR_5:
        case LEX_CHAR_6:
        case LEX_CHAR_7: {
            LogError(diagnostic::IMPLICIT_OCTAL_LITERAL);
            break;
        }
        case LEX_CHAR_8:
        case LEX_CHAR_9: {
            LogError(diagnostic::LEADING_ZERO_IN_STRICT_DECIMAL);
            break;
        }
        case LEX_CHAR_UNDERSCORE: {
            LogError(diagnostic::SEPARATOR_AFTER_LEADING_ZERO);
            break;
        }
        default: {
            break;
        }
    }
}

void Lexer::HandleNewlineHelper(util::UString *str, size_t *escapeEnd)
{
    GetToken().flags_ |= TokenFlags::HAS_ESCAPE;
    str->Append(SourceView(*escapeEnd, Iterator().Index()));

    if (Iterator().Peek() == LEX_CHAR_CR) {
        Iterator().Forward(1);
        if (Iterator().Peek() != LEX_CHAR_LF) {
            Iterator().Backward(1);
        }
    }

    pos_.line_++;
    str->Append(LEX_CHAR_LF);
    Iterator().Forward(1);
    *escapeEnd = Iterator().Index();
}

bool Lexer::HandleBackslashHelper(util::UString *str, size_t *escapeEnd)
{
    GetToken().flags_ |= TokenFlags::HAS_ESCAPE;
    str->Append(SourceView(*escapeEnd, Iterator().Index()));
    Iterator().Forward(1);
    bool scanned = ScanStringUnicodePart(str);
    *escapeEnd = Iterator().Index();
    return scanned;
}

bool Lexer::HandleDollarSignHelper(const char32_t &end)
{
    Iterator().Forward(1);
    if (end == LEX_CHAR_BACK_TICK) {
        if (Iterator().Peek() == LEX_CHAR_LEFT_BRACE) {
            Iterator().Backward(1);
            return true;
        }
    }
    return false;
}

bool Lexer::HandleDoubleQuoteHelper(const char32_t &end, const char32_t &cp)
{
    if (end == cp) {
        return false;
    }
    Iterator().Forward(1);
    return true;
}

void Lexer::PrepareStringTokenHelper()
{
    GetToken().type_ = TokenType::LITERAL_STRING;
    GetToken().keywordType_ = TokenType::LITERAL_STRING;
}

void Lexer::FinalizeTokenHelper(util::UString *str, const size_t &startPos, size_t escapeEnd, bool finalize)
{
    if (!finalize) {
        return;
    }

    if ((GetToken().flags_ & TokenFlags::HAS_ESCAPE) != 0U) {
        str->Append(SourceView(escapeEnd, Iterator().Index()));
        GetToken().src_ = str->View();
    } else {
        GetToken().src_ = SourceView(startPos, Iterator().Index());
    }
}

LexerPosition &Lexer::Pos()
{
    return pos_;
}

const LexerPosition &Lexer::Pos() const
{
    return pos_;
}
}  // namespace ark::es2panda::lexer
