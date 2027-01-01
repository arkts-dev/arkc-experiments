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

#include "checker/types/nullishDomain.h"
#include "compiler/lowering/phase.h"
#include "generated/tokenType.h"
#include "libarkbase/utils/span.h"
#include "util/eheap.h"

#include <cstdint>
#include <functional>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::plugin {
struct CallableKind;
}

namespace ark::es2panda::checker {
class ArrowType;
struct InstanceofCheck;
class Signature;
class Type;
}

namespace ark::es2panda::ir {
class ClassProperty;
class CallExpression;
class Statement;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::tir {
struct ArrayAccess;
struct ArrayAllocation;
struct ArrayCopy;
struct Block;
struct CallSite;
struct Cast;
struct Condition;
struct Constant;
struct EntryLayout;
struct Field;
struct ObjectLiteral;
struct ReferenceGuard;
struct Sequence;
struct StringConcat;
struct Value;

varbinder::LocalVariable *NewLocal(public_lib::Context *ctx, varbinder::Scope *scope, checker::Type const *type);

// Keep allocation and the operation variant inside the compiler. An
// out-of-tree adapter only needs opaque references to the operands it builds.
class ValueBuilder final {
public:
    ValueBuilder(public_lib::Context *ctx, ir::AstNode const *origin) : ctx_(ctx), origin_(origin) {}

    varbinder::LocalVariable *Bind(Block &block, Value const *initializer) const;
    Value const *CreateTemporary(Block &block, Value const *initializer) const;
    Value const *CreateRead(varbinder::LocalVariable const *variable, checker::Type const *refinement = nullptr) const;
    Value const *CreatePhysicalRead(varbinder::LocalVariable const *variable, checker::Type const *refinement,
                                    ReferenceGuard const *guard) const;
    Value const *CreateWrite(varbinder::LocalVariable const *variable, Value const *input, bool postfix = false) const;
    Value const *CreateFieldRead(Field field) const;
    Value const *CreateDefault(checker::Type const *type) const;
    Value const *CreateUninitializedReference(checker::Type const *type) const;
    Value const *CreateTrap() const;

    Value const *CreateConstant(Constant literal) const;
    Value const *CreateInt32(int32_t value) const;
    Value const *CreateBoolean(bool value) const;
    Value const *CreateUndefined() const;
    Value const *CreateUnary(lexer::TokenType op, Value const *input, checker::Type const *type) const;
    Value const *CreateBinary(lexer::TokenType op, Value const *left, Value const *right,
                              checker::Type const *type) const;
    Value const *CreateAdd(Value const *left, Value const *right) const;
    Value const *CreateInstanceOf(Value const *input, checker::Type const *target,
                                  checker::InstanceofCheck const *check = nullptr) const;
    Value const *CreateSourceInstanceOf(Value const *input, checker::Type const *target) const;
    Value const *CreateTypeOf(Value const *input) const;
    Value const *CreateAwait(Value const *input, checker::Type const *type, ReferenceGuard const *guard = nullptr) const;
    Value const *CreateNonNull(Value const *input, checker::Type const *type, checker::NullishDomain domain = {}) const;
    Value const *CreateBigIntToDouble(Value const *input) const;
    Value const *CreateStringConversion(Value const *input, checker::Type const *parameter,
                                        bool objectReceiver = false) const;
    Value const *CreateStringConcat(StringConcat &&text) const;

    Value const *CreateCast(Value const *input, checker::Type const *type) const;
    Value const *CreatePhysicalCast(Cast cast) const;
    Value const *CreateSourceCast(Value const *input, checker::Type const *type) const;
    Value const *CreateConversion(Value const *input, checker::Type const *type) const;
    Value const *CreateConditional(Condition const &condition, Value const *yes, Value const *no,
                                   checker::Type const *type) const;
    Value const *CreateCoalesce(varbinder::Scope *scope, Value const *left, Value const *right,
                                checker::Type const *type) const;
    Value const *CreateSequence(Sequence &&sequence) const;

    Value const *CreateArray(ArrayAllocation array) const;
    Value const *CreateArrayLiteral(checker::Type const *type, ArenaVector<Value const *> &&elements) const;
    Value const *CreateArrayCopy(ArrayCopy copy) const;
    Value const *CreateLength(Value const *array, checker::Type const *view) const;
    Value const *CreateElement(Value const *array, Value const *index, Value const *store = nullptr) const;
    Value const *CreateArrayAccess(ArrayAccess access) const;

    Value const *CreateVirtualCall(checker::Signature const *method, Value const *receiver,
                                   Span<Value const *const> arguments = {}) const;
    Value const *CreateCall(CallSite const &site, ArenaVector<Value const *> &&inputs) const;
    Value const *CreateClosure(checker::Type const *type) const;
    Value const *CreateObjectLiteral(ObjectLiteral &&literal) const;

private:
    template <class Op>
    Value const *Make(Op &&operation) const;

    public_lib::Context *ctx_;
    ir::AstNode const *origin_;
};
}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {

void BuildBridgeBody(public_lib::Context *ctx, ir::ScriptFunction *function, checker::Signature const *target);
void BuildDelegateBody(public_lib::Context *ctx, ir::ScriptFunction *function, varbinder::LocalVariable *field);
void BuildInvokeBody(public_lib::Context *ctx, ir::ScriptFunction *function, tir::CallSite site,
                     std::vector<ir::ClassProperty *> const &captures, size_t arity);
void BuildUnsafeCallBodies(public_lib::Context *ctx, ir::ScriptFunction *function, ir::ScriptFunction *arityGetter,
                           checker::Signature const *source, checker::Signature const *invoke,
                           checker::Signature const *packer);
[[nodiscard]] bool BuildFieldAccessorBody(public_lib::Context *ctx, ir::ScriptFunction *function,
                                          ir::ClassProperty *field);
[[nodiscard]] bool BuildFieldConstructorBody(public_lib::Context *ctx, ir::ScriptFunction *function,
                                             std::vector<ir::ClassProperty *> const &fields);

// A lifted body captures the storage, then applies the same read operation
// at each source use. Reading through a getter at capture time can change
// both the value seen by the closure and which updates it observes.
struct LocalBinding {
    varbinder::LocalVariable const *slot;
    checker::Signature const *getter {};
    // Closures forward the cell itself. Its setter is present only for
    // mutable source storage.
    checker::Signature const *setter {};

    checker::Type *StorageType() const;
    tir::Value const *ReadStorage(tir::ValueBuilder const &values) const;
    checker::Type *Type() const;
    tir::Value const *Read(tir::ValueBuilder const &values) const;
};
using LocalBindings = std::unordered_map<varbinder::Variable const *, LocalBinding>;

ArenaSet<varbinder::Variable *> CapturedLocals(public_lib::Context *ctx, ir::Expression const *source);

struct BodyBuilder;

varbinder::LocalVariable *LexicalReceiver(ir::ScriptFunction const *function);

// Adaptations build a prologue and then emit the checked source into the
// same unpublished body. Only returns from the source need to be wrapped.
class FunctionBody final {
public:
    using ReturnMapper = std::function<tir::Value const *(tir::Value const *)>;
    using Transform = std::function<bool(FunctionBody const &)>;
    struct Parameter {
        varbinder::LocalVariable const *source;
        LocalBinding input;
        bool written {};
    };

    FunctionBody(BodyBuilder const &builder, Span<Parameter const> params, Span<ir::Statement *const> statements);

    public_lib::Context *const ctx;
    tir::ValueBuilder const values;
    Span<varbinder::LocalVariable *const> const leading;
    // Default initializers have run before the transformation observes these values.
    Span<Parameter const> const parameters;
    checker::Type *const result;

    varbinder::LocalVariable *Bind(tir::Value const *initializer) const
    {
        return values.Bind(code_, initializer);
    }

    varbinder::Scope *Scope() const;
    bool Evaluate(tir::Value const *effect) const;
    bool BindReceiver(LocalBinding binding) const;
    bool ReturnIf(tir::Value const *condition, tir::Value const *value) const;
    // A transform can extend the inputs captured by nested bodies with its
    // own locals. These inputs are independent of the public entry signature.
    bool EmitSource(Span<LocalBinding const> parameters = {}, ReturnMapper const &map = {},
                    Span<varbinder::LocalVariable *const> inputs = {}) const;

private:
    BodyBuilder const &builder_;
    tir::Block &code_;
    Span<ir::Statement *const> const statements_;
};

// Transformations are keyed by checked identities. All operands are built in
// their original evaluation context, after the enclosing frame is available.
struct BodyTransforms {
    using Inputs = Span<varbinder::LocalVariable *const>;
    struct Site {
        tir::ValueBuilder values;
        varbinder::Scope *scope;
        Inputs inputs;
    };
    using Arguments = std::function<void(Site const &, ArenaVector<tir::Value const *> &)>;
    struct Argument {
        std::function<tir::Value const *(Site const &, tir::Value const *)> wrap;
        // A non-null function type requests lazy evaluation of the argument.
        checker::ArrowType *thunk {};
    };

    std::unordered_map<plugin::CallableKind const *, std::vector<checker::Type *>> prefixes;
    std::unordered_map<ir::ScriptFunction const *, FunctionBody::Transform> bodies;
    // Entry points can already have explicit parameters supplying the inputs.
    std::unordered_map<ir::ScriptFunction const *, std::vector<varbinder::LocalVariable *>> explicitInputs;
    std::unordered_set<ir::AstNode const *> capturesInputs;
    std::unordered_map<ir::AstNode const *, Arguments> calls;
    // Replace a parameterless static call at its use site, including in lifted bodies.
    std::unordered_map<ir::CallExpression const *, std::function<tir::Value const *(Site const &)>> replacements;
    std::unordered_map<ir::Expression const *, Argument> arguments;

    bool IsThunk(ir::AstNode const *node) const;
    Span<checker::Type *const> Prefix(checker::Signature const *signature) const;
};

[[nodiscard]] bool RegisterTransforms(public_lib::Context *context, std::shared_ptr<BodyTransforms> transforms);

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
