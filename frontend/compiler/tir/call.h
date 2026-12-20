/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_TIR_CALL_H
#define ES2PANDA_COMPILER_TIR_CALL_H

#include "libarkbase/utils/span.h"

#include <variant>

namespace ark::es2panda::checker {
class Signature;
class Type;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {
class AstNode;
class CallExpression;
class Expression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::tir {

using Operands = Span<ir::Expression const *const>;

// The applied parameter and the declared slot may require distinct conversions.
// An omitted argument supplies undefined without manufacturing a literal.
struct Argument {
    struct Omitted {};
    // A spread has already produced a container. Unpacked rest operands,
    // including the empty sequence, require a fresh array at this call.
    std::variant<Omitted, ir::Expression const *, Operands> value;
    checker::Type const *parameter;
    checker::Type const *slot;
};

// LEGACY operands still borrow lowered expressions until their bodies use typed
// operations. Consume this view before any further mutation of the arguments.
struct Call {
    enum class Kind { STATIC, DIRECT, VIRTUAL, CONSTRUCT };

    Kind kind;
    ir::AstNode const *origin;
    checker::Type const *result;
    checker::Signature const *target;
    Operands arguments;
    checker::Type const *unchecked {};
    ir::Expression const *receiver {};
    checker::Type const *receiverType {};

    static Call From(ir::CallExpression const *expr);
    size_t ArgumentCount() const;
    Argument ArgumentAt(size_t index) const;
};
}  // namespace ark::es2panda::tir

#endif
