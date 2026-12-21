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

#include <array>
#include <variant>

namespace ark::es2panda::checker {
class Checker;
class ObjectType;
class Signature;
class Type;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {
class AssignmentExpression;
class AstNode;
class CallExpression;
class MemberExpression;
class Expression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class LocalVariable;
}

namespace ark::es2panda::public_lib {
struct Context;
}

namespace ark::es2panda::tir {

struct Invocation;

checker::Signature const *PrependParameters(checker::Signature const *source,
                                            Span<varbinder::LocalVariable *const> parameters);

using Operands = Span<ir::Expression const *const>;

// The applied parameter and the declared slot may require distinct conversions.
struct Parameter {
    checker::Type const *type;
    checker::Type const *storage;
};

struct Argument {
    // An omitted argument supplies undefined without manufacturing a literal.
    struct Omitted {};
    // A spread has already produced a container. Unpacked rest operands,
    // including the empty sequence, require a fresh array at this call.
    std::variant<Omitted, ir::Expression const *, Operands> value;
    checker::Type const *parameter;
    checker::Type const *slot;
};

// Operand lowering may change the register layout but must retain the
// selected declaration, dispatch and applied result type.
struct CallSite {
    enum class Kind { STATIC, DIRECT, VIRTUAL, CONSTRUCT };

    Kind kind;
    ir::AstNode const *origin;
    checker::Type const *result;
    checker::Signature const *target;
    checker::Type const *unchecked {};
    // Assignment returns the converted last argument, even when the setter returns void.
    checker::Type const *assignmentType {};

    bool HasReceiver() const
    {
        return kind == Kind::VIRTUAL || kind == Kind::DIRECT;
    }

    size_t ParameterCount() const;
    Parameter ParameterAt(size_t index) const;
};

// Function objects implement the same erased interface that callers invoke.
checker::ObjectType *InvocationInterface(checker::Checker *checker, size_t arity);
checker::Signature const *InvocationEntry(checker::Checker *checker, size_t arity);

// A boxed primitive can expose a static operation on its unboxed value.
// Only a matching complete prototype can replace the selected instance entry.
checker::Signature const *PrimitiveEntry(checker::Checker *checker, ir::CallExpression const *call);

// Returns null until all physical callback arguments are available.
checker::Signature const *ProjectSourceCall(public_lib::Context *ctx, ir::CallExpression const *call);

// LEGACY operands still borrow lowered expressions until their bodies use typed
// operations. Consume this view before any further mutation of the arguments.
struct SourceCall {
    CallSite site;
    Operands arguments;
    ir::Expression const *receiver {};
    checker::Type const *receiverType {};
    Invocation const *invocation {};

    static SourceCall From(ir::CallExpression const *expr);
    Argument ArgumentAt(size_t index) const;
};
// Own the ordered operands of a checked getter or setter while the normal
// call builder or emitter borrows its view.
class AccessorCall {
public:
    AccessorCall(ir::Expression const *access, checker::Signature const *target,
                 ir::AssignmentExpression const *assignment = nullptr);

    static CallSite SetterSite(ir::Expression const *access, ir::AstNode const *origin,
                               checker::Signature const *target, checker::Type const *assignmentType);

    SourceCall View() const;

private:
    CallSite site_;
    std::array<ir::Expression const *, 2U> arguments_ {};
    size_t count_ {};
    ir::MemberExpression const *member_;
};

}  // namespace ark::es2panda::tir

#endif
