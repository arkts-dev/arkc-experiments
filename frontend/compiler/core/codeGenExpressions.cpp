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

#include "assembler/mangling.h"
#include "checker/checker.h"
#include "checker/typeErasure.h"
#include "checker/typeNarrowing.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "codeGen-inl.h"  // IWYU pragma: keep; MoveImmediateToRegister template definitions.
#include "compiler/base/catchTable.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/controlFlowContext.h"
#include "compiler/core/emitter.h"
#include "compiler/core/regScope.h"
#include "compiler/tir/call.h"
#include "compiler/tir/stringConcat.h"
#include "compiler/tir/value.h"
#include "generated/isa.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/base/templateElement.h"
#include "ir/ets/module.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "libarkbase/compat/macros.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/variable.h"

#include <cmath>
#include <string_view>
#include <type_traits>
#include <utility>
#include <vector>

namespace ark::es2panda::compiler {

static inline bool IsWidePrimitiveType(checker::Type const *type)
{
    return type->IsLongType() || type->IsDoubleType();
}

static inline void AssertAccumulatorValueMaterialized(CodeGen const *etsg)
{
    [[maybe_unused]] auto const *const accType = etsg->GetAccumulatorType();
    ES2PANDA_ASSERT(accType != nullptr);
    ES2PANDA_ASSERT(!accType->IsVoidType());
}

CodeGen::CodeGen(SArenaAllocator *allocator, RegSpiller *spiller, public_lib::Context *context,
                 std::tuple<varbinder::FunctionScope *, ProgramElement *, AstCompiler *> toCompile) noexcept
    : astCompiler_(std::get<AstCompiler *>(toCompile)),
      allocator_(allocator),
      context_(context),
      debugInfo_(allocator_),
      topScope_(std::get<varbinder::FunctionScope *>(toCompile)),
      scope_(topScope_),
      rootNode_(scope_->Node()),
      insns_(allocator_->Adapter()),
      catchList_(allocator_->Adapter()),
      typeMap_(allocator_->Adapter()),
      localRegs_(allocator_->Adapter()),
      programElement_(std::get<ProgramElement *>(toCompile)),
      scopeInsnRanges_(allocator->Adapter()),
      sa_(this),
      ra_(this, spiller),
      rra_(this, spiller),
      containingObjectType_(util::Helpers::GetContainingObjectType(RootNode()))
{
    astCompiler_->SetCodeGen(this);
    const auto *emissionProgram = context->parserProgram;
    if (context->config->options->GetCompilationMode() == CompilationMode::SIMULTANEOUS_INCREMENTAL) {
        emissionProgram = topScope_->DeclaringProgram();
    }
    dependencies_ = Emitter()->DependenciesForProgram(emissionProgram);
    FunctionCompiler::Compile(this);
}

static bool IsNegativeZeroUnaryLiteral(const ir::AstNode *node)
{
    if (node == nullptr || !node->IsUnaryExpression()) {
        return false;
    }
    auto *const unary = node->AsUnaryExpression();
    if (unary->OperatorType() != lexer::TokenType::PUNCTUATOR_MINUS || !unary->Argument()->IsNumberLiteral()) {
        return false;
    }
    const auto *const literal = unary->Argument()->AsNumberLiteral();
    return literal->Number().CanGetValue<int64_t>() && literal->Number().GetValue<int64_t>() == 0;
}

void CodeGen::SetAccumulatorType(const checker::Type *type)
{
    SetVRegType(acc_, type);
}

const checker::Type *CodeGen::GetAccumulatorType() const
{
    return GetVRegType(acc_);
}

void CodeGen::CompileAndCheck(const ir::Expression *expr)
{
    // NOTE: vpukhov. bad accumulator type leads to terrible bugs in codegen
    // make exact types match mandatory
    Compile(expr);

    auto const *const accType = GetAccumulatorType();
    auto const *const exprType = expr->TsType();

    if (Checker()->Relation()->IsIdenticalTo(accType, exprType)) {
        return;
    }

    if (exprType->IsTupleType() &&
        Checker()->Relation()->IsIdenticalTo(accType, exprType->AsTupleType()->GetWrapperType())) {
        return;
    }

    ES2PANDA_ASSERT(accType != nullptr);
    ASSERT_PRINT(false, std::string("Type mismatch after Expression::Compile: ") +
                            checker::TypePrinter::ToString(accType) + " instead of " +
                            checker::TypePrinter::ToString(exprType));
}

const checker::Checker *CodeGen::Checker() const noexcept
{
    return Context()->GetChecker();
}

const checker::Type *CodeGen::ReturnType() const noexcept
{
    return RootNode()->AsScriptFunction()->Signature()->ReturnType();
}

bool CodeGen::IsAsync() const noexcept
{
    /*
     * NOTE(knazarov): here, IsDeclaredAsync is needed
     * for compatibility with existing logic
     */
    return RootNode()->AsScriptFunction()->IsDeclaredAsync();
}

const checker::ObjectType *CodeGen::ContainingObjectType() const noexcept
{
    return containingObjectType_;
}

Emitter *CodeGen::Emitter() const
{
    return Context()->emitter;
}

VReg &CodeGen::Acc() noexcept
{
    return acc_;
}

VReg CodeGen::Acc() const noexcept
{
    return acc_;
}

void CodeGen::ApplyConversionAndStoreAccumulator(const ir::AstNode *const node, const VReg vreg,
                                                 const checker::Type *const targetType)
{
    ApplyConversion(node, targetType);
    StoreAccumulator(node, vreg);
}

template <typename Short, typename General, typename Range>
IRNode *CodeGen::EmitCallInstruction(const ir::AstNode *node, util::StringView name, VReg first, size_t count)
{
    switch (count) {
        case 0:
            return Ra().Emit<Short, 0>(node, name, dummyReg_, dummyReg_);
        case 1:
            return Ra().Emit<Short, 1>(node, name, first, dummyReg_);
        case 2:
            return Ra().Emit<Short>(node, name, first, first - 1U);
        case 3:
            return Ra().Emit<General, 3>(node, name, first, first - 1U, first - 2U, dummyReg_);
        case 4:
            return Ra().Emit<General>(node, name, first, first - 1U, first - 2U, first - 3U);
        default:
            return Rra().Emit<Range>(node, first, count, name, first);
    }
}

static bool IsPrimitiveCast(tir::CallSite const &site)
{
    if (site.kind != tir::CallSite::Kind::STATIC || site.target->ArgCount() != 1 || site.target->HasRestParameter() ||
        !site.target->HasFunction() || !site.target->Params().front()->TsType()->IsPrimitiveType() ||
        !site.target->Owner()->IsBoxedPrimitive()) {
        return false;
    }
    auto name = site.target->Function()->Id()->Name();
    return name == Signatures::BYTE_CAST || name == Signatures::SHORT_CAST || name == Signatures::INT_CAST ||
           name == Signatures::LONG_CAST || name == Signatures::FLOAT_CAST || name == Signatures::DOUBLE_CAST ||
           name == Signatures::CHAR_CAST;
}

static void EmitPrimitiveCast(CodeGen *codegen, ir::AstNode const *origin, checker::Type const *result)
{
    if (!codegen->GetAccumulatorType()->IsNeverType()) {
        TargetTypeContext context(codegen, nullptr);
        codegen->ApplyCast(origin, result);
        codegen->SetAccumulatorType(result);
    }
}

static void StoreOmittedArgument(CodeGen *codegen, ir::AstNode const *origin, VReg destination)
{
    codegen->LoadAccumulatorUndefined(origin);
    codegen->StoreAccumulator(origin, destination);
}

void CodeGen::CopyAssignedBigInt(ir::AstNode const *origin, ir::Expression const *value)
{
    if (value->TsType()->IsBigIntType()) {
        auto source = MoveAccToReg(origin);
        CreateBigIntObject(origin, source, Signatures::BUILTIN_BIGINT_CTOR_BIGINT);
    }
}

void CodeGen::EmitCall(tir::SourceCall const &call, std::optional<VReg> receiver)
{
    ES2PANDA_ASSERT(!receiver || (call.site.HasReceiver() && call.receiver == nullptr));
    if (IsPrimitiveCast(call.site)) {
        auto *operand = call.arguments[0];
        Compile(operand);
        return EmitPrimitiveCast(this, operand, call.site.result);
    }
    auto const &site = call.site;
    auto *node = site.origin;
    RegScope scope(this);
    auto first = NextReg();
    auto *invoke = call.invocation;
    auto *source = invoke != nullptr ? invoke->source : site.target;
    ES2PANDA_ASSERT(call.arguments.Size() >= source->MinArgCount());
    ES2PANDA_ASSERT(source->HasRestParameter() || call.arguments.Size() <= source->ArgCount());
    bool const hasReceiver = site.HasReceiver();
    if (hasReceiver) {
        auto dest = AllocReg();
        RegScope temps(this);
        if (receiver) {
            LoadAccumulator(node, *receiver);
        } else if (call.receiver == nullptr) {
            LoadThis(node);
        } else {
            Compile(call.receiver);
            if (GetAccumulatorType()->IsNeverType()) {
                return;
            }
            ApplyConversion(call.receiver, call.receiverType);
            SetAccumulatorType(call.receiverType);
        }
        StoreAccumulator(node, dest);
    }

    // Only the argument registers survive each operand. Range calls require
    // contiguous registers even when computing an argument allocates temporaries.
    auto inputs = NextReg();
    const auto count = invoke != nullptr ? source->InvocationArity() : site.ParameterCount();
    bool const spreadTuple = invoke != nullptr && !source->HasOpenRest() && source->HasRestParameter() &&
                             call.arguments.Size() > source->ArgCount() &&
                             call.arguments[source->ArgCount()]->IsSpreadElement();
    const auto direct = spreadTuple ? source->ArgCount() : count;
    for (size_t i = 0; i < direct; ++i) {
        auto dest = AllocReg();
        RegScope temps(this);
        auto arg = call.ArgumentAt(i);
        if (std::holds_alternative<tir::Argument::Omitted>(arg.value)) {
            ES2PANDA_ASSERT(arg.slot->IsReferenceType() &&
                            Checker()->Relation()->IsSubtypeOf(Checker()->GlobalUndefinedType(), arg.parameter));
            StoreOmittedArgument(this, node, dest);
            continue;
        }
        TargetTypeContext context(this, arg.parameter);
        auto *origin = node;
        if (auto *elements = std::get_if<tir::Operands>(&arg.value)) {
            EmitArray(node, arg.parameter, *elements);
        } else {
            auto *value = std::get<ir::Expression const *>(arg.value);
            Compile(value);
            if (GetAccumulatorType()->IsNeverType()) {
                return;
            }
            ApplyConversion(value, arg.parameter);
            if (site.assignmentType != nullptr && i + 1U == count) {
                CopyAssignedBigInt(node, value);
            }
            origin = value;
        }
        // The verifier sees the declaration slot even when substitution
        // changes its source type, e.g. NonNullable<T> passed to an erased T.
        if (arg.slot != arg.parameter && arg.slot->IsReferenceType()) {
            ApplyConversion(origin, arg.slot);
        }
        StoreAccumulator(origin, dest);
    }

    if (spreadTuple) {
        auto *tuple = call.arguments[direct]->AsSpreadElement()->Argument();
        // Allocate consecutive range slots, then evaluate the spread once,
        // including a spread of the empty tuple.
        for (size_t i = direct; i < count; ++i) {
            static_cast<void>(AllocReg());
        }
        RegScope temps(this);
        Compile(tuple);
        if (GetAccumulatorType()->IsNeverType()) {
            return;
        }
        auto tupleReceiver = MoveAccToReg(tuple);
        size_t index = direct;
        for (auto *field : invoke->tupleFields) {
            LoadField(tuple, field, tupleReceiver);
            ApplyReadType(tuple, GetAccumulatorType(), field->TsType());
            StoreAccumulator(tuple, inputs - index++);
        }
    }
    if (invoke != nullptr && count >= checker::GlobalTypesHolder::FUNCTION_N_ARITY) {
        PackFunctionArguments(node, inputs, count, invoke->array);
    }
    EmitInvocation(site, first, site.ParameterCount() + static_cast<size_t>(hasReceiver));
}

void CodeGen::PackFunctionArguments(ir::AstNode const *origin, VReg first, size_t count, checker::Type const *arrayType)
{
    auto array = AllocReg();
    auto offset = AllocReg();
    LoadNumber(origin, checker::TypeFlag::INT, static_cast<int32_t>(count));
    StoreAccumulator(origin, offset);
    NewArray(origin, array, offset, arrayType);
    for (size_t i = 0; i < count; ++i) {
        LoadNumber(origin, checker::TypeFlag::INT, static_cast<int32_t>(i));
        StoreAccumulator(origin, offset);
        LoadAccumulator(origin, first - i);
        StoreArrayElement(origin, array, offset, Checker()->GlobalAnyType());
    }
    LoadAccumulator(origin, array);
    StoreAccumulator(origin, first);
}

void CodeGen::EmitConstant(const ir::AstNode *node, tir::Constant const &constant)
{
    auto const &data = constant.data;
    if (auto *integer = std::get_if<int64_t>(&data)) {
        LoadNumber(node, checker::Checker::TypeKind(constant.type), *integer);
    } else if (auto *real = std::get_if<double>(&data)) {
        LoadNumber(node, checker::Checker::TypeKind(constant.type), *real);
    } else if (auto *text = std::get_if<util::StringView>(&data)) {
        LoadAccumulatorString(node, *text);
    } else if (auto *character = std::get_if<char16_t>(&data)) {
        LoadAccumulatorChar(node, *character);
    } else if (auto *boolean = std::get_if<bool>(&data)) {
        LoadAccumulatorBoolean(node, *boolean);
    } else if (auto *reflected = std::get_if<checker::Type const *>(&data)) {
        EmitLdaType(node, checker::RuntimeTypeQuery((*reflected)->Domain()).GetForEmission(*reflected).name);
        SetAccumulatorType(constant.type);
    } else if (auto *token = std::get_if<tir::Constant::ClassToken>(&data)) {
        EmitLdaType(node, token->name);
        SetAccumulatorType(constant.type);
    } else if (constant.type->IsNullType()) {
        LoadAccumulatorNull(node);
    } else {
        ES2PANDA_ASSERT(constant.type->IsUndefinedType());
        LoadAccumulatorUndefined(node);
    }
}

bool CodeGen::EmitCondition(tir::Condition const &condition, Label *target, bool branchOnTrue)
{
    RegScope scope(this);
    bool const onTrue = branchOnTrue != condition.negated;
    using Logical = tir::Condition::Logical;
    if (auto *logical = std::get_if<Logical>(&condition.operation)) {
        // OR skips its right operand on true, AND on false. The skip edge
        // either reaches the requested target or falls through past the right.
        bool const skipOnTrue = logical->op == Logical::Op::OR;
        auto *skip = skipOnTrue == onTrue ? target : AllocLabel();
        if (!EmitCondition(*logical->left, skip, skipOnTrue)) {
            return false;
        }
        EmitCondition(*logical->right, target, onTrue);
        if (skip != target) {
            SetLabel(condition.origin, skip);
        }
        return true;
    }
    if (auto *comparison = std::get_if<tir::Comparison>(&condition.operation)) {
        auto emit = [&](tir::Value const &operand) {
            EmitValue(operand);
            auto *type = GetAccumulatorType();
            if (type->IsNeverType()) {
                return false;
            }
            // The mixed Long/Double comparator needs the unrounded integer.
            if (!comparison->type->IsReferenceType() && type != comparison->type &&
                !(type->IsLongType() && comparison->type->IsDoubleType())) {
                ApplyCast(operand.origin, comparison->type);
            }
            return true;
        };
        if (!emit(*comparison->left)) {
            return false;
        }
        auto lhs = MoveAccToReg(comparison->left->origin);
        if (!emit(*comparison->right)) {
            return false;
        }
        TargetTypeContext width(this, comparison->type);
        // Inverting a relational operator would change its result for NaN.
        auto *ifFalse = onTrue ? AllocLabel() : target;
        Condition(condition.origin, comparison->op, lhs, ifFalse);
        if (onTrue) {
            Branch(condition.origin, target);
            SetLabel(condition.origin, ifFalse);
        }
        return true;
    }
    auto const &predicate = std::get<tir::Condition::Predicate>(condition.operation);
    EmitValue(*predicate.operand);
    if (GetAccumulatorType()->IsNeverType()) {
        return false;
    }
    using Kind = tir::Condition::Kind;
    switch (predicate.kind) {
        case Kind::TRUTHY:
            if (onTrue) {
                BranchConditionalIfTrue(condition.origin, target);
            } else {
                BranchConditionalIfFalse(condition.origin, target);
            }
            break;
        case Kind::IS_NOT_NULLISH:
            if (onTrue) {
                BranchIfNotNullish(condition.origin, target);
            } else {
                BranchIfNullish(condition.origin, target);
            }
            break;
    }
    return true;
}

static void EmitConditional(CodeGen *codegen, ir::AstNode const *origin, tir::Conditional const &conditional)
{
    auto const &condition = conditional.condition;
    auto *ifFalse = codegen->AllocLabel();
    auto *end = codegen->AllocLabel();
    if (!codegen->EmitCondition(condition, ifFalse)) {
        return;
    }
    {
        RegScope scope(codegen);
        codegen->EmitValue(*conditional.consequent);
        if (!codegen->GetAccumulatorType()->IsNeverType()) {
            codegen->Branch(origin, end);
        }
    }
    codegen->SetLabel(origin, ifFalse);
    {
        RegScope scope(codegen);
        codegen->EmitValue(*conditional.alternate);
    }
    codegen->SetLabel(origin, end);
    codegen->SetAccumulatorType(conditional.type);
}

static void EmitArrayAccess(CodeGen *codegen, ir::AstNode const *origin, tir::ArrayAccess const &array)
{
    RegScope scope(codegen);
    codegen->EmitValue(*array.receiver);
    if (codegen->GetAccumulatorType()->IsNeverType()) {
        return;
    }
    codegen->SetAccumulatorType(array.arrayType);
    auto receiver = codegen->MoveAccToReg(array.receiver->origin);
    if (auto *read = std::get_if<tir::ArrayAccess::Element>(&array.operation)) {
        codegen->EmitValue(*read->index);
        if (!codegen->GetAccumulatorType()->IsNeverType()) {
            codegen->LoadArrayElement(origin, receiver, array.type, read->unchecked);
        }
        return;
    }
    if (auto *store = std::get_if<tir::ArrayAccess::Store>(&array.operation)) {
        codegen->EmitValue(*store->index);
        if (codegen->GetAccumulatorType()->IsNeverType()) {
            return;
        }
        auto index = codegen->MoveAccToReg(store->index->origin);
        codegen->EmitValue(*store->value);
        if (!codegen->GetAccumulatorType()->IsNeverType()) {
            auto *element = tir::ArrayElementType(codegen->Checker(), array.arrayType);
            codegen->StoreArrayElement(origin, receiver, index, element);
        }
        return;
    }
    codegen->LoadArrayLength(origin, receiver);
}

void CodeGen::EmitEvaluation(tir::Evaluate const &statement)
{
    auto *local = std::get_if<varbinder::LocalVariable *>(&statement.destination);
    if (local != nullptr && (*local)->Declaration() == nullptr) {
        // Source locals are allocated on scope entry. Reserve an unnamed
        // slot in the block before opening the initializer's temporary scope.
        AllocateLocal(*local);
    }
    RegScope scope(this);
    auto *field = std::get_if<tir::Field>(&statement.destination);
    VReg receiver;
    if (field != nullptr && field->receiver != nullptr) {
        EmitValue(*field->receiver);
        if (GetAccumulatorType()->IsNeverType()) {
            return;
        }
        receiver = MoveAccToReg(field->receiver->origin);
    }
    EmitValue(*statement.value);
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    if (field != nullptr) {
        StoreField(statement.value->origin, field->variable, receiver);
    } else if (local != nullptr) {
        auto *decl = (*local)->Declaration();
        StoreAccumulator(decl != nullptr ? decl->Node() : statement.value->origin, RegisterFor(*local));
    }
}

void CodeGen::EmitValue(tir::Value const &value)
{
    if (auto *sequence = std::get_if<tir::Sequence>(&value.operation)) {
        LocalRegScope scope(this, sequence->scope != nullptr ? sequence->scope : scope_);
        for (auto const &step : sequence->steps) {
            EmitEvaluation(step);
            if (GetAccumulatorType()->IsNeverType()) {
                return;
            }
        }
        return EmitValue(*sequence->result);
    }
    if (auto *constant = std::get_if<tir::Constant>(&value.operation)) {
        return EmitConstant(value.origin, *constant);
    }
    if (std::holds_alternative<tir::Trap>(value.operation)) {
        return EmitNeverError(value.origin);
    }
    if (auto *initial = std::get_if<tir::DefaultValue>(&value.operation)) {
        LoadDefaultValue(value.origin, initial->type);
        return;
    }
    if (auto *read = std::get_if<tir::LocalRead>(&value.operation)) {
        LoadAccumulator(value.origin, RegisterFor(read->variable));
        ApplyReadType(value.origin, read->variable->TsType(), value.Type());
        return;
    }
    if (auto *write = std::get_if<tir::LocalWrite>(&value.operation)) {
        RegScope scope(this);
        auto slot = RegisterFor(write->variable);
        VReg previous;
        if (write->postfix) {
            LoadAccumulator(value.origin, slot);
            previous = MoveAccToReg(value.origin);
        }
        EmitValue(*write->value);
        if (!GetAccumulatorType()->IsNeverType()) {
            StoreAccumulator(value.origin, slot);
            if (write->postfix) {
                LoadAccumulator(value.origin, previous);
            }
        }
        return;
    }
    if (auto *read = std::get_if<tir::Field>(&value.operation)) {
        if (read->receiver == nullptr) {
            LoadField(value.origin, read->variable);
            return ApplyReadType(value.origin, GetAccumulatorType(), read->type);
        }
        RegScope scope(this);
        auto const &receiver = *read->receiver;
        VReg reg;
        if (auto *local = std::get_if<tir::LocalRead>(&receiver.operation); local != nullptr && local->refinement == nullptr) {
            reg = RegisterFor(local->variable);
        } else {
            EmitValue(receiver);
            if (GetAccumulatorType()->IsNeverType()) {
                return;
            }
            reg = MoveAccToReg(receiver.origin);
        }
        LoadField(value.origin, read->variable, reg);
        ApplyReadType(value.origin, GetAccumulatorType(), read->type);
        return;
    }
    if (auto *array = std::get_if<tir::ArrayAllocation>(&value.operation)) {
        return EmitArrayAllocation(value.origin, array->type, array->length, array->fill);
    }
    if (auto *literal = std::get_if<tir::ArrayLiteral>(&value.operation)) {
        return EmitArrayElements<tir::Value>(value.origin, literal->type,
                                             {literal->elements.data(), literal->elements.size()});
    }
    if (auto *array = std::get_if<tir::ArrayAccess>(&value.operation)) {
        return EmitArrayAccess(this, value.origin, *array);
    }
    if (auto *copy = std::get_if<tir::ArrayCopy>(&value.operation)) {
        return EmitArrayCopy(value.origin, *copy);
    }
    if (auto *binary = std::get_if<tir::Arithmetic>(&value.operation)) {
        return EmitArithmetic(value.origin, *binary);
    }
    if (auto *unary = std::get_if<tir::Unary>(&value.operation)) {
        EmitValue(*unary->operand);
        Unary(value.origin, unary->op);
        SetAccumulatorType(unary->type);
        return;
    }
    if (auto *conversion = std::get_if<tir::BigIntToDouble>(&value.operation)) {
        RegScope scope(this);
        EmitValue(*conversion->operand);
        CallExactDevirtual(value.origin, Signatures::BUILTIN_BIGINT_DOUBLE_VALUE, MoveAccToReg(value.origin));
        SetAccumulatorType(conversion->type);
        return;
    }
    if (auto *await = std::get_if<tir::Await>(&value.operation)) {
        RegScope scope(this);
        EmitValue(*await->operand);
        EmitAwait(value.origin, await->type);
        return;
    }
    if (auto *test = std::get_if<tir::InstanceOf>(&value.operation)) {
        RegScope scope(this);
        EmitValue(*test->operand);
        IsInstance(value.origin, MoveAccToReg(test->operand->origin), test->target);
        return;
    }
    if (auto *tag = std::get_if<tir::TypeOf>(&value.operation)) {
        RegScope scope(this);
        EmitValue(*tag->operand);
        auto *type = GetAccumulatorType();
        if (type->IsPrimitiveType()) {
            LoadAccumulatorString(value.origin, checker::PrimitiveTypeofTag(checker::Checker::TypeKind(type)));
        } else {
            EmitEtsTypeof(value.origin, MoveAccToReg(tag->operand->origin));
            SetAccumulatorType(tag->type);
        }
        return;
    }
    if (auto *text = std::get_if<tir::StringConversion>(&value.operation)) {
        RegScope scope(this);
        EmitValue(*text->operand);
        EmitStringConversion(value.origin, text->parameter);
        return;
    }
    if (auto *text = std::get_if<tir::StringConcat>(&value.operation)) {
        return EmitStringParts(value.origin, text->type, text->operation, Span<tir::Value const *const>(text->parts));
    }
    if (auto *conditional = std::get_if<tir::Conditional>(&value.operation)) {
        return EmitConditional(this, value.origin, *conditional);
    }
    if (auto *check = std::get_if<tir::NonNull>(&value.operation)) {
        EmitValue(*check->operand);
        return AssertNonNullish(value.origin, check->type);
    }
    if (auto *cast = std::get_if<tir::Cast>(&value.operation)) {
        EmitValue(*cast->operand);
        auto *source = GetAccumulatorType();
        if (source->IsNeverType() || (cast->mode == tir::Cast::Mode::SOURCE_ASSERTION &&
                                      Checker()->Relation()->IsIdenticalTo(source, cast->type))) {
            return;
        }
        // A void invocation leaves the accumulator undefined. Materialize
        // the language value when a reference slot consumes its result.
        if (GetAccumulatorType()->IsVoidType()) {
            LoadAccumulatorUndefined(value.origin);
        }
        CheckedReferenceNarrowing(value.origin, cast->type);
        return;
    }

    auto const &call = std::get<tir::Call>(value.operation);
    if (IsPrimitiveCast(call.site)) {
        auto *operand = call.inputs.front();
        EmitValue(*operand);
        return EmitPrimitiveCast(this, operand->origin, call.site.result);
    }
    RegScope scope(this);
    auto first = NextReg();
    for (auto *input : call.inputs) {
        auto dest = AllocReg();
        RegScope temps(this);
        EmitValue(*input);
        if (GetAccumulatorType()->IsNeverType()) {
            return;
        }
        StoreAccumulator(input->origin, dest);
    }
    auto const count = call.site.ParameterCount() + static_cast<size_t>(call.site.HasReceiver());
    for (size_t i = call.inputs.size(); i < count; ++i) {
        StoreOmittedArgument(this, call.site.origin, AllocReg());
    }
    EmitInvocation(call.site, first, count);
}

void CodeGen::EmitInvocation(tir::CallSite const &call, VReg first, size_t argc)
{
    using Kind = tir::CallSite::Kind;
    auto *node = call.origin;
    ES2PANDA_ASSERT(call.kind != Kind::VIRTUAL || call.target->IsFinal() ||
                    !call.target->Owner()->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL));
    ES2PANDA_ASSERT(argc == call.ParameterCount() + static_cast<size_t>(call.HasReceiver()));
    auto name = AssemblerReference(call.target);
    if (call.kind == Kind::CONSTRUCT) {
        EmitCallInstruction<InitobjShort, Initobj, InitobjRange>(node, name, first, argc);
    } else if (call.kind == Kind::VIRTUAL && !IsDevirtualizedSignature(call.target)) {
        EmitCallInstruction<CallVirtShort, CallVirt, CallVirtRange>(node, name, first, argc);
    } else {
        auto *ins = EmitCallInstruction<CallShort, Call, CallRange>(node, name, first, argc);
        if (call.HasReceiver()) {
            ins->SetDevirtual();
        }
    }

    GuardUncheckedType(node, call.unchecked, call.result);
    // The bytecode optimizer cannot infer that the call has no successor.
    // Terminate the block before any consumer of its absent result.
    if (call.target->ReturnType()->IsNeverType()) {
        EmitNeverError(node);
    } else if (call.assignmentType != nullptr) {
        ES2PANDA_ASSERT(call.ParameterCount() != 0U);
        LoadAccumulator(node, first - (argc - 1U));
        SetAccumulatorType(call.assignmentType);
    }
}

VReg CodeGen::StoreError(const ir::AstNode *node)
{
    VReg error = AllocReg();
    Ra().Emit<StaObj>(node, error);

    SetAccumulatorType(Checker()->GlobalBuiltinThrowableType());
    SetVRegType(error, GetAccumulatorType());
    return error;
}

void CodeGen::StoreAccumulator(const ir::AstNode *const node, const VReg vreg)
{
    AssertAccumulatorValueMaterialized(this);
    const auto *const accType = GetAccumulatorType();
    if (accType->IsReferenceType()) {
        Ra().Emit<StaObj>(node, vreg);
    } else if (IsWidePrimitiveType(accType)) {
        Ra().Emit<StaWide>(node, vreg);
    } else {
        Ra().Emit<Sta>(node, vreg);
    }

    SetVRegType(vreg, accType);
}

void CodeGen::LoadAccumulator(const ir::AstNode *node, VReg vreg)
{
    const auto *const vregType = GetVRegType(vreg);

    ES2PANDA_ASSERT(vregType != nullptr);
    if (Checker()->Relation()->IsSubtypeOf(vregType, Checker()->GlobalNeverType())) {
        EmitNeverError(node);
    } else if (vregType->IsReferenceType()) {
        Ra().Emit<LdaObj>(node, vreg);
    } else if (IsWidePrimitiveType(vregType)) {
        Ra().Emit<LdaWide>(node, vreg);
    } else {
        Ra().Emit<Lda>(node, vreg);
    }

    SetAccumulatorType(vregType);
}

IRNode *CodeGen::AllocMov(const ir::AstNode *const node, const VReg vd, const VReg vs)
{
    const auto *const sourceType = GetVRegType(vs);
    // CC-OFFNXT(G.FMT.14-CPP) project code style
    auto *const mov = [this, sourceType, node, vd, vs]() -> IRNode * {
        if (sourceType->IsReferenceType()) {
            return Allocator()->New<MovObj>(node, vd, vs);
        }
        if (IsWidePrimitiveType(sourceType)) {
            return Allocator()->New<MovWide>(node, vd, vs);
        }
        return Allocator()->New<Mov>(node, vd, vs);
    }();

    SetVRegType(vd, sourceType);
    return mov;
}

IRNode *CodeGen::AllocMov(const ir::AstNode *const node, OutVReg vd, const VReg vs)
{
    return AllocSpillMov(node, *vd.reg, vs, vd.type);
}

IRNode *CodeGen::AllocSpillMov(const ir::AstNode *node, VReg vd, VReg vs, OperandType type)
{
    ES2PANDA_ASSERT(type != OperandType::ANY);
    ES2PANDA_ASSERT(type != OperandType::NONE);

    switch (type) {
        case OperandType::REF:
            return Allocator()->New<MovObj>(node, vd, vs);
        case OperandType::B64:
            return Allocator()->New<MovWide>(node, vd, vs);
        case OperandType::B32:
            return Allocator()->New<Mov>(node, vd, vs);
        default:
            ES2PANDA_UNREACHABLE();
            break;
    }

    return Allocator()->New<Mov>(node, vd, vs);
}

// indicates that initializer is meaningless and may lead to NPEs
void CodeGen::LoadAccumulatorPoison(const ir::AstNode *node, const checker::Type *type)
{
    ES2PANDA_ASSERT(type->IsReferenceType());
    LoadAccumulatorUndefined(node);
    SetAccumulatorType(type);
}

enum class Storage { LOCAL, FIELD, STATIC_FIELD, NONE };

static Storage VariableStorage(const varbinder::Variable *var)
{
    if (var->HasFlag(varbinder::VariableFlags::SYNTHETIC)) {
        return Storage::NONE;
    }
    if (var->HasFlag(varbinder::VariableFlags::LOCAL)) {
        return Storage::LOCAL;
    }
    const auto *decl = var->Declaration()->Node();
    if (decl->IsClassProperty()) {
        return decl->HasAnyModifier(ir::ModifierFlags::STATIC) ? Storage::STATIC_FIELD : Storage::FIELD;
    }
    if (decl->IsClassDefinition() || decl->IsMethodDefinition() || decl->IsTSInterfaceDeclaration()) {
        return Storage::NONE;
    }
    return Storage::LOCAL;
}

void CodeGen::LoadVar(const ir::Identifier *node)
{
    auto *var = node->Variable();
    switch (VariableStorage(var)) {
        case Storage::STATIC_FIELD:
            LoadField(node, var);
            break;
        case Storage::FIELD:
            LoadField(node, var, GetThisReg());
            break;
        case Storage::NONE:
            SetAccumulatorType(var->TsType());
            break;
        case Storage::LOCAL: {
            auto reg = RegisterFor(var->AsLocalVariable());
            LoadAccumulator(node, reg);
            SetAccumulatorType(GetVRegType(reg));
            break;
        }
    }
}

void CodeGen::StoreVar(const ir::Identifier *node)
{
    auto *var = node->Variable();
    switch (VariableStorage(var)) {
        case Storage::STATIC_FIELD:
            StoreField(node, var);
            break;
        case Storage::FIELD:
            StoreField(node, var, GetThisReg());
            break;
        case Storage::LOCAL: {
            ApplyConversion(node, var->TsType());
            StoreAccumulator(node, RegisterFor(var->AsLocalVariable()));
            break;
        }
        case Storage::NONE:
            ES2PANDA_UNREACHABLE();
    }
}

util::StringView CodeGen::AssemblerReference(util::StringView ref)
{
    Emitter()->AddDependence(Dependencies(), ref.Mutf8());
    return ref;
}

util::StringView CodeGen::AssemblerSignatureReference(util::StringView ref)
{
    auto const funcName = pandasm::GetFunctionNameFromSignature(std::string(ref));
    ES2PANDA_ASSERT(!funcName.empty());
    auto const className = funcName.substr(0, funcName.rfind('.'));
    AssemblerReference(util::StringView(className));

    return AssemblerReference(ref);
}

util::StringView CodeGen::AssemblerReference(checker::Signature const *sig)
{
    return AssemblerSignatureReference(sig->InternalName());  // simplify
}

util::StringView CodeGen::FieldReference(ir::ClassProperty const *property, [[maybe_unused]] VReg receiver)
{
    ES2PANDA_ASSERT(property != nullptr);
    ES2PANDA_ASSERT(receiver.IsInvalid() == property->HasAnyModifier(ir::ModifierFlags::STATIC));
    ES2PANDA_ASSERT(property->TsType() != nullptr);
    Emitter()->AddDependence(Dependencies(), property);
    std::string ref(ToAssemblerType(util::Helpers::GetContainingObjectType(property)).Utf8());
    ref.append(Signatures::METHOD_SEPARATOR).append(property->Id()->Name().Utf8());
    return util::StringView(*ProgElement()->Strings().emplace(std::move(ref)).first);
}

void CodeGen::StoreField(ir::AstNode const *node, varbinder::Variable const *field, VReg receiver)
{
    auto *property = tir::FieldStorage(field);
    auto name = FieldReference(property, receiver);
    auto *type = property->TsType();
    ApplyConversion(node, type);
    if (receiver.IsInvalid()) {
        if (type->IsReferenceType()) {
            Sa().Emit<StstaticObj>(node, name);
        } else if (IsWidePrimitiveType(type)) {
            Sa().Emit<StstaticWide>(node, name);
        } else {
            Sa().Emit<Ststatic>(node, name);
        }
    } else if (type->IsReferenceType()) {
        Ra().Emit<StobjObj>(node, receiver, name);
    } else if (IsWidePrimitiveType(type)) {
        Ra().Emit<StobjWide>(node, receiver, name);
    } else {
        Ra().Emit<Stobj>(node, receiver, name);
    }
}

static bool StaticAccessRequiresReferenceSafetyCheck(checker::TypeRelation *relation, const ir::AstNode *const node,
                                                     const checker::Type *propType)
{
    if (!relation->IsDisjointFromUndefined(propType)) {
        return false;
    }
    auto parent = node->Parent();
    if (parent->IsMemberExpression()) {
        return false;
    }
    if (parent->IsCallExpression() && parent->AsCallExpression()->Callee() == node) {
        return false;
    }
    return true;
}

void CodeGen::LoadField(ir::AstNode const *node, varbinder::Variable const *field, VReg receiver)
{
    auto *property = tir::FieldStorage(field);
    auto name = FieldReference(property, receiver);
    auto *type = property->TsType();
    if (Checker()->Relation()->IsSubtypeOf(type, Checker()->GlobalNeverType())) {
        EmitNeverError(node);
    } else if (receiver.IsInvalid()) {
        if (type->IsReferenceType()) {
            Sa().Emit<LdstaticObj>(node, name);
            if (StaticAccessRequiresReferenceSafetyCheck(Checker()->Relation(), node, type)) {
                EmitNullcheck(node);
            }
        } else if (IsWidePrimitiveType(type)) {
            Sa().Emit<LdstaticWide>(node, name);
        } else {
            Sa().Emit<Ldstatic>(node, name);
        }
    } else if (type->IsReferenceType()) {
        Ra().Emit<LdobjObj>(node, receiver, name);
    } else if (IsWidePrimitiveType(type)) {
        Ra().Emit<LdobjWide>(node, receiver, name);
    } else {
        Ra().Emit<Ldobj>(node, receiver, name);
    }
    SetAccumulatorType(type);
    if (property->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
        // Check the physical slot before an applied generic read can cast
        // or unbox the value. Even a discarded load must throw here.
        RegScope scope(this);
        auto value = MoveAccToReg(node);
        auto *defined = AllocLabel();
        BranchIfNotUndefined(node, defined);
        EmitNullishException(node);
        SetLabel(node, defined);
        LoadAccumulator(node, value);
        SetAccumulatorType(property->Id()->Variable()->TsType());
    }
}

void CodeGen::LoadThis(const ir::AstNode *node)
{
    LoadAccumulator(node, GetThisReg());
}

void CodeGen::CreateBigIntObject(const ir::AstNode *node, VReg arg0, std::string_view signature)
{
    Ra().Emit<InitobjShort>(node, AssemblerSignatureReference(signature), arg0, dummyReg_);
    SetAccumulatorType(Checker()->GlobalBigIntType());
}

void CodeGen::EmitAwait(ir::AstNode const *origin, checker::Type const *result)
{
    RegScope scope(this);
    auto *type = GetAccumulatorType();
    if (type->IsNeverType()) {
        return;
    }
    if (type->IsVoidType()) {
        LoadAccumulatorUndefined(origin);
    }
    auto argument = MoveAccToReg(origin);
    auto *promise = Checker()->GlobalBuiltinPromiseType();
    // Resolve preserves an existing promise, including one hidden by a wider type.
    if (!type->IsObjectType() || type->AsObjectType()->GetConstOriginalBaseType() != promise) {
        CallExact(origin, Signatures::BUILTIN_PROMISE_RESOLVE, argument);
        SetAccumulatorType(promise);
        StoreAccumulator(origin, argument);
    }
    if (Context()->config->options->IsStacklessCoros()) {
        EmitEtsAsyncAwait(origin, argument);
        EmitEtsAsyncUnpack(origin, argument);
    } else {
        CallVirtual(origin, Signatures::BUILTIN_PROMISE_AWAIT_RESOLUTION, argument);
    }
    SetAccumulatorType(Checker()->GlobalAnyType());
    CheckedReferenceNarrowing(origin, result);
}

void CodeGen::EmitEtsAsyncAwait([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg promise)
{
    ES2PANDA_ASSERT(IsAsync());
    Ra().Emit<EtsAsyncAwait, 1>(node, promise);
}

void CodeGen::EmitEtsAsyncDispatch([[maybe_unused]] const ir::AstNode *node)
{
    ES2PANDA_ASSERT(IsAsync());
    Ra().Emit<EtsAsyncDispatch, 0>(node);
}

void CodeGen::EmitEtsAsyncUnpack([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg promise)
{
    ES2PANDA_ASSERT(IsAsync());
    Ra().Emit<EtsAsyncUnpack, 1>(node, promise);
}

void CodeGen::EmitEtsAsyncResolve([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg value)
{
    ES2PANDA_ASSERT(IsAsync());
    Ra().Emit<EtsAsyncResolve, 1>(node, value);
}

void CodeGen::EmitEtsAsyncReject([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg error)
{
    ES2PANDA_ASSERT(IsAsync());
    Ra().Emit<EtsAsyncReject, 1>(node, error);
    Sa().Emit<ReturnObj>(node);
}

VReg CodeGen::GetThisReg() const
{
    const auto &params = TopScope()->ParamScope()->Params();
    ES2PANDA_ASSERT(!params.empty() && params.front()->Name() == varbinder::Binder::MANDATORY_PARAM_THIS);
    return RegisterFor(params.front());
}

void CodeGen::InitializeDefaultField(ir::ClassProperty const *field)
{
    if (field->TsType()->IsPrimitiveType() || field->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
        return;
    }
    LoadDefaultValue(field, field->TsType());
    StoreField(field, field->Key()->Variable(),
               field->HasAnyModifier(ir::ModifierFlags::STATIC) ? VReg::Invalid() : GetThisReg());
}

const checker::Type *CodeGen::LoadDefaultValue(const ir::AstNode *node, const checker::Type *type)
{
    auto const checker = const_cast<checker::Checker *>(Checker());

    if (type->IsReferenceType()) {
        if (checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), type)) {
            LoadAccumulatorUndefined(node);
        } else if (checker->Relation()->IsIdenticalTo(type, checker->GlobalNullType())) {
            // The checker admits an exact-null default. Undefined poison is not
            // a value of that type, including through an equivalent alias.
            LoadAccumulatorNull(node);
        } else if (type->IsObjectType() && type->AsObjectType()->IsBoxedPrimitive()) {
            //  Call default constructor for boxed primitive types.
            auto const &signatures = type->AsObjectType()->ConstructSignatures(checker);
            auto const it = std::find_if(signatures.cbegin(), signatures.cend(), [](checker::Signature const *signature) {
                return signature->ArgCount() == 0U && !signature->HasRestParameter();
            });
            if (it != signatures.cend()) {
                EmitCall({{tir::CallSite::Kind::CONSTRUCT, node, type, *it}, {}});
            } else {
                LoadAccumulatorPoison(node, type);
            }
        } else {
            LoadAccumulatorPoison(node, type);
        }
        return type;
    }

    if (type->IsBooleanType()) {
        LoadAccumulatorBoolean(node, false);
    } else {
        LoadNumber(node, checker::Checker::TypeKind(type), 0);
    }
    return type;
}

void CodeGen::EmitReturnVoid(const ir::AstNode *node)
{
    SetAccumulatorType(nullptr);
    Sa().Emit<ReturnVoid>(node);
}

void CodeGen::ReturnAcc(const ir::AstNode *node)
{
    // A finalizer can replace a pending return or throw. Settle the promise only
    // when the return actually exits the function, after unwinding finalizers.
    if (IsAsync() && Context()->config->options->IsStacklessCoros()) {
        RegScope scope(this);
        auto result = AllocReg();
        StoreAccumulator(node, result);
        EmitEtsAsyncResolve(node, result);
        Sa().Emit<ReturnObj>(node);
        return;
    }
    const auto *const accType = GetAccumulatorType();
    ES2PANDA_ASSERT(accType != nullptr);

    if (accType->IsReferenceType()) {
        Sa().Emit<ReturnObj>(node);
    } else if (IsWidePrimitiveType(accType)) {
        Sa().Emit<ReturnWide>(node);
    } else {
        Sa().Emit<Return>(node);
    }
}

void CodeGen::IsInstance(const ir::AstNode *const node, const VReg srcReg, const checker::Type *target)
{
    auto const check = checker::GetInstanceofCheck(Checker(), target);
    using Kind = checker::RuntimeType::Kind;
    ES2PANDA_ASSERT(check.target != nullptr && (check.target->IsReferenceType() || check.target->IsVoidType()) &&
                    GetAccumulatorType() != nullptr);

    bool const anyCarrier = check.carrier != nullptr && check.carrier->kind == Kind::ANY;
    if (anyCarrier && check.acceptsNull && check.acceptsUndefined) {
        LoadAccumulatorBoolean(node, true);
        return;
    }
    if (check.carrier == nullptr && !check.acceptsNull && !check.acceptsUndefined) {
        LoadAccumulatorBoolean(node, false);
        return;
    }

    LoadAccumulator(node, srcReg);
    if (check.carrier != nullptr && !anyCarrier && !check.acceptsNull && !check.acceptsUndefined &&
        (check.target->IsObjectType() || check.target->IsArrayType())) {
        EmitIsInstance(node, ToAssemblerType(check.target));
        SetAccumulatorType(Checker()->GlobalBooleanType());
        return;
    }

    auto *ifTrue = AllocLabel();
    auto *ifFalse = AllocLabel();
    auto *end = AllocLabel();
    BranchIfUndefined(node, check.acceptsUndefined ? ifTrue : ifFalse);
    BranchIfNull(node, check.acceptsNull ? ifTrue : ifFalse);
    if (anyCarrier) {
        JumpTo(node, ifTrue);
    } else if (check.carrier != nullptr) {
        LoadAccumulator(node, srcReg);
        EmitIsInstance(node, ToAssemblerType(check.target));
        BranchIfTrue(node, ifTrue);
    }

    SetLabel(node, ifFalse);
    LoadAccumulatorBoolean(node, false);
    JumpTo(node, end);
    SetLabel(node, ifTrue);
    LoadAccumulatorBoolean(node, true);
    SetLabel(node, end);
}

void CodeGen::CheckFunctionArity(const ir::AstNode *node, const checker::ReferenceCastCheck &check)
{
    RegScope scope(this);
    auto value = MoveAccToReg(node);
    auto *success = AllocLabel();
    if (!check.rejectsUndefined) {
        BranchIfUndefined(node, success);
    }
    for (auto *alternative : check.alternatives) {
        LoadAccumulator(node, value);
        EmitIsInstance(node, ToAssemblerType(alternative));
        BranchIfTrue(node, success);
    }
    auto function = value;
    if (!check.alternatives.empty()) {
        LoadAccumulator(node, value);
        EmitCheckCast(node, Signatures::BUILTIN_FUNCTIONN, true);
        function = MoveAccToReg(node);
    }
    CallExact(node, Signatures::BUILTIN_RUNTIME_FUNCTION_ARITY, function);
    SetAccumulatorType(Checker()->GlobalIntType());
    auto actual = MoveAccToReg(node);
    for (auto expected : check.functionArities) {
        LoadNumber(node, checker::TypeFlag::INT, static_cast<int32_t>(expected));
        JumpCompareRegister<Jeq>(node, actual, success);
    }
    CallExact(node, Signatures::BUILTIN_RUNTIME_THROW_FUNCTION_ARITY_ERROR);
    SetLabel(node, success);
    LoadAccumulator(node, value);
}

static bool IsInvocationInterface(checker::Type const *source, checker::Type const *target)
{
    if (!source->IsArrowType() || !target->IsObjectType()) {
        return false;
    }
    checker::RuntimeTypeQuery runtime(source->Domain());
    return runtime.Get(source) == runtime.Get(target);
}

void CodeGen::ApplyReadType(const ir::AstNode *node, const checker::Type *slot, const checker::Type *type)
{
    if (type->IsReferenceType()) {
        SetAccumulatorType(slot);
        // A refinement can have a wider declaration slot. An undefined
        // read still needs its carrier check even for identical source types.
        auto *relation = Checker()->Relation();
        if (type->IsUndefinedType() || !relation->IsSubtypeOf(slot, type) || !relation->IsRuntimeSubtypeOf(slot, type)) {
            CheckedReferenceNarrowing(node, type);
        }
    } else if (type->IsPrimitiveType()) {
        ApplyConversionCast(node, type);
    }
    SetAccumulatorType(type);
}

void CodeGen::CheckedReferenceNarrowing(const ir::AstNode *node, const checker::Type *target)
{
    auto const *source = GetAccumulatorType();
    ES2PANDA_ASSERT(target != nullptr && source != nullptr);
    auto const check = checker::GetReferenceCastCheck(Checker(), source, target);
    ES2PANDA_ASSERT(check.target->IsReferenceType() || check.target->IsVoidType());

    using Kind = checker::ReferenceCastCheck::Kind;
    if (check.kind != Kind::NO_CHECK) {
        // Lambda lowering casts the callee to its invocation interface for member lookup.
        // The arrow already has that descriptor. Null and arity checks remain independent.
        if (check.rejectsUndefined || !IsInvocationInterface(source, check.carrier)) {
            EmitCheckCast(node, ToAssemblerType(check.carrier), check.rejectsUndefined);
        }
        if (!check.functionArities.empty()) {
            CheckFunctionArity(node, check);
        }
        if (check.kind == Kind::THROW_ON_SUCCESS) {
            // NOTE(kurnevichstanislav): #34489 Workaround for verifier and BCO.
            EmitNeverError(node);
        }
    }
    SetAccumulatorType(check.target);
}

void CodeGen::GuardUncheckedType(const ir::AstNode *node, const checker::Type *unchecked, const checker::Type *target)
{
    if (unchecked != nullptr) {
        SetAccumulatorType(unchecked);
        // A generic read checks its boxed carrier before any primitive conversion.
        CheckedReferenceNarrowing(node, Checker()->MaybeBoxType(target));
        ES2PANDA_ASSERT(GetAccumulatorType() != nullptr);
        if (target->IsPrimitiveType() && GetAccumulatorType()->IsUnboxableObject()) {
            ApplyConversion(node, target);
        }
    }
    SetAccumulatorType(target);
}

// LEGACY numeric/void operand adaptation. The target may be an operation's
// representation hint, so this helper must not assert reference membership.
// Source assertions and concrete reference assignment/call/return boundaries
// perform their own runtime checks.
void CodeGen::ApplyConversionCast(const ir::AstNode *node, const checker::Type *targetType)
{
    if (targetType == nullptr) {
        return;
    }

    auto *accType = GetAccumulatorType();
    if (accType != nullptr && accType->IsVoidType()) {
        auto *checker = Checker();
        if (checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), targetType) ||
            targetType->IsBooleanType()) {
            LoadAccumulatorUndefined(node);
            return;
        }
    }

    auto ttctx = TargetTypeContext(this, targetType);

    ApplyCast(node, targetType);
}

void CodeGen::ApplyConversion(const ir::AstNode *node, const checker::Type *targetType)
{
    if (targetType == nullptr) {
        return;
    }

    ApplyConversionCast(node, targetType);
    auto *source = GetAccumulatorType();
    if (source != nullptr && source != targetType && source->IsReferenceType() && targetType->IsReferenceType() &&
        !Checker()->Relation()->IsRuntimeSubtypeOf(source, targetType)) {
        // A source subtype can still have a wider bytecode representation, e.g.
        // NonNullable<T> with an Any bound, or a recursive erased array. Establish
        // the target representation at assignment/call/return boundaries instead
        // of passing an incompatible register to the VM. This guard changes no value.
        CheckedReferenceNarrowing(node, targetType);
    }
}

void CodeGen::ApplyCast(const ir::AstNode *node, const checker::Type *targetType)
{
    auto typeKind = checker::Checker::TypeKind(targetType);

    switch (typeKind) {
        case checker::TypeFlag::DOUBLE: {
            CastToDouble(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            CastToFloat(node);
            break;
        }
        case checker::TypeFlag::LONG: {
            CastToLong(node);
            break;
        }
        case checker::TypeFlag::INT: {
            CastToInt(node);
            break;
        }
        case checker::TypeFlag::SHORT: {
            CastToShort(node);
            break;
        }
        case checker::TypeFlag::BYTE: {
            CastToByte(node);
            break;
        }
        case checker::TypeFlag::CHAR: {
            CastToChar(node);
            break;
        }
        default: {
            break;
        }
    }
}

VReg CodeGen::MoveAccToReg(const ir::AstNode *const node)
{
    const auto newReg = AllocReg();
    StoreAccumulator(node, newReg);
    return newReg;
}

void CodeGen::CastToBoolean([[maybe_unused]] const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::BOOLEAN: {
            return;
        }
        case checker::TypeFlag::CHAR: {
            Sa().Emit<U32tou1>(node);
            break;
        }
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            Sa().Emit<I32tou1>(node);
            return;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64tou1>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32toi32>(node);
            Sa().Emit<I32tou1>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64toi32>(node);
            Sa().Emit<I32tou1>(node);
            break;
        }
        case checker::TypeFlag::OBJECT:
        case checker::TypeFlag::NEVER: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalBooleanType());
}

void CodeGen::CastToByte([[maybe_unused]] const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::BYTE: {
            return;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::CHAR: {
            Sa().Emit<U32toi8>(node);
            break;
        }
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            Sa().Emit<I32toi8>(node);
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64toi32>(node);
            Sa().Emit<I32toi8>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32toi32>(node);
            Sa().Emit<I32toi8>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64toi32>(node);
            Sa().Emit<I32toi8>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalByteType());
}

void CodeGen::CastToChar([[maybe_unused]] const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::CHAR: {
            return;
        }
        case checker::TypeFlag::BOOLEAN: {
            break;
        }
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            Sa().Emit<I32tou16>(node);
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64toi32>(node);
            Sa().Emit<I32tou16>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32toi32>(node);
            Sa().Emit<I32tou16>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64toi32>(node);
            Sa().Emit<I32tou16>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalCharType());
}

void CodeGen::CastToShort([[maybe_unused]] const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::SHORT: {
            return;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::CHAR: {
            Sa().Emit<U32toi16>(node);
            break;
        }
        case checker::TypeFlag::BYTE: {
            break;
        }
        case checker::TypeFlag::INT: {
            Sa().Emit<I32toi16>(node);
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64toi32>(node);
            Sa().Emit<I32toi16>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32toi32>(node);
            Sa().Emit<I32toi16>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64toi32>(node);
            Sa().Emit<I32toi16>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalShortType());
}

void CodeGen::CastToDouble(const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    const bool preserveNegativeZero = IsNegativeZeroUnaryLiteral(node);
    bool needsNegate = false;

    switch (typeKind) {
        case checker::TypeFlag::DOUBLE: {
            return;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::CHAR: {
            Sa().Emit<U32tof64>(node);
            break;
        }
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            Sa().Emit<I32tof64>(node);
            needsNegate = preserveNegativeZero;
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64tof64>(node);
            needsNegate = preserveNegativeZero;
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32tof64>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    if (needsNegate) {
        Sa().Emit<FnegWide>(node);
    }
    SetAccumulatorType(Checker()->GlobalDoubleType());
}

void CodeGen::CastToFloat(const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::FLOAT: {
            return;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::CHAR: {
            Sa().Emit<U32tof32>(node);
            break;
        }
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            Sa().Emit<I32tof32>(node);
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64tof32>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64tof32>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalFloatType());
}

void CodeGen::CastToLong(const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::LONG: {
            return;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::CHAR: {
            Sa().Emit<U32toi64>(node);
            break;
        }
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            Sa().Emit<I32toi64>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32toi64>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64toi64>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::ARRAY:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalLongType());
}

void CodeGen::CastToInt(const ir::AstNode *node)
{
    auto typeKind = checker::Checker::TypeKind(GetAccumulatorType());
    switch (typeKind) {
        case checker::TypeFlag::INT: {
            return;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT: {
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<I64toi32>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<F32toi32>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<F64toi32>(node);
            break;
        }
        case checker::TypeFlag::NEVER:
        case checker::TypeFlag::OBJECT: {
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalIntType());
}

void CodeGen::ToBinaryResult(const ir::AstNode *node, Label *ifFalse)
{
    Label *end = AllocLabel();
    Sa().Emit<Ldai>(node, 1);
    Sa().Emit<Jmp>(node, end);
    SetLabel(node, ifFalse);
    Sa().Emit<Ldai>(node, 0);
    SetLabel(node, end);
    SetAccumulatorType(Checker()->GlobalBooleanType());
}

static bool HasImmediate(lexer::TokenType op, int64_t value)
{
    return (op == lexer::TokenType::PUNCTUATOR_PLUS || op == lexer::TokenType::PUNCTUATOR_MINUS) &&
           util::Helpers::IsTargetFitInSourceRange<int8_t>(value);
}

void CodeGen::EmitImmediate(ir::AstNode const *origin, lexer::TokenType op, int32_t value)
{
    if (op == lexer::TokenType::PUNCTUATOR_PLUS) {
        Ra().Emit<Addi>(origin, value);
    } else {
        Ra().Emit<Subi>(origin, value);
    }
    SetAccumulatorType(Checker()->GlobalIntType());
}

void CodeGen::EmitArithmetic(ir::AstNode const *origin, tir::Arithmetic const &binary)
{
    RegScope scope(this);
    EmitValue(*binary.left);
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    auto *constant = std::get_if<tir::Constant>(&binary.right->operation);
    if (constant != nullptr && binary.type->IsIntType()) {
        auto *value = std::get_if<int64_t>(&constant->data);
        if (value != nullptr && HasImmediate(binary.op, *value)) {
            return EmitImmediate(origin, binary.op, static_cast<int32_t>(*value));
        }
    }
    auto lhs = MoveAccToReg(binary.left->origin);
    EmitValue(*binary.right);
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    if (binary.type->IsBigIntType()) {
        CallExact(origin, tir::BigIntOperator(binary.op), lhs, MoveAccToReg(origin));
        SetAccumulatorType(binary.type);
        return;
    }
    EmitArithmetic(origin, binary.op, binary.type, binary.type, lhs);
}

void CodeGen::Binary(const ir::BinaryExpression *node)
{
    auto const op = node->OperatorType();
    auto const *type = node->OperationType();
    if (type->IsIntType() && node->TsType()->IsIntType() && node->Right()->IsNumberLiteral()) {
        auto const &number = node->Right()->AsNumberLiteral()->Number();
        if (number.IsInt() && HasImmediate(op, number.GetInt())) {
            Compile(node->Left());
            ApplyConversionCast(node->Left(), type);
            return EmitImmediate(node, op, number.GetInt());
        }
    }

    auto const lhs = AllocReg();
    node->CompileOperands(this, lhs);
    if (type->IsIntType()) {
        ApplyCast(node->Right(), type);
    }
    if (node->IsEquality() || node->IsOrderedComparison()) {
        auto *ifFalse = AllocLabel();
        Condition(node, op, lhs, ifFalse);
        ToBinaryResult(node, ifFalse);
        return;
    }

    EmitArithmetic(node, op, type, node->TsType(), lhs);
}

void CodeGen::EmitArithmetic(ir::AstNode const *node, lexer::TokenType op, checker::Type const *type,
                             checker::Type const *result, VReg lhs)
{
    if (op == lexer::TokenType::PUNCTUATOR_EXPONENTIATION) {
        CallExact(node, Signatures::BUILTIN_MATH_POW, lhs, MoveAccToReg(node));
        SetAccumulatorType(type);
        return;
    }

    // Operands are evaluated left to right. The accumulator now holds the right operand.
    // Keep it there for commutative integer operations. Preserve floating-point operand order.
    using lexer::TokenType;
    bool const commutative = op == TokenType::PUNCTUATOR_BITWISE_AND || op == TokenType::PUNCTUATOR_BITWISE_OR ||
                             op == TokenType::PUNCTUATOR_BITWISE_XOR ||
                             ((op == TokenType::PUNCTUATOR_PLUS || op == TokenType::PUNCTUATOR_MULTIPLY) &&
                              !type->IsFloatType() && !type->IsDoubleType());
    auto reg = lhs;
    if (!commutative) {
        reg = MoveAccToReg(node);
        LoadAccumulator(node, lhs);
    }

    switch (op) {
        case TokenType::PUNCTUATOR_PLUS:
            BinaryArithmetic<Add2, Add2Wide, Fadd2, Fadd2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_MINUS:
            BinaryArithmetic<Sub2, Sub2Wide, Fsub2, Fsub2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_MULTIPLY:
            BinaryArithmetic<Mul2, Mul2Wide, Fmul2, Fmul2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_DIVIDE:
            BinaryArithmetic<Div2, Div2Wide, Fdiv2, Fdiv2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_MOD:
            BinaryArithmetic<Mod2, Mod2Wide, Fmod2, Fmod2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_LEFT_SHIFT:
            BinaryBitwiseArithmetic<Shl2, Shl2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_RIGHT_SHIFT:
            BinaryBitwiseArithmetic<Ashr2, Ashr2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT:
            BinaryBitwiseArithmetic<Shr2, Shr2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_BITWISE_AND:
            BinaryBitwiseArithmetic<And2, And2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_BITWISE_OR:
            BinaryBitwiseArithmetic<Or2, Or2Wide>(node, reg, type);
            break;
        case TokenType::PUNCTUATOR_BITWISE_XOR:
            BinaryBitwiseArithmetic<Xor2, Xor2Wide>(node, reg, type);
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }
    ApplyCast(node, result);
}

void CodeGen::Condition(const ir::AstNode *node, lexer::TokenType op, VReg lhs, Label *ifFalse)
{
    if (targetType_->IsBigIntType() && tir::Comparison::IsOrdered(op)) {
        CallExact(node, tir::BigIntOperator(op), lhs, MoveAccToReg(node));
        SetAccumulatorType(Checker()->GlobalBooleanType());
        BranchIfFalse(node, ifFalse);
        return;
    }
    switch (op) {
        case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL: {
            BinaryEqualityCondition<EtsStrictequals, Jeqz>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_EQUAL: {
            BinaryEqualityCondition<EtsEquals, Jeqz>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL: {
            BinaryEqualityCondition<EtsStrictequals, Jnez>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_NOT_EQUAL: {
            BinaryEqualityCondition<EtsEquals, Jnez>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_LESS_THAN: {
            BinaryRelationCondition<Jle, Jlez>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL: {
            BinaryRelationCondition<Jlt, Jltz>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN: {
            BinaryRelationCondition<Jge, Jgez>(node, lhs, ifFalse);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL: {
            BinaryRelationCondition<Jgt, Jgtz>(node, lhs, ifFalse);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

template <typename CondCompare, bool BEFORE_LOGICAL_NOT>
void CodeGen::ResolveConditionalResultFloat(const ir::AstNode *node, Label *realEndLabel)
{
    auto type = GetAccumulatorType();
    ES2PANDA_ASSERT(type != nullptr);
    VReg tmpReg = AllocReg();
    StoreAccumulator(node, tmpReg);
    if (type->IsFloatType()) {
        FloatIsNaN(node);
    } else {
        DoubleIsNaN(node);
    }
    Sa().Emit<Xori>(node, 1);

    BranchIfFalse(node, realEndLabel);
    LoadAccumulator(node, tmpReg);
    VReg zeroReg = AllocReg();

    if (type->IsFloatType()) {
        MoveImmediateToRegister(node, zeroReg, checker::TypeFlag::FLOAT, 0);
        BinaryNumberComparison<Fcmpl, Jeqz>(node, zeroReg, realEndLabel);
    } else {
        MoveImmediateToRegister(node, zeroReg, checker::TypeFlag::DOUBLE, 0);
        BinaryNumberComparison<FcmplWide, Jeqz>(node, zeroReg, realEndLabel);
    }
}

template <typename CondCompare, bool BEFORE_LOGICAL_NOT, bool USE_FALSE_LABEL>
void CodeGen::ResolveConditionalResultNumeric(const ir::AstNode *node, [[maybe_unused]] Label *ifFalse, Label **end)
{
    auto type = GetAccumulatorType();
    ES2PANDA_ASSERT(type != nullptr);
    auto realEndLabel = [end, ifFalse, this](bool useFalseLabel) {
        if (useFalseLabel) {
            return ifFalse;
        }
        if ((*end) == nullptr) {
            (*end) = AllocLabel();
        }
        return (*end);
    }(USE_FALSE_LABEL);
    if (type->IsDoubleType() || type->IsFloatType()) {
        ResolveConditionalResultFloat<CondCompare, BEFORE_LOGICAL_NOT>(node, realEndLabel);
    }
    if (type->IsLongType()) {
        VReg zeroReg = AllocReg();
        MoveImmediateToRegister(node, zeroReg, checker::TypeFlag::LONG, 0);
        BinaryNumberComparison<CmpWide, CondCompare>(node, zeroReg, realEndLabel);
    }
    if constexpr (BEFORE_LOGICAL_NOT) {
        Label *zeroPrimitive = AllocLabel();
        BranchIfFalse(node, zeroPrimitive);
        ToBinaryResult(node, zeroPrimitive);
    }
}

template <typename CondCompare, bool BEFORE_LOGICAL_NOT, bool USE_FALSE_LABEL>
void CodeGen::ResolveConditionalResult(const ir::AstNode *node, [[maybe_unused]] Label *ifFalse)
{
    auto type = GetAccumulatorType();
    ES2PANDA_ASSERT(type != nullptr);
    ES2PANDA_ASSERT(!type->IsVoidType());
    if (type->IsReferenceType()) {
        VReg valReg = AllocReg();
        StoreAccumulator(node, valReg);
        EmitEtsIstrue(node, valReg);
        return;
    }
    if (type->IsBooleanType()) {
        return;
    }
    Label *ifNullish {nullptr};
    Label *end {nullptr};
    if (!Checker()->Relation()->IsDisjointFromNullish(type)) {
        if constexpr (USE_FALSE_LABEL) {
            BranchIfNullish(node, ifFalse);
        } else {
            ifNullish = AllocLabel();
            end = AllocLabel();
            BranchIfNullish(node, ifNullish);
        }
    }
    if (!Checker()->Relation()->IsNullishOnly(type)) {
        ResolveConditionalResultNumeric<CondCompare, BEFORE_LOGICAL_NOT, USE_FALSE_LABEL>(node, ifFalse, &end);
    }
    if (ifNullish != nullptr) {
        Branch(node, end);
        SetLabel(node, ifNullish);
        Sa().Emit<Ldai>(node, 0);
    }
    if (end != nullptr) {
        SetLabel(node, end);
    }
}

template <bool BEFORE_LOGICAL_NOT, bool FALSE_LABEL_EXISTED>
void CodeGen::ResolveConditionalResultIfFalse(const ir::AstNode *node, Label *ifFalse)
{
    ResolveConditionalResult<Jeqz, BEFORE_LOGICAL_NOT, FALSE_LABEL_EXISTED>(node, ifFalse);
}

template void CodeGen::ResolveConditionalResultIfFalse<false, true>(const ir::AstNode *node, Label *ifFalse);
template void CodeGen::ResolveConditionalResultIfFalse<true, false>(const ir::AstNode *node, Label *ifFalse);
template void CodeGen::ResolveConditionalResultIfFalse<false, false>(const ir::AstNode *node, Label *ifFalse);

template <bool BEFORE_LOGICAL_NOT, bool FALSE_LABEL_EXISTED>
void CodeGen::ResolveConditionalResultIfTrue(const ir::AstNode *node, Label *ifFalse)
{
    ResolveConditionalResult<Jnez, BEFORE_LOGICAL_NOT, FALSE_LABEL_EXISTED>(node, ifFalse);
}

template void CodeGen::ResolveConditionalResultIfTrue<false, true>(const ir::AstNode *node, Label *ifFalse);
template void CodeGen::ResolveConditionalResultIfTrue<false, false>(const ir::AstNode *node, Label *ifFalse);

template <typename CondCompare>
void CodeGen::BranchConditional(const ir::AstNode *node, Label *endLabel)
{
    auto type = GetAccumulatorType();
    ES2PANDA_ASSERT(type != nullptr);
    if (type->IsReferenceType()) {
        VReg valReg = AllocReg();
        StoreAccumulator(node, valReg);
        EmitEtsIstrue(node, valReg);
    } else if (type->IsDoubleType() || type->IsFloatType()) {
        ConditionalFloat(node);
    } else if (type->IsLongType()) {
        VReg zeroReg = AllocReg();
        MoveImmediateToRegister(node, zeroReg, checker::TypeFlag::LONG, 0);
        Ra().Emit<CmpWide>(node, zeroReg);
    }

    Sa().Emit<CondCompare>(node, endLabel);
}

void CodeGen::ConditionalFloat(const ir::AstNode *node)
{
    auto type = GetAccumulatorType();
    ES2PANDA_ASSERT(type != nullptr);
    VReg tmpReg = AllocReg();
    VReg isNaNReg = AllocReg();

    StoreAccumulator(node, tmpReg);
    if (type->IsFloatType()) {
        FloatIsNaN(node);
    } else {
        DoubleIsNaN(node);
    }
    Sa().Emit<Xori>(node, 1);
    StoreAccumulator(node, isNaNReg);
    LoadAccumulator(node, tmpReg);

    VReg zeroReg = AllocReg();

    if (type->IsFloatType()) {
        MoveImmediateToRegister(node, zeroReg, checker::TypeFlag::FLOAT, 0);
        Ra().Emit<Fcmpl>(node, zeroReg);
    } else {
        MoveImmediateToRegister(node, zeroReg, checker::TypeFlag::DOUBLE, 0);
        Ra().Emit<FcmplWide>(node, zeroReg);
    }
    Sa().Emit<Xori>(node, 0);
    Ra().Emit<And2>(node, isNaNReg);
}

void CodeGen::BranchConditionalIfFalse(const ir::AstNode *node, Label *endLabel)
{
    BranchConditional<Jeqz>(node, endLabel);
}

void CodeGen::BranchConditionalIfTrue(const ir::AstNode *node, Label *endLabel)
{
    BranchConditional<Jnez>(node, endLabel);
}

void CodeGen::BranchIfNullish(const ir::AstNode *node, Label *ifNullish)
{
    auto *const type = GetAccumulatorType();
    ES2PANDA_ASSERT(type != nullptr);

    if (type->IsVoidType()) {
        Sa().Emit<Jmp>(node, ifNullish);
    } else if (Checker()->Relation()->IsDisjointFromNullish(type)) {
        // no action
    } else if (Checker()->Relation()->IsNullishOnly(type)) {
        Sa().Emit<Jmp>(node, ifNullish);
    } else if (Checker()->Relation()->IsDisjointFromNull(type)) {
        Sa().Emit<JeqzObj>(node, ifNullish);
    } else {
        RegScope rs(this);
        auto tmpObj = AllocReg();
        auto notTaken = AllocLabel();

        if (!Checker()->Relation()->IsDisjointFromUndefined(type)) {
            Sa().Emit<JeqzObj>(node, ifNullish);
        }

        StoreAccumulator(node, tmpObj);
        EmitIsNull(node);
        Sa().Emit<Jeqz>(node, notTaken);

        LoadAccumulator(node, tmpObj);
        Sa().Emit<Jmp>(node, ifNullish);

        SetLabel(node, notTaken);
        LoadAccumulator(node, tmpObj);
    }
}

void CodeGen::BranchIfNotNullish(const ir::AstNode *node, Label *ifNotNullish)
{
    auto notTaken = AllocLabel();
    BranchIfNullish(node, notTaken);
    JumpTo(node, ifNotNullish);
    SetLabel(node, notTaken);
}

void CodeGen::AssertNonNullish(ir::AstNode const *node, checker::Type const *type)
{
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    if (GetAccumulatorType()->IsVoidType()) {
        LoadAccumulatorUndefined(node);
    }
    auto *relation = Checker()->Relation();
    if (!relation->IsDisjointFromNullish(GetAccumulatorType())) {
        if (relation->IsDisjointFromNull(GetAccumulatorType())) {
            EmitNullcheck(node);
        } else {
            RegScope scope(this);
            auto value = MoveAccToReg(node);
            auto *defined = AllocLabel();
            BranchIfNotNullish(node, defined);
            EmitNullishException(node);
            SetLabel(node, defined);
            LoadAccumulator(node, value);
            if (!type->IsNeverType()) {
                AssumeNonNullish(node, type);
            }
        }
    }
    // A check can still appear to fall through to the bytecode verifier.
    // Close that edge before a join with a scalar accumulator.
    if (type->IsNeverType()) {
        EmitNeverError(node);
    }
    SetAccumulatorType(type);
}

void CodeGen::AssumeNonNullish(const ir::AstNode *node, checker::Type const *targetType)
{
    auto const *nullishType = GetAccumulatorType();
    ES2PANDA_ASSERT(nullishType != nullptr);
    checker::RuntimeTypeQuery runtimeTypes(Checker()->Types());
    if (!Checker()->Relation()->IsDisjointFromNull(nullishType) ||
        !(runtimeTypes.GetForEmission(nullishType) == runtimeTypes.GetForEmission(targetType))) {
        EmitCheckCast(node, ToAssemblerType(targetType), true);
    }
    SetAccumulatorType(targetType);
}

void CodeGen::EmitNullishException(const ir::AstNode *node)
{
    RegScope ra(this);
    VReg exception = AllocReg();
    VReg messageReg = AllocReg();
    VReg optionsReg = AllocReg();

    LoadAccumulatorUndefined(node);
    StoreAccumulator(node, messageReg);
    LoadAccumulatorUndefined(node);
    StoreAccumulator(node, optionsReg);

    Ra().Emit<InitobjShort>(node, AssemblerSignatureReference(Signatures::BUILTIN_NULLPOINTER_ERROR_CTOR), messageReg,
                            optionsReg);
    SetAccumulatorType(Checker()->GlobalObjectType());
    StoreAccumulator(node, exception);

    EmitThrow(node, exception);
    SetAccumulatorType(nullptr);
}

void CodeGen::EmitNeverError(const ir::AstNode *node)
{
    auto *savedAccType = GetAccumulatorType();
    RegScope rs(this);
    VReg exception = AllocReg();
    CallExact(node, Signatures::BUILTIN_RUNTIME_CREATE_NEVER_ERROR);
    SetAccumulatorType(Checker()->GlobalObjectType());
    StoreAccumulator(node, exception);
    EmitThrow(node, exception);
    SetAccumulatorType(savedAccType);
}

template <typename Equality, typename Branch>
void CodeGen::BinaryEqualityCondition(const ir::AstNode *node, VReg lhs, Label *ifFalse)
{
    if (targetType_->IsReferenceType()) {
        RegScope scope(this);
        auto rhs = AllocReg();
        StoreAccumulator(node, rhs);
        Ra().Emit<Equality>(node, lhs, rhs);
        Sa().Emit<Branch>(node, ifFalse);
        SetAccumulatorType(Checker()->GlobalBooleanType());
        return;
    }

    // Reference equality produces true on a match. Primitive comparison
    // produces zero on a match, so its failure branch has the opposite sense.
    if constexpr (std::is_same_v<Branch, Jeqz>) {
        BinaryRelationCondition<Jne, Jnez>(node, lhs, ifFalse);
    } else {
        BinaryRelationCondition<Jeq, Jeqz>(node, lhs, ifFalse);
    }
}

// Produce the sign of rhs - lhs, as cmp.64 does. Rounding the integer
// to double preserves every strict ordering. Only a tie can hide the
// difference between the integer and the represented floating-point value.
void CodeGen::CompareLongAndDouble(const ir::AstNode *node, VReg lhs, bool nanGreater)
{
    RegScope scope(this);
    auto rhs = AllocReg();
    StoreAccumulator(node, rhs);
    bool integerOnLeft = GetVRegType(lhs)->IsLongType();
    auto integer = integerOnLeft ? lhs : rhs;
    auto real = integerOnLeft ? rhs : lhs;
    auto *done = AllocLabel();

    // Compare integer against real, then reverse once if it was on the left.
    LoadAccumulator(node, integer);
    Sa().Emit<I64tof64>(node);
    if (nanGreater != integerOnLeft) {
        Ra().Emit<FcmpgWide>(node, real);
    } else {
        Ra().Emit<FcmplWide>(node, real);
    }
    Sa().Emit<Jnez>(node, done);

    // A tie is integral. The only possible tie outside the signed range
    // is +2^63, which exceeds every long, including Long.MAX_VALUE.
    auto *inRange = AllocLabel();
    LoadNumber(node, checker::TypeFlag::DOUBLE, 0x1p63);
    Ra().Emit<FcmplWide>(node, real);
    Sa().Emit<Jnez>(node, inRange);
    Sa().Emit<Ldai>(node, -1);
    JumpTo(node, done);

    SetLabel(node, inRange);
    LoadAccumulator(node, real);
    Sa().Emit<F64toi64>(node);
    Ra().Emit<CmpWide>(node, integer);
    Sa().Emit<Neg>(node);

    SetLabel(node, done);
    if (integerOnLeft) {
        Sa().Emit<Neg>(node);
    }
    SetAccumulatorType(Checker()->GlobalIntType());
}

template <typename IntCompare, typename CondCompare>
void CodeGen::BinaryRelationCondition(const ir::AstNode *node, VReg lhs, Label *ifFalse)
{
    auto typeKind = checker::Checker::TypeKind(targetType_);
    if (targetType_->IsStringType()) {
        RegScope scope(this);
        auto rhs = MoveAccToReg(node);
        CallExactDevirtual(node, Signatures::BUILTIN_STRING_COMPARE_TO, lhs, rhs);
        SetAccumulatorType(Checker()->GlobalIntType());
        StoreAccumulator(node, lhs);
        LoadNumber(node, checker::TypeFlag::INT, 0);
        typeKind = checker::TypeFlag::INT;
    }

    switch (typeKind) {
        case checker::TypeFlag::DOUBLE: {
            if (GetVRegType(lhs)->IsLongType() || GetAccumulatorType()->IsLongType()) {
                CompareLongAndDouble(node, lhs, std::is_same_v<CondCompare, Jgez> || std::is_same_v<CondCompare, Jgtz>);
                Sa().Emit<CondCompare>(node, ifFalse);
            } else {
                BinaryFloatingPointComparison<FcmpgWide, FcmplWide, CondCompare>(node, lhs, ifFalse);
            }
            break;
        }
        case checker::TypeFlag::FLOAT: {
            BinaryFloatingPointComparison<Fcmpg, Fcmpl, CondCompare>(node, lhs, ifFalse);
            break;
        }
        case checker::TypeFlag::LONG: {
            BinaryNumberComparison<CmpWide, CondCompare>(node, lhs, ifFalse);
            break;
        }
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::INT: {
            Ra().Emit<IntCompare>(node, lhs, ifFalse);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(Checker()->GlobalBooleanType());
}

template <typename IntOp, typename LongOp, typename FloatOp, typename DoubleOp>
void CodeGen::BinaryArithmetic(ir::AstNode const *node, VReg reg, checker::Type const *type)
{
    auto typeKind = checker::Checker::TypeKind(type);

    switch (typeKind) {
        case checker::TypeFlag::DOUBLE: {
            Ra().Emit<DoubleOp>(node, reg);
            SetAccumulatorType(Checker()->GlobalDoubleType());
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Ra().Emit<FloatOp>(node, reg);
            SetAccumulatorType(Checker()->GlobalFloatType());
            break;
        }
        default: {
            BinaryBitwiseArithmetic<IntOp, LongOp>(node, reg, type);
            return;
        }
    }
}

template <typename IntOp, typename LongOp>
void CodeGen::BinaryBitwiseArithmetic(ir::AstNode const *node, VReg reg, checker::Type const *type)
{
    auto typeKind = checker::Checker::TypeKind(type);

    switch (typeKind) {
        case checker::TypeFlag::LONG: {
            Ra().Emit<LongOp>(node, reg);
            SetAccumulatorType(Checker()->GlobalLongType());
            break;
        }
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::INT: {
            Ra().Emit<IntOp>(node, reg);
            SetAccumulatorType(Checker()->GlobalIntType());
            break;
        }
        case checker::TypeFlag::BOOLEAN: {
            Ra().Emit<IntOp>(node, reg);
            SetAccumulatorType(Checker()->GlobalBooleanType());
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void CodeGen::CompileStatements(const ArenaVector<ir::Statement *> &statements)
{
    for (const auto *stmt : statements) {
        Compile(stmt);
    }
}

void CodeGen::LogicalNot(const ir::AstNode *node)
{
    ResolveConditionalResultIfFalse<true, false>(node);
    Sa().Emit<Xori>(node, 1);
    SetAccumulatorType(Checker()->GlobalBooleanType());
}

void CodeGen::LoadAccumulatorBoolean(const ir::AstNode *node, bool value)
{
    Sa().Emit<Ldai>(node, value ? 1 : 0);
    SetAccumulatorType(Checker()->GlobalBooleanType());
    ApplyConversion(node, Checker()->GlobalBooleanType());
}

void CodeGen::LoadAccumulatorString(const ir::AstNode *node, util::StringView str)
{
    Sa().Emit<LdaStr>(node, str);
    SetAccumulatorType(Checker()->GlobalBuiltinStringType());
}

void CodeGen::LoadAccumulatorUndefined(const ir::AstNode *node)
{
    Sa().Emit<LdaNull>(node);
    SetAccumulatorType(Checker()->GlobalUndefinedType());
}

void CodeGen::LoadAccumulatorNull([[maybe_unused]] const ir::AstNode *node)
{
    Sa().Emit<EtsLdnullvalue>(node);
    SetAccumulatorType(Checker()->GlobalNullType());
}

void CodeGen::LoadAccumulatorChar(const ir::AstNode *node, char16_t value)
{
    Sa().Emit<Ldai>(node, value);
    SetAccumulatorType(Checker()->GlobalCharType());
    ApplyConversion(node, Checker()->GlobalCharType());
}

void CodeGen::Unary(const ir::AstNode *node, lexer::TokenType op)
{
    switch (op) {
        case lexer::TokenType::PUNCTUATOR_PLUS:
            break;  // NOP -> Unary numeric promotion is performed
        case lexer::TokenType::PUNCTUATOR_MINUS:
            UnaryMinus(node);
            break;
        case lexer::TokenType::PUNCTUATOR_TILDE:
            UnaryTilde(node);
            break;
        case lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK:
            LogicalNot(node);
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

void CodeGen::UnaryMinus(const ir::AstNode *node)
{
    ES2PANDA_ASSERT(GetAccumulatorType() != nullptr);
    if (GetAccumulatorType()->IsBigIntType()) {
        const VReg value = AllocReg();
        StoreAccumulator(node, value);
        CallExact(node, Signatures::BUILTIN_BIGINT_NEGATE, value);
        return;
    }

    switch (checker::Checker::TypeKind(GetAccumulatorType())) {
        case checker::TypeFlag::LONG: {
            Sa().Emit<NegWide>(node);
            break;
        }
        case checker::TypeFlag::INT:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::BYTE: {
            Sa().Emit<Neg>(node);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Sa().Emit<FnegWide>(node);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Sa().Emit<Fneg>(node);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void CodeGen::UnaryTilde(const ir::AstNode *node)
{
    ES2PANDA_ASSERT(GetAccumulatorType() != nullptr);
    if (GetAccumulatorType()->IsBigIntType()) {
        const VReg value = AllocReg();
        StoreAccumulator(node, value);
        CallExact(node, Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_NOT, value);
        SetAccumulatorType(Checker()->GlobalBigIntType());
        return;
    }

    switch (checker::Checker::TypeKind(GetAccumulatorType())) {
        case checker::TypeFlag::LONG: {
            Sa().Emit<NotWide>(node);
            break;
        }
        case checker::TypeFlag::INT:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::BYTE: {
            Sa().Emit<Not>(node);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void CodeGen::EmitStringConversion(ir::AstNode const *origin, checker::Type const *parameter)
{
    RegScope scope(this);
    if (GetAccumulatorType()->IsNeverType() || parameter->IsStringType()) {
        return;
    }
    if (GetAccumulatorType()->IsVoidType()) {
        LoadAccumulatorUndefined(origin);
    }
    auto value = AllocReg();
    StoreAccumulator(origin, value);
    if (parameter->IsAnyType()) {
        ToString(origin, value);
        return;
    }

    // The VM constructor takes unboxed characters. The FixedArray overload
    // must unwrap the elements in order, preserving failures on missing values.
    ES2PANDA_ASSERT(parameter->IsArrayType() && !parameter->AsArrayType()->IsValueArray());
    CallExact(origin, Signatures::BUILTIN_TO_CHAR_ARRAY, value);
    Ra().Emit<StaObj>(origin, value);
    Ra().Emit<InitobjShort>(origin, AssemblerSignatureReference(Signatures::BUILTIN_STRING_CTOR_CHARS), value,
                            dummyReg_);
    SetAccumulatorType(Checker()->GlobalBuiltinStringType());
}

struct PrimitiveStringMethods {
    std::string_view format;
    std::string_view append;
};

static PrimitiveStringMethods StringMethods(checker::Type const *type)
{
    using checker::TypeFlag;
    switch (checker::Checker::TypeKind(type)) {
        case TypeFlag::BOOLEAN:
            return {Signatures::BUILTIN_STRING_BUILDER_TO_STRING_BOOLEAN,
                    Signatures::BUILTIN_STRING_BUILDER_APPEND_BOOLEAN};
        case TypeFlag::CHAR:
            return {Signatures::BUILTIN_STRING_BUILDER_TO_STRING_CHAR, Signatures::BUILTIN_STRING_BUILDER_APPEND_CHAR};
        case TypeFlag::BYTE:
        case TypeFlag::SHORT:
        case TypeFlag::INT:
            return {Signatures::BUILTIN_STRING_BUILDER_TO_STRING_INT, Signatures::BUILTIN_STRING_BUILDER_APPEND_INT};
        case TypeFlag::LONG:
            return {Signatures::BUILTIN_STRING_BUILDER_TO_STRING_LONG, Signatures::BUILTIN_STRING_BUILDER_APPEND_LONG};
        case TypeFlag::FLOAT:
            return {Signatures::BUILTIN_STRING_BUILDER_TO_STRING_FLOAT,
                    Signatures::BUILTIN_STRING_BUILDER_APPEND_FLOAT};
        case TypeFlag::DOUBLE:
            return {Signatures::BUILTIN_STRING_BUILDER_TO_STRING_DOUBLE,
                    Signatures::BUILTIN_STRING_BUILDER_APPEND_DOUBLE};
        default:
            ES2PANDA_UNREACHABLE();
    }
}

void CodeGen::ToString(const ir::AstNode *node, VReg arg)
{
    const auto regType = GetVRegType(arg);
    if (regType->IsReferenceType()) {
        if (regType->IsStringType()) {
            LoadAccumulator(node, arg);
            return;
        }

        // A source-level non-nullish fact does not necessarily give the bytecode
        // value an Object representation: a generic value may still have type Y.
        // The Object receiver ABI requires both the value fact and runtime view.
        auto *object = Checker()->GlobalObjectType();
        if (Checker()->Relation()->IsSubtypeOf(regType, object) &&
            Checker()->Relation()->IsRuntimeSubtypeOf(regType, object)) {
            CallVirtual(node, Signatures::BUILTIN_OBJECT_TO_STRING, arg);
        } else {
            CallExact(node, Signatures::BUILTIN_RUNTIME_TO_STRING_STUB, arg);
        }
        SetAccumulatorType(Checker()->GlobalBuiltinStringType());
        return;
    }

    CallExact(node, StringMethods(regType).format, arg);
    SetAccumulatorType(Checker()->GlobalBuiltinStringType());
}

void CodeGen::AppendAccumulatorToStringBuilder(const ir::AstNode *node, VReg builder)
{
    if (GetAccumulatorType()->IsReferenceType() && !GetAccumulatorType()->IsStringType()) {
        ToString(node, MoveAccToReg(node));
    }

    auto signature = GetAccumulatorType()->IsStringType() ? Signatures::BUILTIN_STRING_BUILDER_APPEND_BUILTIN_STRING
                                                          : StringMethods(GetAccumulatorType()).append;
    VReg arg0 = AllocReg();
    StoreAccumulator(node, arg0);

    CallExactDevirtual(node, signature, builder, arg0);
    SetAccumulatorType(Checker()->GetGlobalTypesHolder()->GlobalStringBuilderBuiltinType());
}


bool CodeGen::EmitBigIntBinary(ir::BinaryExpression const *node, Label *ifFalse)
{
    auto *operation = node->OperationType();
    if (operation == nullptr || !operation->IsBigIntType()) {
        return false;
    }
    auto signature = tir::BigIntOperator(node->OperatorType());
    if (signature.empty()) {
        return false;
    }
    ES2PANDA_ASSERT(ifFalse == nullptr || node->IsOrderedComparison());

    auto *checker = Checker();
    // Unbox supplied the primitive operand in its comparison representation.
    // LEGACY: floating-point ordering rounds the bigint to double, so
    // 9007199254740993n can compare <= 2^53. Integral ordering is exact.
    bool const floating = node->Left()->TsType()->IsDoubleType() || node->Right()->TsType()->IsDoubleType();
    auto *type = floating ? checker->GlobalDoubleType() : operation;
    auto ttctx = TargetTypeContext(this, type);
    RegScope scope(this);
    auto emitOperand = [this, checker, floating](ir::Expression const *operand) {
        Compile(operand);
        if (operand->TsType()->IsBigIntType()) {
            ApplyConversion(operand, checker->GlobalBigIntType());
            if (floating) {
                CallExactDevirtual(operand, Signatures::BUILTIN_BIGINT_DOUBLE_VALUE, MoveAccToReg(operand));
                SetAccumulatorType(checker->GlobalDoubleType());
            }
        } else if (!floating) {
            ES2PANDA_ASSERT(GetAccumulatorType()->IsLongType());
            CreateBigIntObject(operand, MoveAccToReg(operand), Signatures::BUILTIN_BIGINT_CTOR_LONG);
        }
    };
    emitOperand(node->Left());
    auto lhs = MoveAccToReg(node->Left());
    emitOperand(node->Right());

    if (floating) {
        auto *failure = ifFalse == nullptr ? AllocLabel() : ifFalse;
        Condition(node, node->OperatorType(), lhs, failure);
        if (ifFalse == nullptr) {
            ToBinaryResult(node, failure);
        }
    } else {
        CallExact(node, signature, lhs, MoveAccToReg(node->Right()));
        SetAccumulatorType(node->IsOrderedComparison() ? checker->GlobalBooleanType() : operation);
        if (ifFalse != nullptr) {
            BranchIfFalse(node, ifFalse);
        }
    }
    return true;
}

void CodeGen::BuildString(const ir::Expression *node)
{
    std::vector<ir::Expression const *> parts;
    auto add = [&](ir::Expression const *item) {
        parts.push_back(item);
        return true;
    };
    auto const op = node->IsTemplateLiteral() ? tir::StringOperation::INTERPOLATION : tir::StringOperation::ADDITION;
    tir::VisitStringParts(node, add);
    EmitStringParts(node, node->TsType(), op, Span<ir::Expression const *const>(parts));
}

template <class Element>
void CodeGen::EmitStringParts(ir::AstNode const *node, checker::Type const *type, tir::StringOperation operation,
                              Span<Element const *const> parts)
{
    auto const concat = Context()->config->options->IsEtsStringsConcat();
    if (parts.Empty()) {
        LoadAccumulatorString(node, "");
        return;
    }
    RegScope scope(this);
    auto const result = AllocReg();
    auto const argument = AllocReg();
    if (!concat && operation == tir::StringOperation::INTERPOLATION) {
        Ra().Emit<InitobjShort, 0>(node, AssemblerSignatureReference(Signatures::BUILTIN_STRING_BUILDER_CTOR),
                                   dummyReg_, dummyReg_);
        SetAccumulatorType(Checker()->GlobalStringBuilderBuiltinType());
        StoreAccumulator(node, result);
    }
    auto evaluate = [&](Element const *part) -> ir::AstNode const * {
        ir::AstNode const *origin;
        if constexpr (std::is_same_v<Element, tir::Value>) {
            EmitValue(*part);
            origin = part->origin;
        } else {
            Compile(part);
            origin = part;
        }
        if (GetAccumulatorType()->IsVoidType()) {
            LoadAccumulatorUndefined(origin);
        }
        return origin;
    };
    bool first = true;
    auto append = [&](ir::AstNode const *origin) {
        if (!concat && (!first || operation == tir::StringOperation::INTERPOLATION)) {
            AppendAccumulatorToStringBuilder(origin, result);
            return;
        }
        if (!GetAccumulatorType()->IsStringType()) {
            StoreAccumulator(origin, argument);
            ToString(origin, argument);
        }
        if (!concat) {
            StoreAccumulator(origin, argument);
            Ra().Emit<InitobjShort>(node, AssemblerSignatureReference(Signatures::BUILTIN_STRING_BUILDER_CTOR_STRING),
                                    argument, dummyReg_);
            SetAccumulatorType(Checker()->GlobalStringBuilderBuiltinType());
        } else if (!first) {
            StoreAccumulator(origin, argument);
            CallExact(node, Signatures::BUILTIN_STRING_BUILDER_CONCAT_STRING, result, argument);
            SetAccumulatorType(Checker()->GlobalBuiltinStringType());
        }
        StoreAccumulator(node, result);
        first = false;
    };
    for (size_t i = 0; i < parts.Size(); ++i) {
        RegScope temps(this);
        auto *origin = evaluate(parts[i]);
        if (GetAccumulatorType()->IsNeverType()) {
            return;
        }
        // A left operand's toString() may run user code. The right operand
        // must have completed before that conversion begins.
        if (i == 0 && operation == tir::StringOperation::ADDITION && !GetAccumulatorType()->IsStringType()) {
            auto lhs = MoveAccToReg(origin);
            auto *right = evaluate(parts[++i]);
            if (GetAccumulatorType()->IsNeverType()) {
                return;
            }
            auto rhs = MoveAccToReg(right);
            LoadAccumulator(origin, lhs);
            append(origin);
            LoadAccumulator(right, rhs);
            origin = right;
        }
        append(origin);
    }
    if (concat) {
        LoadAccumulator(node, result);
    } else {
        CallExact(node, Signatures::BUILTIN_STRING_BUILDER_TO_STRING, result);
    }
    SetAccumulatorType(type);
}

void CodeGen::NewObject(const ir::AstNode *const node, const util::StringView name, VReg athis)
{
    Ra().Emit<Newobj>(node, athis, AssemblerReference(name));
    SetVRegType(athis, Checker()->GlobalObjectType());
}

void CodeGen::AllocateArrayStorage(const ir::AstNode *node, VReg array, VReg length, const checker::Type *type)
{
    if (type->IsArrayType()) {
        NewArray(node, array, length, type);
    } else {
        RegScope temps(this);
        LoadAccumulatorUndefined(node);
        CallExact(node, Signatures::BUILTIN_ARRAY_CREATE, length, MoveAccToReg(node));
        SetAccumulatorType(type);
        StoreAccumulator(node, array);
    }
}

void CodeGen::InitializeArrayElement(const ir::AstNode *node, VReg array, VReg index, const checker::Type *element)
{
    if (GetVRegType(array)->IsArrayType()) {
        StoreArrayElement(node, array, index, element);
    } else {
        auto item = MoveAccToReg(node);
        Ra().Emit<CallVirt, 3>(node, AssemblerSignatureReference(Signatures::BUILTIN_ARRAY_SET), array, index, item,
                               dummyReg_);
    }
}

void CodeGen::EmitArray(const ir::AstNode *node, const checker::Type *type, tir::Operands elements)
{
    if (type->IsTupleType()) {
        auto *wrapper = type->AsTupleType()->GetWrapperType();
        auto *constructor = wrapper->ConstructSignatures(Context()->GetChecker()).front();
        EmitCall({{tir::CallSite::Kind::CONSTRUCT, node, wrapper, constructor}, elements});
        return;
    }

    EmitArrayElements(node, type, elements);
}

template <class Element>
void CodeGen::EmitArrayInput(Element const *value, checker::Type const *target)
{
    if constexpr (std::is_same_v<Element, tir::Value>) {
        EmitValue(*value);
    } else {
        TargetTypeContext context(this, target);
        Compile(value);
        ApplyConversion(value, target);
    }
}

void CodeGen::EmitArrayAllocation(ir::AstNode const *node, checker::Type const *type, tir::Operands arguments)
{
    ES2PANDA_ASSERT(arguments.Size() == 1U || arguments.Size() == 2U);
    EmitArrayAllocation(node, type, arguments[0], arguments.Size() == 1U ? nullptr : arguments[1]);
}

template <class Element>
void CodeGen::EmitArrayAllocation(ir::AstNode const *node, checker::Type const *type, Element const *length,
                                  Element const *fill)
{
    RegScope scope(this);
    EmitArrayInput(length, Checker()->GlobalIntType());
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    auto size = MoveAccToReg(node);
    if (type->IsResizableArrayType()) {
        ES2PANDA_ASSERT(fill != nullptr);
        EmitArrayInput(fill, Checker()->GlobalAnyType());
        if (!GetAccumulatorType()->IsNeverType()) {
            CallExact(node, Signatures::BUILTIN_ARRAY_CREATE, size, MoveAccToReg(node));
            SetAccumulatorType(type);
        }
        return;
    }
    auto array = AllocReg();
    if (fill == nullptr) {
        NewArray(node, array, size, type);
        LoadAccumulator(node, array);
        return;
    }
    // Both constructor arguments are evaluated before allocation. In
    // particular, a zero length must not skip the second argument.
    EmitArrayInput(fill, tir::ArrayElementType(Checker(), type));
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    auto value = MoveAccToReg(node);
    NewArray(node, array, size, type);
    InitializeArray(node, type, array, [size]() { return size; }, [&]() { LoadAccumulator(node, value); });
}

template <class Element>
void CodeGen::EmitArrayElements(ir::AstNode const *node, checker::Type const *type, Span<Element const *const> elements)
{
    RegScope scope(this);
    auto array = AllocReg();
    auto index = AllocReg();
    auto *elementType = tir::ArrayElementType(Checker(), type);
    TargetTypeContext context(this, Checker()->GlobalIntType());
    LoadNumber(node, checker::TypeFlag::INT, static_cast<int32_t>(elements.Size()));
    StoreAccumulator(node, index);
    AllocateArrayStorage(node, array, index, type);

    // Only the fresh container is written during initialization, including
    // when the consumer sees it through a readonly rest parameter.
    for (uint32_t i = 0; i < elements.Size(); ++i) {
        RegScope temps(this);
        auto *value = elements[i];
        LoadNumber(node, checker::TypeFlag::INT, i);
        StoreAccumulator(node, index);
        EmitArrayInput(value, elementType);
        ir::AstNode const *origin;
        if constexpr (std::is_same_v<Element, tir::Value>) {
            origin = value->origin;
        } else {
            origin = value;
        }
        if (GetAccumulatorType()->IsNeverType()) {
            return;
        }
        InitializeArrayElement(origin, array, index, elementType);
    }
    LoadAccumulator(node, array);
}

void CodeGen::EmitArrayCopy(ir::AstNode const *node, tir::ArrayCopy const &copy)
{
    RegScope scope(this);
    EmitValue(*copy.input);
    if (GetAccumulatorType()->IsNeverType()) {
        return;
    }
    auto source = MoveAccToReg(copy.input->origin);
    auto readLength = [&]() {
        if (copy.calls) {
            EmitInvocation(copy.calls->length, source, 1U);
        } else {
            LoadArrayLength(node, source);
        }
        return MoveAccToReg(node);
    };
    auto length = readLength();
    auto result = AllocReg();
    AllocateArrayStorage(node, result, length, copy.type);
    AllocateLocal(copy.element);

    // In a resizable array the length getter and indexed read are virtual.
    // Preserve the original test before each copy, including the final test.
    auto limit = [&]() { return copy.calls ? readLength() : length; };
    InitializeArray(node, copy.type, result, limit, [&]() {
        if (copy.calls) {
            auto index = MoveAccToReg(node);
            LoadAccumulator(node, source);
            auto first = MoveAccToReg(node);
            LoadAccumulator(node, index);
            MoveAccToReg(node);
            EmitInvocation(copy.calls->element, first, 2U);
        } else {
            LoadArrayElement(node, source, copy.element->TsType(), nullptr);
        }
        StoreAccumulator(node, RegisterFor(copy.element));
        EmitValue(*copy.converted);
    });
}

template <class Limit, class Load>
void CodeGen::InitializeArray(ir::AstNode const *node, checker::Type const *type, VReg result, Limit limit, Load load)
{
    auto index = AllocReg();
    MoveImmediateToRegister(node, index, checker::TypeFlag::INT, int32_t {0});
    auto *next = AllocLabel();
    auto *end = AllocLabel();
    SetLabel(node, next);
    {
        RegScope temps(this);
        auto length = limit();
        LoadAccumulator(node, index);
        JumpCompareRegister<Jge>(node, length, end);
        load();
        InitializeArrayElement(node, result, index, tir::ArrayElementType(Checker(), type));
    }
    LoadAccumulator(node, index);
    EmitImmediate(node, lexer::TokenType::PUNCTUATOR_PLUS, 1);
    StoreAccumulator(node, index);
    JumpTo(node, next);
    SetLabel(node, end);
    LoadAccumulator(node, result);
    SetAccumulatorType(type);
}

void CodeGen::NewArray(const ir::AstNode *const node, const VReg arr, const VReg dim,
                       const checker::Type *const arrType)
{
    auto str = ToAssemblerType(arrType);
    const auto res = ProgElement()->Strings().emplace(str);

    Ra().Emit<Newarr>(node, arr, dim, AssemblerReference(util::StringView(*res.first)));
    SetVRegType(arr, arrType);
}

void CodeGen::LoadArrayLength(const ir::AstNode *node, VReg arrayReg)
{
    Ra().Emit<Lenarr>(node, arrayReg);
    SetAccumulatorType(Checker()->GlobalIntType());
}

void CodeGen::LoadArrayElement(const ir::AstNode *node, VReg objectReg, const checker::Type *type,
                               const checker::Type *unchecked)
{
    auto *elementType = tir::ArrayElementType(Checker(), GetVRegType(objectReg));
    if (elementType->IsReferenceType()) {
        Ra().Emit<LdarrObj>(node, objectReg);
        // A reference array can contain an undefined slot even when viewed as
        // FixedArray<Int>. The load itself must throw, including in an expression statement.
        if (Checker()->Relation()->IsDisjointFromUndefined(elementType)) {
            EmitNullcheck(node);
        }
        GuardUncheckedType(node, unchecked, type);
        return;
    }
    switch (checker::Checker::TypeKind(elementType)) {
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::BYTE: {
            Ra().Emit<Ldarr8>(node, objectReg);
            break;
        }
        case checker::TypeFlag::CHAR: {
            Ra().Emit<Ldarru16>(node, objectReg);
            break;
        }
        case checker::TypeFlag::SHORT: {
            Ra().Emit<Ldarr16>(node, objectReg);
            break;
        }
        case checker::TypeFlag::INT: {
            Ra().Emit<Ldarr>(node, objectReg);
            break;
        }
        case checker::TypeFlag::LONG: {
            Ra().Emit<LdarrWide>(node, objectReg);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Ra().Emit<Fldarr32>(node, objectReg);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Ra().Emit<FldarrWide>(node, objectReg);
            break;
        }

        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    SetAccumulatorType(elementType);
}

void CodeGen::StoreArrayElement(const ir::AstNode *node, VReg objectReg, VReg index, const checker::Type *elementType)
{
    // Array stores leave the converted RHS in the accumulator, just like field
    // stores. Its type can be narrower than the element slot: an assignment to
    // Object[] can still yield the concrete lambda object used by a following call.
    if (elementType->IsReferenceType()) {
        Ra().Emit<StarrObj>(node, objectReg, index);
        return;
    }
    switch (checker::Checker::TypeKind(elementType)) {
        case checker::TypeFlag::BOOLEAN:
        case checker::TypeFlag::BYTE: {
            Ra().Emit<Starr8>(node, objectReg, index);
            break;
        }
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::SHORT: {
            Ra().Emit<Starr16>(node, objectReg, index);
            break;
        }
        case checker::TypeFlag::INT: {
            Ra().Emit<Starr>(node, objectReg, index);
            break;
        }
        case checker::TypeFlag::LONG: {
            Ra().Emit<StarrWide>(node, objectReg, index);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            Ra().Emit<Fstarr32>(node, objectReg, index);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            Ra().Emit<FstarrWide>(node, objectReg, index);
            break;
        }

        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void CodeGen::FloatIsNaN(const ir::AstNode *node)
{
    Ra().Emit<CallAccShort, 0>(node, AssemblerSignatureReference(Signatures::BUILTIN_FLOAT_IS_NAN), dummyReg_, 0);
    SetAccumulatorType(Checker()->GlobalBooleanType());
}

void CodeGen::DoubleIsNaN(const ir::AstNode *node)
{
    Ra().Emit<CallAccShort, 0>(node, AssemblerSignatureReference(Signatures::BUILTIN_DOUBLE_IS_NAN), dummyReg_, 0);
    SetAccumulatorType(Checker()->GlobalBooleanType());
}

void CodeGen::ThrowException(const ir::Expression *expr)
{
    RegScope rs(this);

    Compile(expr);
    ThrowAccumulator(expr);
}

void CodeGen::ThrowAccumulator(const ir::AstNode *node)
{
    if (!GetAccumulatorType()->IsNeverType()) {
        EmitThrow(node, MoveAccToReg(node));
    }
}

bool CodeGen::ExtendWithFinalizer(ir::AstNode const *node, ir::AstNode const *originalNode)
{
    ir::AstNode const *target = nullptr;
    if (originalNode->IsBreakStatement()) {
        target = originalNode->AsBreakStatement()->Target();
    } else if (originalNode->IsContinueStatement()) {
        target = originalNode->AsContinueStatement()->Target();
    }
    return ExtendWithFinalizer(node, originalNode, target, nullptr);
}

bool CodeGen::ExtendWithFinalizer(ir::AstNode const *node, ir::AstNode const *originalNode,
                                  ir::AstNode const *target, Label *previousFinalizer)
{
    ES2PANDA_ASSERT(originalNode != nullptr);

    if (node == nullptr || !node->IsStatement()) {
        return false;
    }

    if (node == target) {
        return false;
    }

    if (node->IsTryStatement() && node->AsTryStatement()->HasFinalizer()) {
        auto context = activeTryContexts_.find(node->AsTryStatement());
        ES2PANDA_ASSERT(context != activeTryContexts_.end());
        Label *beginLabel = nullptr;

        if (previousFinalizer == nullptr) {
            beginLabel = AllocLabel();
            Branch(originalNode, beginLabel);
        } else {
            beginLabel = previousFinalizer;
        }

        Label *endLabel = AllocLabel();

        // An abrupt finalizer replaces this pending completion. Its own source
        // jumps will unwind outer finalizers; do not also schedule the replaced
        // return through them with an unrelated operand/result convention.
        if (Context()->unreachableExits.count(node->AsTryStatement()->FinallyBlock()) == 0 &&
            node->Parent() != nullptr &&
            node->Parent()->IsStatement()) {
            if (!ExtendWithFinalizer(node->Parent(), originalNode, target, endLabel)) {
                endLabel = nullptr;
            }
        } else {
            endLabel = nullptr;
        }

        LabelPair insertion = compiler::LabelPair(beginLabel, endLabel);

        context->second->finalizerInsertions_.emplace_back(insertion, originalNode->AsStatement());

        return true;
    }

    auto *parent = node->Parent();

    if (parent == nullptr || !parent->IsStatement()) {
        return false;
    }

    if (parent->IsTryStatement() && node->IsBlockStatement() &&
        parent->AsTryStatement()->FinallyBlock() == node->AsBlockStatement()) {
        parent = parent->Parent();
    }

    return ExtendWithFinalizer(parent, originalNode, target, previousFinalizer);
}

util::StringView CodeGen::ToAssemblerType(const es2panda::checker::Type *type) const
{
    ES2PANDA_ASSERT(type != nullptr && type->IsReferenceType());

    auto const &view = checker::RuntimeTypeQuery(type->Domain()).GetForEmission(type);
    return util::StringView(Emitter()->AddDependence(Dependencies(), view.name.Mutf8()));
}

template <typename T>
void CodeGen::LoadNumber(const ir::AstNode *node, checker::TypeFlag typeKind, T number)
{
    switch (typeKind) {
        case checker::TypeFlag::FLOAT:
            Sa().Emit<Fldai>(node, static_cast<float>(number));
            SetAccumulatorType(Checker()->GlobalFloatType());
            break;
        case checker::TypeFlag::DOUBLE:
            Sa().Emit<FldaiWide>(node, static_cast<double>(number));
            SetAccumulatorType(Checker()->GlobalDoubleType());
            break;
        case checker::TypeFlag::BYTE: {
            Sa().Emit<Ldai>(node, static_cast<checker::ByteType::UType>(number));
            SetAccumulatorType(Checker()->GlobalByteType());
            break;
        }
        case checker::TypeFlag::CHAR: {
            Sa().Emit<Ldai>(node, static_cast<checker::CharType::UType>(number));
            SetAccumulatorType(Checker()->GlobalCharType());
            break;
        }
        case checker::TypeFlag::SHORT: {
            Sa().Emit<Ldai>(node, static_cast<checker::ShortType::UType>(number));
            SetAccumulatorType(Checker()->GlobalShortType());
            break;
        }
        case checker::TypeFlag::INT: {
            Sa().Emit<Ldai>(node, static_cast<checker::IntType::UType>(number));
            SetAccumulatorType(Checker()->GlobalIntType());
            break;
        }
        case checker::TypeFlag::LONG: {
            Sa().Emit<LdaiWide>(node, static_cast<checker::LongType::UType>(number));
            SetAccumulatorType(Checker()->GlobalLongType());
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

}  // namespace ark::es2panda::compiler
