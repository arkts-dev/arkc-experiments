/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "diagnostic.h"
#include "checker/typePrinter.h"
#include <iomanip>
#include <sstream>
#include <tuple>
#include "generated/diagnostic.h"
#include "lexer/token/sourceLocation.h"
#include "parser/program/program.h"
#include "checker/types/type.h"
#include "checker/types/signature.h"

namespace ark::es2panda::util {

std::string TypeArgumentCount(size_t minimum, size_t maximum)
{
    if (minimum == maximum) {
        return std::to_string(minimum) + (minimum == 1 ? " type argument" : " type arguments");
    }
    return std::to_string(minimum) + " to " + std::to_string(maximum) + " type arguments";
}

std::string Format(const DiagnosticMessageElement &elem)
{
    if (std::holds_alternative<std::string>(elem)) {
        return std::get<std::string>(elem);
    }
    if (std::holds_alternative<std::string_view>(elem)) {
        return std::string(std::get<std::string_view>(elem));
    }
    if (std::holds_alternative<const char *const>(elem)) {
        return std::get<const char *const>(elem);
    }
    if (std::holds_alternative<StringView>(elem)) {
        return std::string(std::get<StringView>(elem));
    }
    if (std::holds_alternative<size_t>(elem)) {
        return std::to_string(std::get<size_t>(elem));
    }
    if (auto *argument = std::get_if<ArgumentNumber>(&elem)) {
        return "Argument " + std::to_string(argument->value);
    }
    if (std::holds_alternative<lexer::TokenType>(elem)) {
        return TokenToString(std::get<lexer::TokenType>(elem));
    }
    if (std::holds_alternative<AsSrc>(elem)) {
        std::stringstream ss;
        checker::TypePrinter::Print(std::get<AsSrc>(elem).GetType(), ss);
        return ss.str();
    }
    if (std::holds_alternative<const checker::Type *const>(elem)) {
        std::stringstream ss;
        checker::TypePrinter::Print(std::get<const checker::Type *const>(elem), ss);
        return ss.str();
    }
    if (std::holds_alternative<checker::Signature const *const>(elem)) {
        std::stringstream ss;
        checker::TypePrinter::Print(std::get<checker::Signature const *const>(elem), ss, true);
        return ss.str();
    }
    ES2PANDA_UNREACHABLE();
}

static std::string Format(std::string_view formatString, const DiagnosticMessageParams &params)
{
    std::string result;
    size_t pos = 0;
    size_t paramIndex = 0;
    while (pos < formatString.size()) {
        auto nextPos = formatString.find("{}", pos);
        if (nextPos == std::string::npos) {
            break;
        }
        result.append(formatString.substr(pos, nextPos - pos));
        ASSERT_PRINT(paramIndex < params.size(),
                     "Too few params (" + std::to_string(params.size()) + ") given for " + std::string(formatString));
        result.append(Format(params.at(paramIndex++)));
        pos = nextPos + 2U;
    }
    ASSERT_PRINT(paramIndex == params.size(), "Placeholder and param count mismatch in " + std::string(formatString));
    result.append(formatString.substr(pos));
    return result;
}

static auto DiagnosticKey(const Diagnostic &diagnostic)
{
    return std::tuple<const std::string &, size_t, size_t, DiagnosticType, uint32_t, const std::string &> {
        diagnostic.File(), diagnostic.Line(), diagnostic.Offset(), diagnostic.Type(), diagnostic.GetId(),
        diagnostic.Message()};
}

bool Diagnostic::operator<(const Diagnostic &rhs) const
{
    return DiagnosticKey(*this) < DiagnosticKey(rhs);
}

bool Diagnostic::operator==(const Diagnostic &rhs) const
{
    return DiagnosticKey(*this) == DiagnosticKey(rhs);
}

DiagnosticType Diagnostic::Type() const
{
    return type_;
}

uint32_t Diagnostic::GetId() const
{
    return id_;
}

const char *DiagnosticTypeToString(DiagnosticType type)
{
    switch (type) {
        case DiagnosticType::FATAL:
            return "Fatal error";
        case DiagnosticType::SYNTAX:
            return "Syntax error";
        case DiagnosticType::SEMANTIC:
            return "Semantic error";
        case DiagnosticType::WARNING:
            return "Warning";
        case DiagnosticType::PLUGIN_WARNING:
            return "Plugin warning";
        case DiagnosticType::PLUGIN_ERROR:
            return "Plugin error";
        case DiagnosticType::ARKTS_CONFIG_ERROR:
            return "ArkTS config error";
        default:
            ES2PANDA_UNREACHABLE();
    }
}

static const char *DiagnosticTypePrefixSymbol(DiagnosticType type)
{
    switch (type) {
        case DiagnosticType::FATAL:
            return "F";
        case DiagnosticType::SYNTAX:
            return "ESY";
        case DiagnosticType::SEMANTIC:
            return "ESE";
        case DiagnosticType::WARNING:
            return "W";
        case DiagnosticType::PLUGIN_WARNING:
            return "WP";
        case DiagnosticType::PLUGIN_ERROR:
            return "EP";
        case DiagnosticType::ARKTS_CONFIG_ERROR:
            return "EAC";
        default:
            ES2PANDA_UNREACHABLE();
    }
}

std::string Diagnostic::ToStringUniqueNumber() const
{
    const size_t minWidthNumber = 4;
    std::stringstream ss;
    ss << std::setfill('0') << std::setw(minWidthNumber) << GetId();
    return std::string {DiagnosticTypePrefixSymbol(Type())} + ss.str();
}

Diagnostic::Diagnostic(const diagnostic::DiagnosticKind &kind, const DiagnosticMessageParams &params,
                       const lexer::SourcePosition &pos)
    : posData_(pos), type_(kind.Type()), id_(kind.Id()), message_(Format(kind.Message(), params))
{
    if (pos.Program() != nullptr) {
        file_ = pos.Program()->SourceFilePath().Utf8();
    }
}

Diagnostic::Diagnostic(std::string_view file, const diagnostic::DiagnosticKind &kind,
                       const DiagnosticMessageParams &params)
    : posData_(lexer::SourceLocation {}), file_(file), type_(kind.Type()), id_(kind.Id()),
      message_(Format(kind.Message(), params))
{
}

void Diagnostic::EnsureLocation()
{
    if (HasPosition()) {
        if (Position()->Program() != nullptr) {
            file_ = Position()->Program()->SourceFilePath().Utf8();
            posData_ = Position()->ToLocation();
        } else {
            file_ = "";
            posData_ = lexer::SourceLocation();
        }
    }
}

}  // namespace ark::es2panda::util
