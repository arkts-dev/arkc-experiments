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

#ifndef ES2PANDA_CHECKER_CONSTANT_VALUE_H
#define ES2PANDA_CHECKER_CONSTANT_VALUE_H

#include "generated/tokenType.h"
#include "lexer/token/number.h"
#include "libarkbase/utils/span.h"
#include "util/ustring.h"

#include <optional>
#include <unordered_map>
#include <variant>
#include <vector>

namespace ark::es2panda::diagnostic {
class DiagnosticKind;
}

namespace ark::es2panda::ir {
class AstNode;
class Expression;
}

namespace ark::es2panda::checker {
class Checker;

namespace constant {

struct Null {};
struct Undefined {};
struct BigInt {
    util::StringView spelling;
};

using Value = std::variant<Null, Undefined, bool, char16_t, lexer::Number, util::StringView, BigInt>;

// The checker writes derived constants. Literals carry their own value.
class Facts final {
public:
    std::optional<Value> Get(const ir::Expression *expr) const;
    std::optional<Value> Annotation(const ir::Expression *expr) const;

private:
    friend class checker::Checker;
    std::unordered_map<const ir::Expression *, Value> values_;
};

struct Evaluation {
    std::optional<Value> value {};
    const diagnostic::DiagnosticKind *error {};
};

// Collected in source order while preparing syntax. Dropped after checking this program.
struct Checks {
    void ObserveDependency(ir::AstNode *node);
    std::vector<ir::Expression *> expressions;
};

std::optional<Value> FromLiteral(const ir::Expression *expr);
bool Truthy(const Value &value);

// Eager operations only. The caller selects operands and owns conversions and diagnostics.
Evaluation Evaluate(ArenaAllocator *allocator, const ir::Expression *expr, Span<const Value> operands);

}  // namespace constant
}  // namespace ark::es2panda::checker

#endif
