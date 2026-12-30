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

#ifndef ES2PANDA_UTIL_DIAGNOSTIC_H
#define ES2PANDA_UTIL_DIAGNOSTIC_H

#include <string>
#include <string_view>
#include <variant>
#include <vector>
#include "util/es2pandaMacros.h"
#include "util/ustring.h"
#include "generated/tokenType.h"

namespace ark::es2panda::diagnostic {
class DiagnosticKind;
}  // namespace ark::es2panda::diagnostic

namespace ark::es2panda::checker {
class Type;
class Signature;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::lexer {
class SourcePosition;
class SourceLocation;
}  // namespace ark::es2panda::lexer

namespace ark::es2panda::util {

enum DiagnosticType {
    BEGIN = 0,
    FATAL = BEGIN,
    SYNTAX,
    SEMANTIC,
    WARNING,
    PLUGIN_ERROR,
    PLUGIN_WARNING,
    // Retired tool categories retain their numeric slots for diagnostic consumers.
    RESERVED_6 = 6,
    RESERVED_7 = 7,
    RESERVED_8 = 8,
    ARKTS_CONFIG_ERROR,
    COUNT,
    INVALID = COUNT
};

const char *DiagnosticTypeToString(DiagnosticType type);

class AsSrc final {
public:
    explicit AsSrc(const checker::Type *type) : type_(type) {}

    const checker::Type *GetType() const
    {
        return type_;
    }

private:
    checker::Type const *type_;
};

// Format the argument number only if the overload failure is reported.
struct ArgumentNumber {
    size_t value;
};

std::string TypeArgumentCount(size_t minimum, size_t maximum);

using DiagnosticMessageElement =
    std::variant<std::string, std::string_view, const char *const, StringView, size_t, ArgumentNumber, lexer::TokenType,
                 AsSrc, const checker::Type *const, checker::Signature const *const>;
using DiagnosticMessageParams = std::vector<DiagnosticMessageElement>;

struct DiagnosticWithParams final {
    const diagnostic::DiagnosticKind &kind;     // NOLINT(readability-identifier-naming)
    const DiagnosticMessageParams params = {};  // NOLINT(readability-identifier-naming)
};

class Diagnostic final {
public:
    explicit Diagnostic(const diagnostic::DiagnosticKind &kind, const DiagnosticMessageParams &params,
                        const lexer::SourcePosition &pos = lexer::SourcePosition {});
    Diagnostic(std::string_view file, const diagnostic::DiagnosticKind &kind, const DiagnosticMessageParams &params);
    NO_COPY_SEMANTIC(Diagnostic);
    DEFAULT_MOVE_SEMANTIC(Diagnostic);
    ~Diagnostic() = default;

    DiagnosticType Type() const;
    uint32_t GetId() const;

    const std::string &Message() const
    {
        return message_;
    }

    bool operator<(const Diagnostic &rhs) const;
    bool operator==(const Diagnostic &rhs) const;

    bool HasPosition() const
    {
        return std::holds_alternative<lexer::SourcePosition>(posData_);
    }

    bool HasLocation() const
    {
        return std::holds_alternative<lexer::SourceLocation>(posData_);
    }

    lexer::SourcePosition const *Position() const
    {
        ES2PANDA_ASSERT(HasPosition());
        return &std::get<lexer::SourcePosition>(posData_);
    }

    lexer::SourceLocation const *Location() const
    {
        ES2PANDA_ASSERT(HasLocation());
        return &std::get<lexer::SourceLocation>(posData_);
    }

    void EnsureLocation();

    const std::string &File() const
    {
        ES2PANDA_ASSERT(HasLocation() || HasPosition());
        return file_;
    }

    std::pair<size_t, size_t> GetLoc() const
    {
        ES2PANDA_ASSERT(HasLocation());
        auto loc = Location();
        return {loc->line, loc->col};
    }

    size_t Line() const
    {
        ES2PANDA_ASSERT(HasLocation());
        return Location()->line;
    }

    size_t Offset() const
    {
        ES2PANDA_ASSERT(HasLocation());
        return Location()->col;
    }

    std::string ToStringUniqueNumber() const;

private:
    std::variant<lexer::SourceLocation, lexer::SourcePosition> posData_;
    std::string file_;
    const diagnostic::DiagnosticKind *kind_;
    std::string message_;
};

}  // namespace ark::es2panda::util

#endif  // ES2PANDA_UTIL_DIAGNOSTIC_H
