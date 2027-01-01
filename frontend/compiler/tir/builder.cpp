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

#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"
#include "varbinder/variable.h"

#include <type_traits>
#include <utility>

namespace ark::es2panda::tir {

template <class Op>
static checker::Type const *ResultType(Op const &op)
{
    auto storage = [](varbinder::LocalVariable const *slot) { return slot == nullptr ? nullptr : slot->TsType(); };
    if constexpr (std::is_same_v<Op, LocalRead>) {
        return op.refinement != nullptr ? op.refinement : storage(op.variable);
    } else if constexpr (std::is_same_v<Op, Field>) {
        return op.type != nullptr ? op.type : storage(op.variable);
    } else if constexpr (std::is_same_v<Op, LocalWrite>) {
        return storage(op.variable);
    } else if constexpr (std::is_same_v<Op, Sequence>) {
        return op.result == nullptr ? nullptr : op.result->Type();
    } else if constexpr (std::is_same_v<Op, Call>) {
        return op.site.assignmentType != nullptr ? op.site.assignmentType : op.site.result;
    } else {
        return op.type;
    }
}

template <class Op>
Value const *ValueBuilder::Make(Op &&operation) const
{
    ES2PANDA_ASSERT(origin_ != nullptr);
    using Storage = Value::Storage<std::decay_t<Op>>;
    auto *value = ctx_->Allocator()->New<Storage>(origin_, ResultType(operation), std::forward<Op>(operation));
    ctx_->allocatedValues.Add(1, sizeof(Storage), sizeof(Storage));
    ctx_->GetChecker()->Types().CheckType(value->Type());
    return value;
}

varbinder::LocalVariable *NewLocal(public_lib::Context *ctx, varbinder::Scope *scope, checker::Type const *type)
{
    auto *slot = ctx->Allocator()->New<varbinder::LocalVariable>(varbinder::VariableFlags::LOCAL);
    slot->SetScope(scope);
    // A binder slot still stores Type *, even for a borrowed checked type.
    slot->SetTsType(const_cast<checker::Type *>(type));
    return slot;
}

varbinder::LocalVariable *ValueBuilder::Bind(Block &block, Value const *initializer) const
{
    auto *slot = NewLocal(ctx_, block.scope, initializer->Type());
    block.statements.emplace_back(Evaluate {initializer, slot});
    return slot;
}

Value const *ValueBuilder::CreateTemporary(Block &block, Value const *initializer) const
{
    return CreateRead(Bind(block, initializer));
}

Value const *ValueBuilder::CreateRead(varbinder::LocalVariable const *variable, checker::Type const *refinement) const
{
    ES2PANDA_ASSERT(variable != nullptr);
    return Make(LocalRead {variable, refinement});
}

Value const *ValueBuilder::CreatePhysicalRead(varbinder::LocalVariable const *variable, checker::Type const *refinement,
                                              ReferenceGuard const *guard) const
{
    ES2PANDA_ASSERT(variable != nullptr);
    return Make(LocalRead {variable, refinement, guard});
}

Value const *ValueBuilder::CreateWrite(varbinder::LocalVariable const *variable, Value const *input, bool postfix) const
{
    ES2PANDA_ASSERT(variable != nullptr && input != nullptr);
    return Make(LocalWrite {variable, input, postfix});
}

Value const *ValueBuilder::CreateFieldRead(Field field) const
{
    ES2PANDA_ASSERT(field.variable != nullptr);
    return Make(field);
}

Value const *ValueBuilder::CreateDefault(checker::Type const *type) const
{
    return Make(DefaultValue {type});
}

Value const *ValueBuilder::CreateUninitializedReference(checker::Type const *type) const
{
    ES2PANDA_ASSERT(type->IsReferenceType());
    return Make(UninitializedReference {type});
}

Value const *ValueBuilder::CreateTrap() const
{
    return Make(Trap {ctx_->GetChecker()->GlobalNeverType()});
}

Value const *ValueBuilder::CreateVirtualCall(checker::Signature const *method, Value const *receiver,
                                             Span<Value const *const> arguments) const
{
    if (method == nullptr || !method->HasFunction() || method->HasSignatureFlag(checker::SignatureFlags::STATIC) ||
        method->HasRestParameter() || method->MinArgCount() > arguments.Size() ||
        method->ArgCount() < arguments.Size() || receiver == nullptr || method->Owner() == nullptr) {
        return nullptr;
    }
    auto *relation = ctx_->GetChecker()->Relation();
    // The selected signature carries the applied parameters and result.
    // Its owner is still the class declaring the physical entry.
    if (!relation->IsRuntimeSubtypeOf(receiver->Type(), method->Owner())) {
        return nullptr;
    }
    ArenaVector<Value const *> inputs(ctx_->Allocator()->Adapter());
    inputs.reserve(arguments.Size() + 1U);
    inputs.push_back(receiver);
    for (size_t i = 0; i < arguments.Size(); ++i) {
        auto *input = arguments[i];
        if (input == nullptr ||
            !relation->IsSubtypeOf(ctx_->GetChecker()->MaybeBoxType(input->Type()), method->Params()[i]->TsType())) {
            return nullptr;
        }
        inputs.push_back(input);
    }
    CallSite site {CallSite::Kind::VIRTUAL, origin_, method->ReturnType(), method};
    return CreateCall(site, std::move(inputs));
}

Value const *ValueBuilder::CreateCall(CallSite const &site, ArenaVector<Value const *> &&inputs) const
{
    ES2PANDA_ASSERT(site.target != nullptr && site.result != nullptr);
    ctx_->GetChecker()->Types().CheckDomain(site.target->Domain());
    return Make(Call {site, std::move(inputs), site.IsPrimitiveCast()});
}

Value const *ValueBuilder::CreateClosure(checker::Type const *type) const
{
    return Make(ClosureAllocation {type});
}

Value const *ValueBuilder::CreateObjectLiteral(ObjectLiteral &&literal) const
{
    return Make(std::move(literal));
}

Value const *ValueBuilder::CreateArray(ArrayAllocation array) const
{
    ES2PANDA_ASSERT(array.length != nullptr);
    return Make(array);
}

Value const *ValueBuilder::CreateArrayLiteral(checker::Type const *type, ArenaVector<Value const *> &&elements) const
{
    return Make(ArrayLiteral {type, std::move(elements)});
}

Value const *ValueBuilder::CreateArrayCopy(ArrayCopy copy) const
{
    if (copy.calls != nullptr) {
        copy.calls = ctx_->Allocator()->New<ArrayCopy::Calls>(*copy.calls);
    }
    return Make(copy);
}

Value const *ValueBuilder::CreateLength(Value const *array, checker::Type const *view) const
{
    return CreateArrayAccess({array, view, ctx_->GetChecker()->GlobalIntType(), ArrayAccess::Length {}});
}

Value const *ValueBuilder::CreateArrayAccess(ArrayAccess access) const
{
    ES2PANDA_ASSERT(access.receiver != nullptr && access.arrayType != nullptr);
    return Make(access);
}

Value const *ValueBuilder::CreateElement(Value const *array, Value const *index, Value const *store) const
{
    if (array == nullptr || !array->Type()->IsArrayType() || index == nullptr ||
        !ArrayAccess::IsIndexType(index->Type())) {
        return nullptr;
    }
    auto *type = array->Type();
    auto *element = ArrayElementType(ctx_->GetChecker(), type);
    if (store == nullptr) {
        return CreateArrayAccess({array, type, element, ArrayAccess::Element {index}});
    }
    if (type->HasTypeFlag(checker::TypeFlag::READONLY) ||
        !ctx_->GetChecker()->Relation()->IsSubtypeOf(store->Type(), element)) {
        return nullptr;
    }
    return CreateArrayAccess({array, type, store->Type(), ArrayAccess::Store {index, store}});
}

Value const *ValueBuilder::CreateCast(Value const *input, checker::Type const *type) const
{
    if (input == nullptr || type == nullptr || !input->Type()->IsReferenceType() || !type->IsReferenceType()) {
        return nullptr;
    }
    return CreateConversion(input, type);
}

Value const *ValueBuilder::CreateConversion(Value const *input, checker::Type const *type) const
{
    ES2PANDA_ASSERT(input != nullptr && type != nullptr);
    return Make(Cast {input, type});
}

Value const *ValueBuilder::CreateSourceCast(Value const *input, checker::Type const *type) const
{
    return Make(Cast {input, type, Cast::Mode::SOURCE_ASSERTION});
}

Value const *ValueBuilder::CreatePhysicalCast(Cast cast) const
{
    ES2PANDA_ASSERT(cast.guard != nullptr && cast.guard->target == cast.type);
    return Make(cast);
}

Value const *ValueBuilder::CreateConditional(Condition const &condition, Value const *yes, Value const *no,
                                             checker::Type const *type) const
{
    ES2PANDA_ASSERT(yes != nullptr && no != nullptr);
    return Make(Conditional {condition, yes, no, type});
}

Value const *ValueBuilder::CreateSequence(Sequence &&sequence) const
{
    ES2PANDA_ASSERT(sequence.result != nullptr);
    return Make(std::move(sequence));
}

Value const *ValueBuilder::CreateCoalesce(varbinder::Scope *scope, Value const *left, Value const *right,
                                          checker::Type const *resultType) const
{
    if (left == nullptr || right == nullptr || resultType == nullptr) {
        return nullptr;
    }
    auto *checker = ctx_->GetChecker();
    auto *type = left->Type();
    auto *allocator = ctx_->Allocator();
    Sequence sequence {allocator};
    auto &steps = sequence.code.statements;
    if (type->IsVoidType() || checker->Relation()->IsNullishOnly(type)) {
        steps.emplace_back(Evaluate {left});
        sequence.result = right;
        return CreateSequence(std::move(sequence));
    }

    // Test the value produced by the left operand once. A getter, a captured
    // slot or a state read may return a different value on a second access.
    auto *slot = NewLocal(ctx_, scope, type);
    steps.emplace_back(Evaluate {left, slot});
    auto *present = CreateRead(slot, checker->GetNonNullishType(slot->TsType()));
    Condition test {origin_, Condition::Predicate {Condition::Kind::IS_NOT_NULLISH, CreateRead(slot)}};
    sequence.result = CreateConditional(test, present, right, resultType);
    return CreateSequence(std::move(sequence));
}

Value const *ValueBuilder::CreateConstant(Constant literal) const
{
    ES2PANDA_ASSERT(literal.type != nullptr);
    return Make(literal);
}

Value const *ValueBuilder::CreateInt32(int32_t value) const
{
    return CreateConstant({ctx_->GetChecker()->GlobalIntType(), static_cast<int64_t>(value)});
}

Value const *ValueBuilder::CreateBoolean(bool value) const
{
    return CreateConstant({ctx_->GetChecker()->GlobalBooleanType(), value});
}

Value const *ValueBuilder::CreateUndefined() const
{
    return CreateConstant({ctx_->GetChecker()->GlobalUndefinedType(), std::monostate {}});
}

Value const *ValueBuilder::CreateUnary(lexer::TokenType op, Value const *input, checker::Type const *type) const
{
    return Make(Unary {op, input, type});
}

Value const *ValueBuilder::CreateBinary(lexer::TokenType op, Value const *left, Value const *right,
                                        checker::Type const *type) const
{
    ES2PANDA_ASSERT(left != nullptr && right != nullptr);
    return Make(Arithmetic {op, left, right, type});
}

Value const *ValueBuilder::CreateAdd(Value const *left, Value const *right) const
{
    auto *checker = ctx_->GetChecker();
    if (left == nullptr || right == nullptr) {
        return nullptr;
    }
    auto *type = checker->MaybeUnboxType(left->Type());
    if (!type->IsIntType() || !checker->MaybeUnboxType(right->Type())->IsIntType()) {
        return nullptr;
    }
    return CreateBinary(lexer::TokenType::PUNCTUATOR_PLUS, left, right, type);
}

Value const *ValueBuilder::CreateInstanceOf(Value const *input, checker::Type const *target,
                                            checker::InstanceofCheck const *check) const
{
    return Make(InstanceOf {input, target, ctx_->GetChecker()->GlobalBooleanType(), check});
}

Value const *ValueBuilder::CreateSourceInstanceOf(Value const *input, checker::Type const *target) const
{
    // Checked expressions retain their boxed result until representation lowering.
    return Make(InstanceOf {input, target, ctx_->GetChecker()->GlobalBooleanBuiltinType()});
}

Value const *ValueBuilder::CreateTypeOf(Value const *input) const
{
    return Make(TypeOf {input, ctx_->GetChecker()->GlobalBuiltinStringType()});
}

Value const *ValueBuilder::CreateAwait(Value const *input, checker::Type const *type, ReferenceGuard const *guard) const
{
    return Make(Await {input, type, guard});
}

Value const *ValueBuilder::CreateNonNull(Value const *input, checker::Type const *type, checker::NullishDomain domain) const
{
    return Make(NonNull {input, type, domain});
}

Value const *ValueBuilder::CreateBigIntToDouble(Value const *input) const
{
    return Make(BigIntToDouble {input, ctx_->GetChecker()->GlobalDoubleType()});
}

Value const *ValueBuilder::CreateStringConversion(Value const *input, checker::Type const *parameter,
                                                  bool objectReceiver) const
{
    return Make(StringConversion {input, parameter, ctx_->GetChecker()->GlobalBuiltinStringType(), objectReceiver});
}

Value const *ValueBuilder::CreateStringConcat(StringConcat &&text) const
{
    return Make(std::move(text));
}

}  // namespace ark::es2panda::tir
