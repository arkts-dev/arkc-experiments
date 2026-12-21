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
#include <functional>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
class ArrowType;
class Signature;
class Type;
}

namespace ark::es2panda::ir {
class ClassProperty;
class CallExpression;
class Statement;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::tir {
struct CallSite;
struct Block;
struct EntryLayout;
struct Value;

varbinder::LocalVariable *NewLocal(public_lib::Context *ctx, varbinder::Scope *scope, checker::Type const *type);

// Keep allocation and the operation variant inside the compiler. An
// out-of-tree adapter only needs opaque references to the operands it builds.
class ValueBuilder final {
public:
    ValueBuilder(public_lib::Context *ctx, ir::AstNode const *origin) : ctx_(ctx), origin_(origin) {}

    Value const *Read(varbinder::LocalVariable const *variable, checker::Type const *refinement = nullptr) const;
    Value const *VirtualCall(checker::Signature const *method, Value const *receiver,
                             Span<Value const *const> arguments = {}) const;
    Value const *Element(Value const *array, Value const *index, Value const *store = nullptr) const;
    Value const *Cast(Value const *input, checker::Type const *type) const;
    Value const *Coalesce(varbinder::Scope *scope, Value const *left, Value const *right,
                          checker::Type const *type) const;
    varbinder::LocalVariable const *Bind(Block &block, Value const *initializer) const;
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

// A projected callback slot may include undefined. The invocation view is
// the single checked arrow constituent, with any other alternative rejected.
checker::ArrowType *PresentCallbackArrow(checker::Checker *checker, checker::Type *slot);

// A lifted body captures the storage, then applies the same read operation
// at each source use. Reading through a getter at capture time can change
// both the value seen by the closure and which updates it observes.
struct LocalBinding {
    varbinder::LocalVariable const *slot;
    checker::Signature const *getter {};
    // The source binding keeps its checked type until layouts are committed.
    checker::Type *projected {};
    // Closures forward the cell itself. Its setter is present only for
    // mutable source storage, never for a projected parameter.
    checker::Signature const *setter {};

    checker::Type *StorageType() const;
    tir::Value const *ReadStorage(tir::ValueBuilder const &values) const;
    checker::Type *Type() const;
    tir::Value const *Read(tir::ValueBuilder const &values) const;
};
using LocalBindings = std::unordered_map<varbinder::Variable const *, LocalBinding>;

struct BodyBuilder;

varbinder::LocalVariable *LexicalReceiver(ir::ScriptFunction const *function);

// Adaptations build a prologue and then emit the checked source into the
// same unpublished body. Only returns from the source need to be wrapped.
class FunctionBody final {
public:
    // Only direct calls without inputs can be substituted by a value.
    using CallReplacements = std::unordered_map<ir::CallExpression const *, tir::Value const *>;
    using ReturnMapper = std::function<tir::Value const *(tir::Value const *)>;
    using Transform = std::function<bool(FunctionBody const &)>;
    struct Parameter {
        varbinder::LocalVariable const *source;
        LocalBinding input;
    };

    FunctionBody(BodyBuilder const &builder, Span<Parameter const> params, Span<ir::Statement *const> statements);

    public_lib::Context *const ctx;
    tir::ValueBuilder const values;
    Span<varbinder::LocalVariable *const> const leading;
    // Default initializers have run before the transformation observes these values.
    Span<Parameter const> const parameters;
    checker::Type *const result;

    varbinder::LocalVariable const *Bind(tir::Value const *initializer) const
    {
        return values.Bind(code_, initializer);
    }

    bool ReturnIf(tir::Value const *condition, tir::Value const *value) const;
    bool EmitSource(Span<LocalBinding const> parameters = {}, ReturnMapper const &map = {},
                    CallReplacements replacements = {}) const;

private:
    BodyBuilder const &builder_;
    tir::Block &code_;
    Span<ir::Statement *const> const statements_;
};

struct CallbackArgument {
    // A cached closure must be read back with the same invocation signature
    // as a newly allocated one, including any leading parameters.
    using Wrapper = std::function<tir::Value const *(tir::Value const *, checker::ArrowType *)>;

    CallbackArgument(size_t index, std::vector<checker::Type *> leading, FunctionBody::Transform transform)
        : index(index), leading(std::move(leading)), transform(std::move(transform))
    {
    }

    CallbackArgument(size_t index, Wrapper wrap, checker::ArrowType *thunk = nullptr)
        : index(index), wrap(std::move(wrap)), thunk(thunk)
    {
    }

    size_t index;
    std::vector<checker::Type *> leading;
    // A projected slot needs a body only when the caller supplies a callback.
    FunctionBody::Transform transform;
    // Wrap the allocation at its original evaluation point, including inside
    // short-circuiting expressions. An empty prefix retains the source ABI.
    Wrapper wrap {};
    // If present, lift the checked argument expression into this zero-argument
    // function. The wrapper receives the closure instead of the eager result.
    checker::ArrowType *thunk {};
};

struct CallAdaptation {
    // The function supplying the added inputs. A call in a nested arrow
    // still evaluates its source arguments in that arrow's lexical scope.
    ir::ScriptFunction *inputOwner;
    ir::CallExpression const *call;
    // A lifted caller's physical parameters exist only during body construction.
    using Inputs = std::vector<std::pair<checker::Type *, tir::Value const *>>;
    std::function<Inputs(Span<varbinder::LocalVariable *const>)> inputs;
    std::vector<CallbackArgument> callbacks;
};

struct FunctionAdaptation {
    ir::ScriptFunction *function;
    std::vector<checker::Type *> leading;
    FunctionBody::Transform transform;
    Span<size_t const> callbackSlots {};
};

// A direct callback argument of an ordinary call. A named reference
// needs only the physical signature. A lambda also supplies its body.
struct ReferenceArgument {
    ir::CallExpression *call;
    CallbackArgument callback;
};

bool AdaptEntries(public_lib::Context *context, Span<CallAdaptation const> calls,
                  Span<FunctionAdaptation const> functions, Span<ReferenceArgument const> references);

void BuildTypedBody(public_lib::Context *context, ir::ScriptFunction *function);

class BuildTypedBodies final : public Phase {
public:
    explicit BuildTypedBodies(std::string_view name = "BuildTypedBodies") : name_(name) {}

    std::string_view Name() const override
    {
        return name_;
    }

    bool Perform() override;

private:
    std::string_view name_;
};

}  // namespace ark::es2panda::compiler

#endif
