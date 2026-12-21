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

#ifndef ES2PANDA_COMPILER_TIR_BUILD_H
#define ES2PANDA_COMPILER_TIR_BUILD_H

#include "compiler/lowering/phase.h"
#include "generated/tokenType.h"
#include "libarkbase/utils/span.h"

#include <cstdint>
#include <string_view>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
class Signature;
class Type;
}

namespace ark::es2panda::ir {
class ClassProperty;
class CallExpression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::tir {
struct CallSite;
struct Value;

// Keep allocation and the operation variant inside the compiler. An
// out-of-tree adapter only needs opaque references to the operands it builds.
class ValueBuilder final {
public:
    ValueBuilder(public_lib::Context *ctx, ir::AstNode const *origin) : ctx_(ctx), origin_(origin) {}

    Value const *Read(varbinder::LocalVariable const *variable, checker::Type const *refinement = nullptr) const;
    Value const *Int32(int32_t value) const;
    Value const *Binary(lexer::TokenType op, Value const *left, Value const *right, checker::Type const *type) const;

private:
    public_lib::Context *ctx_;
    ir::AstNode const *origin_;
};
}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {

void BuildBridgeBody(public_lib::Context *ctx, ir::ScriptFunction *function, checker::Signature const *target);
void BuildInvokeBody(public_lib::Context *ctx, ir::ScriptFunction *function, tir::CallSite site,
                     std::vector<ir::ClassProperty *> const &captures, size_t arity);
void BuildUnsafeCallBodies(public_lib::Context *ctx, ir::ScriptFunction *function, ir::ScriptFunction *arityGetter,
                           checker::Signature const *source, checker::Signature const *invoke,
                           checker::Signature const *packer);
[[nodiscard]] bool BuildFieldAccessorBody(public_lib::Context *ctx, ir::ScriptFunction *function,
                                          ir::ClassProperty *field);
[[nodiscard]] bool BuildFieldConstructorBody(public_lib::Context *ctx, ir::ScriptFunction *function,
                                             std::vector<ir::ClassProperty *> const &fields);
void BuildTypedBody(public_lib::Context *context, ir::ScriptFunction *function);

// A plugin can supply extra leading inputs to a selected binary implementation.
// The source parameters and their substitutions still belong to the checked call.
struct CallPrefix {
    ir::ScriptFunction *caller;
    ir::CallExpression const *call;
    std::vector<std::pair<checker::Type *, tir::Value const *>> inputs;
};

bool AdaptExternalCalls(public_lib::Context *context, Span<CallPrefix const> calls);

class BuildTypedBodies final : public Phase {
public:
    std::string_view Name() const override
    {
        return "BuildTypedBodies";
    }

    bool Perform() override;
};

}  // namespace ark::es2panda::compiler

#endif
