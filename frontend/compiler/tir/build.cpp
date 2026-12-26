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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/controlFlow.h"
#include "checker/declarations.h"
#include "checker/iteration.h"
#include "checker/literalValue.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/memberAccess.h"
#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/ets/defaultParametersLowering.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "compiler/tir/stringConcat.h"
#include "compiler/tir/transform.h"
#include "compiler/tir/unionDispatch.h"
#include "compiler/tir/value.h"
#include "generated/signatures.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/intrinsicInfo.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsNonNullExpression.h"
#include "util/helpers.h"
#include "util/options.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <array>
#include <optional>
#include <utility>

namespace ark::es2panda::tir {

Value const *ValueBuilder::Read(varbinder::LocalVariable const *variable, checker::Type const *refinement) const
{
    return ctx_->Allocator()->New<Value>(Value {origin_, LocalRead {variable, refinement}});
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

Value const *ValueBuilder::VirtualCall(checker::Signature const *method, Value const *receiver,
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
    return ctx_->Allocator()->New<Value>(Value {origin_, Call {site, std::move(inputs)}});
}

Value const *ValueBuilder::Element(Value const *array, Value const *index, Value const *store) const
{
    if (array == nullptr || !array->Type()->IsArrayType() || index == nullptr ||
        !ArrayAccess::IsIndexType(index->Type())) {
        return nullptr;
    }
    auto *type = array->Type();
    auto *element = ArrayElementType(ctx_->GetChecker(), type);
    ArrayAccess access {array, type, element, ArrayAccess::Element {index, nullptr}};
    if (store != nullptr) {
        if (type->HasTypeFlag(checker::TypeFlag::READONLY) ||
            !ctx_->GetChecker()->Relation()->IsSubtypeOf(store->Type(), element)) {
            return nullptr;
        }
        access.type = store->Type();
        access.operation = ArrayAccess::Store {index, store};
    }
    return ctx_->Allocator()->New<Value>(Value {origin_, access});
}

Value const *ValueBuilder::Cast(Value const *input, checker::Type const *type) const
{
    if (input == nullptr || type == nullptr || !input->Type()->IsReferenceType() || !type->IsReferenceType()) {
        return nullptr;
    }
    return ctx_->Allocator()->New<Value>(Value {origin_, tir::Cast {input, type}});
}

Value const *ValueBuilder::Coalesce(varbinder::Scope *scope, Value const *left, Value const *right,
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
        return allocator->New<Value>(Value {origin_, std::move(sequence)});
    }

    // Test the value produced by the left operand once. A getter, a captured
    // slot or a state read may return a different value on a second access.
    auto *slot = NewLocal(ctx_, scope, type);
    steps.emplace_back(Evaluate {left, slot});
    auto *present = Read(slot, checker->GetNonNullishType(slot->TsType()));
    Condition test {origin_, Condition::Predicate {Condition::Kind::IS_NOT_NULLISH, Read(slot)}};
    sequence.result = allocator->New<Value>(Value {origin_, Conditional {test, present, right, resultType}});
    return allocator->New<Value>(Value {origin_, std::move(sequence)});
}

Value const *ValueBuilder::Int32(int32_t value) const
{
    Constant literal {ctx_->GetChecker()->GlobalIntType(), static_cast<int64_t>(value)};
    return ctx_->Allocator()->New<Value>(Value {origin_, literal});
}

Value const *ValueBuilder::Binary(lexer::TokenType op, Value const *left, Value const *right,
                                  checker::Type const *type) const
{
    return ctx_->Allocator()->New<Value>(Value {origin_, Arithmetic {op, left, right, type}});
}

}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {

struct BodyBuilder {
    public_lib::Context *ctx;
    ir::ScriptFunction const *function;
    tir::Block &root;
    PlannedCalls *calls {};

    struct JumpScope {
        ir::AstNode const *target;
        JumpScope const *parent;
        bool &hasBreak;
    };
    JumpScope const *targets {};

    struct Adaptation {
        LocalBindings &locals;
        FunctionBody::ReturnMapper const &map;
        Span<varbinder::LocalVariable *const> leading;
        varbinder::Scope *scope;
        varbinder::LocalVariable *receiver {};

        LocalBinding Lookup(varbinder::Variable const *source) const
        {
            auto it = locals.find(source);
            return it == locals.end() ? LocalBinding {} : it->second;
        }
    };
    Adaptation *adaptation {};

    tir::Value const *Operand(ir::Expression const *expr, checker::Type const *expected, bool discarded = false) const;
    LocalBindings const *Bindings() const;
    LocalBinding Binding(ir::Expression const *expr) const;
    tir::Value const *Receiver(ir::AstNode const *origin) const;
    varbinder::Scope *Scope() const
    {
        return adaptation == nullptr ? function->Scope() : adaptation->scope;
    }

    tir::Block NewBlock(varbinder::Scope *scope) const
    {
        return {adaptation == nullptr ? scope : adaptation->scope,
                ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    }

    bool FillBlock(tir::Block &block, ir::Statement *source) const;
    bool Statements(tir::Block &block, ArenaVector<ir::Statement *> const &statements) const;
    bool Evaluate(ArenaVector<tir::Statement> &steps, varbinder::Scope *scope, ir::Statement *statement) const;
    bool Statement(tir::Block &block, ir::Statement *statement) const;
    bool Branch(tir::Block &block, ir::IfStatement *statement) const;
    bool Loop(tir::Block &block, ir::LoopStatement *source, ir::Expression *test, ir::Statement *body,
              tir::Loop::Test position, ir::Expression *update = nullptr) const;
    bool For(tir::Block &block, ir::ForUpdateStatement *statement) const;
    bool ForOf(tir::Block &block, ir::ForOfStatement *statement) const;
    bool Switch(tir::Block &block, ir::SwitchStatement *statement) const;
    bool Try(tir::Block &block, ir::TryStatement *statement) const;
    bool Jump(tir::Block &block, ir::Statement *statement) const;
};

static tir::Value const *PrimitiveOperand(BodyBuilder const &body, tir::Value const *input,
                                          checker::Type const *primitive)
{
    if (input == nullptr || input->Type() == primitive || input->Type()->IsNeverType()) {
        return input;
    }
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {input->origin, tir::Cast {input, primitive}});
}

varbinder::LocalVariable *LexicalReceiver(ir::ScriptFunction const *function)
{
    while (function != nullptr && function->IsArrow()) {
        function = util::Helpers::GetContainingFunction(function);
    }
    if (function == nullptr || function->Scope() == nullptr) {
        return nullptr;
    }
    auto const &parameters = function->Scope()->ParamScope()->Params();
    return !parameters.empty() && parameters.front()->Name() == varbinder::Binder::MANDATORY_PARAM_THIS
               ? parameters.front()
               : nullptr;
}

static tir::Value const *ReadThis(public_lib::Context *context, ir::ScriptFunction const *function,
                                  ir::AstNode const *origin)
{
    auto *receiver = LexicalReceiver(function);
    return receiver == nullptr ? nullptr : tir::ValueBuilder(context, origin).Read(receiver);
}

tir::Value const *BodyBuilder::Receiver(ir::AstNode const *origin) const
{
    if (!function->IsArrow()) {
        if (adaptation != nullptr) {
            auto binding = adaptation->Lookup(LexicalReceiver(function));
            if (binding.slot != nullptr) {
                return binding.Read({ctx, origin});
            }
        }
        return ReadThis(ctx, function, origin);
    }
    if (adaptation == nullptr) {
        return nullptr;
    }
    auto binding = adaptation->Lookup(adaptation->receiver);
    return binding.slot == nullptr ? nullptr : binding.Read({ctx, origin});
}

// Only FunctionN has a packed outer array. Check it before any argument
// conversion so that a bad count wins over a bad value in an earlier slot.
static void CheckInvocationArity(public_lib::Context *ctx, tir::Block &code, tir::Value const *array, size_t arity)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto *origin = array->origin;
    auto *integer = checker->GlobalIntType();
    auto *length = allocator->New<tir::Value>(
        tir::Value {origin, tir::ArrayAccess {array, array->Type(), integer, tir::ArrayAccess::Length {}}});
    auto *expected = tir::ValueBuilder(ctx, origin).Int32(static_cast<int32_t>(arity));
    tir::Condition test {origin, tir::Comparison {lexer::TokenType::PUNCTUATOR_NOT_EQUAL, length, expected, integer}};

    auto *error = checker->GetGlobalTypesHolder()->GlobalRangeErrorBuiltinType()->AsObjectType();
    auto const &constructors = error->ConstructSignatures(checker);
    ES2PANDA_ASSERT(constructors.size() == 1U);
    ArenaVector<tir::Value const *> args(allocator->Adapter());
    args.push_back(allocator->New<tir::Value>(tir::Value {
        origin, tir::Constant {checker->GlobalBuiltinStringType(), util::StringView("Wrong argument count")}}));
    tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, origin, error, constructors.front()};
    auto *failure = allocator->New<tir::Value>(tir::Value {origin, tir::Call {site, std::move(args)}});
    tir::Block consequent {code.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    consequent.statements.emplace_back(tir::Throw {origin, failure});
    tir::Block alternate {code.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    code.statements.emplace_back(allocator->New<tir::If>(tir::If {test, std::move(consequent), std::move(alternate)}));
}

static tir::Value const *ForwardAs(public_lib::Context *ctx, tir::Value const *input, checker::Type const *type)
{
    if (ctx->GetChecker()->Relation()->IsIdenticalTo(input->Type(), type)) {
        return input;
    }
    return ctx->Allocator()->New<tir::Value>(tir::Value {input->origin, tir::Cast {input, type}});
}

template <class Convert>
static tir::Value const *BuildArrayCopy(public_lib::Context *ctx, varbinder::Scope *scope, ir::AstNode const *origin,
                                        tir::Value const *input, checker::Type const *type, Convert convert,
                                        std::optional<tir::ArrayCopy::Calls> calls = std::nullopt)
{
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    auto *elementType = calls ? calls->element.result : tir::ArrayElementType(ctx->GetChecker(), input->Type());
    auto *element = tir::NewLocal(ctx, scope, elementType);
    auto *read = tir::ValueBuilder(ctx, origin).Read(element);
    auto *value = convert(read);
    return value == nullptr ? nullptr
                            : ctx->Allocator()->New<tir::Value>(
                                  tir::Value {origin, tir::ArrayCopy {input, type, element, value, calls}});
}

static tir::Value const *ReadParameter(public_lib::Context *ctx, ir::ScriptFunction *function, size_t index)
{
    auto *parameter = function->Params()[index];
    auto *local = function->Scope()->ParamScope()->Params()[index + 1U];
    return tir::ValueBuilder(ctx, parameter).Read(local);
}

static tir::Value const *ReadArgument(public_lib::Context *ctx, tir::Value const *array, size_t index)
{
    tir::ValueBuilder values(ctx, array->origin);
    return values.Element(array, values.Int32(static_cast<int32_t>(index)));
}

static void AddInvokeArguments(public_lib::Context *ctx, ir::ScriptFunction *function, size_t arity, tir::Block &code,
                               tir::Call &call)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();
    auto *packed = arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY ? ReadParameter(ctx, function, 0) : nullptr;
    if (packed != nullptr) {
        CheckInvocationArity(ctx, code, packed, arity);
    }
    auto input = [&](size_t index) {
        return packed == nullptr ? ReadParameter(ctx, function, index) : ReadArgument(ctx, packed, index);
    };

    auto *target = call.site.target;
    size_t index = 0;
    for (size_t i = call.inputs.size() - call.site.HasReceiver(); i < target->ArgCount(); ++i) {
        call.inputs.push_back(ForwardAs(ctx, input(index++), checker::RuntimeParameterType(target, i)));
    }
    if (auto *rest = target->RestContainer()) {
        if (rest->IsTupleType()) {
            auto *tuple = rest->AsTupleType();
            auto *wrapper = tuple->GetWrapperType();
            auto *constructor = wrapper->ConstructSignatures(checker).front();
            ArenaVector<tir::Value const *> elements(allocator->Adapter());
            for (auto *element : tuple->GetTupleTypesList()) {
                elements.push_back(ForwardAs(ctx, input(index++), element));
            }
            tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, function, wrapper, constructor};
            call.inputs.push_back(
                allocator->New<tir::Value>(tir::Value {function, tir::Call {site, std::move(elements)}}));
        } else {
            auto *source = ForwardAs(ctx, input(index++), checker->CreateArrayType(checker->GlobalAnyType()));
            // The body sees the declared view. Only the fresh mutable storage is written here.
            auto *storage = rest->IsReadonlyArrayType()
                                ? checker->CreateResizableArrayType(checker->GetElementTypeOfArray(rest))
                                : rest;
            auto *element = tir::ArrayElementType(checker, storage);
            call.inputs.push_back(BuildArrayCopy(ctx, code.scope, source->origin, source, storage,
                                                 [&](auto *value) { return ForwardAs(ctx, value, element); }));
        }
    }
    ES2PANDA_ASSERT(index == arity);
}

static void InstallForwarder(public_lib::Context *ctx, ir::ScriptFunction *function, tir::Block &&code,
                             tir::Call &&call)
{
    ES2PANDA_ASSERT(call.inputs.size() == call.site.ParameterCount() + call.site.HasReceiver());
    auto *result = ctx->Allocator()->New<tir::Value>(tir::Value {function, std::move(call)});
    code.statements.emplace_back(tir::Return {function, result});
    tir::InstallBody(ctx, function, std::move(code));
}

void BuildBridgeBody(public_lib::Context *ctx, ir::ScriptFunction *function, checker::Signature const *target)
{
    auto *allocator = ctx->Allocator();
    auto *scope = function->Scope();
    tir::CallSite site {tir::CallSite::Kind::VIRTUAL, function, target->ReturnType(), target};
    tir::Call call {site, ArenaVector<tir::Value const *>(allocator->Adapter())};
    call.inputs.reserve(site.ParameterCount() + 1U);
    call.inputs.push_back(ReadThis(ctx, function, function));
    // A bridge forwards the caller's hidden arguments unchanged. Only the
    // source parameters can require adaptation to a specialized type.
    if (auto it = ctx->entryLayouts.find(function); it != ctx->entryLayouts.end()) {
        call.site.target = it->second->Apply(target);
        for (auto *input : it->second->leading) {
            call.inputs.push_back(tir::ValueBuilder(ctx, function).Read(input));
        }
    }
    for (size_t i = 0; i < function->Params().size(); ++i) {
        call.inputs.push_back(
            ForwardAs(ctx, ReadParameter(ctx, function, i), checker::RuntimeParameterType(target, i)));
    }
    InstallForwarder(ctx, function, {scope, ArenaVector<tir::Statement>(allocator->Adapter())}, std::move(call));
}

void BuildInvokeBody(public_lib::Context *ctx, ir::ScriptFunction *function, tir::CallSite site,
                     std::vector<ir::ClassProperty *> const &captures, size_t arity)
{
    auto *allocator = ctx->Allocator();
    auto *scope = function->Scope();
    tir::Call call {site, ArenaVector<tir::Value const *>(allocator->Adapter())};
    call.inputs.reserve(site.ParameterCount() + site.HasReceiver());
    // A closure stores the bound receiver, if present, before the other captures.
    // These are also the leading inputs to the implementation.
    if (!captures.empty()) {
        auto *self = ReadThis(ctx, function, function);
        for (auto *field : captures) {
            auto *slot = field->Id()->Variable()->AsLocalVariable();
            call.inputs.push_back(allocator->New<tir::Value>(tir::Value {field, tir::Field {self, slot}}));
        }
    }
    ES2PANDA_ASSERT(!call.site.HasReceiver() || !call.inputs.empty());
    tir::Block code {scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    AddInvokeArguments(ctx, function, arity, code, call);
    InstallForwarder(ctx, function, std::move(code), std::move(call));
}

static void BuildArityGetter(public_lib::Context *ctx, ir::ScriptFunction *function, size_t arity)
{
    auto *allocator = ctx->Allocator();
    auto *value = tir::ValueBuilder(ctx, function).Int32(static_cast<int32_t>(arity));
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(allocator->Adapter())};
    code.statements.emplace_back(tir::Return {function, value});
    tir::InstallBody(ctx, function, std::move(code));
}

void BuildUnsafeCallBodies(public_lib::Context *ctx, ir::ScriptFunction *function, ir::ScriptFunction *arityGetter,
                           checker::Signature const *source, checker::Signature const *invoke,
                           checker::Signature const *packer)
{
    using Kind = tir::CallSite::Kind;
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto *scope = function->Scope();
    tir::ValueBuilder builder(ctx, function);
    ArenaVector<tir::Value const *> args(allocator->Adapter());
    auto *arguments = ReadParameter(ctx, function, 0);
    args.push_back(arguments);
    args.push_back(builder.Int32(static_cast<int32_t>(source->MinimumParameterCount())));
    args.push_back(builder.Int32(static_cast<int32_t>(source->FixedParameterCount())));
    args.push_back(allocator->New<tir::Value>(
        tir::Value {function, tir::Constant {checker->GlobalBooleanType(), source->HasOpenRest()}}));
    tir::CallSite pack {Kind::STATIC, function, packer->ReturnType(), packer};
    auto *packed = allocator->New<tir::Value>(tir::Value {function, tir::Call {pack, std::move(args)}});

    auto arity = source->InvocationArity();
    tir::Block code {scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    tir::CallSite dispatch {Kind::VIRTUAL, function, invoke->ReturnType(), invoke};
    tir::Call call {dispatch, ArenaVector<tir::Value const *>(allocator->Adapter())};
    call.inputs.push_back(ReadThis(ctx, function, function));
    if (arityGetter != nullptr) {
        BuildArityGetter(ctx, arityGetter, arity);
        call.inputs.push_back(packed);
    } else if (arity == 0U) {
        // Packing validates the arguments even when invoke takes no inputs.
        code.statements.emplace_back(tir::Evaluate {packed});
    } else {
        auto *array = builder.Read(builder.Bind(code, packed));
        for (size_t i = 0; i < arity; ++i) {
            call.inputs.push_back(ReadArgument(ctx, array, i));
        }
    }
    InstallForwarder(ctx, function, std::move(code), std::move(call));
}

static tir::Value const *ConstructBigInt(public_lib::Context *context, tir::Value const *value)
{
    auto *checker = context->GetChecker();
    auto *type = checker->GlobalBuiltinBigIntType();
    auto const &constructors = type->ConstructSignatures(checker);
    auto *argument = checker->MaybeBoxType(value->Type());
    auto ctor = std::find_if(constructors.begin(), constructors.end(), [checker, argument](auto *signature) {
        return signature->ArgCount() == 1U && signature->MinArgCount() == 1U && !signature->HasRestParameter() &&
               checker->Relation()->IsIdenticalTo(checker->MaybeBoxType(signature->Params()[0]->TsType()), argument);
    });
    if (ctor == constructors.end()) {
        return nullptr;
    }
    auto *allocator = context->Allocator();
    ArenaVector<tir::Value const *> inputs({value}, allocator->Adapter());
    tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, value->origin, type, *ctor};
    return allocator->New<tir::Value>(tir::Value {value->origin, tir::Call {site, std::move(inputs)}});
}

static tir::Value const *BuildLiteral(public_lib::Context *context, ir::Expression const *expr)
{
    auto *type = expr->TsType();
    auto make = [&](tir::Constant constant) {
        return context->Allocator()->New<tir::Value>(tir::Value {expr, constant});
    };
    if (expr->IsBigIntLiteral()) {
        auto *text = make({context->GetChecker()->GlobalBuiltinStringType(), expr->AsBigIntLiteral()->Str()});
        return ConstructBigInt(context, text);
    }
    if (expr->IsNumberLiteral()) {
        return make(tir::Constant::Number(type, expr->AsNumberLiteral()->Number()));
    }
    if (expr->IsBooleanLiteral()) {
        return make({type, expr->AsBooleanLiteral()->Value()});
    }
    if (expr->IsCharLiteral()) {
        return make({type, expr->AsCharLiteral()->Char()});
    }
    if (expr->IsStringLiteral()) {
        return make({type, expr->AsStringLiteral()->Str()});
    }
    if (expr->IsNullLiteral() || expr->IsUndefinedLiteral()) {
        return make({type, std::monostate {}});
    }
    return nullptr;
}

static tir::Value const *ConvertAssignedValue(BodyBuilder const &body, tir::Value const *value,
                                              checker::Type const *source, checker::Type const *destination);

static checker::Signature const *FindInstanceMethod(checker::Checker *checker, checker::ObjectType *owner,
                                                    util::StringView name, size_t count)
{
    using Flags = checker::PropertySearchFlags;
    auto *member = owner->GetProperty(checker, name,
                                      Flags::SEARCH_INSTANCE_METHOD | Flags::SEARCH_IN_BASE |
                                          Flags::SEARCH_IN_INTERFACES | Flags::DISALLOW_SYNTHETIC_METHOD_CREATION);
    if (member == nullptr) {
        return nullptr;
    }
    // A variable type query on an accessor returns the property's value.
    // The published method group supplies the entry that reads it.
    auto *type =
        checker::Checker::IsVariableGetterSetter(member) ? member->TsType() : checker->GetTypeOfVariable(member);
    if (type == nullptr || !type->IsMethodType()) {
        return nullptr;
    }
    checker::Signature const *selected = nullptr;
    for (auto *entry : type->AsMethodType()->CallSignatures()) {
        if (entry->ArgCount() != count || entry->HasRestParameter() ||
            entry->HasSignatureFlag(checker::SignatureFlags::STATIC) || entry->MinArgCount() != count) {
            continue;
        }
        if (selected != nullptr) {
            return nullptr;
        }
        selected = entry;
    }
    return selected;
}

static std::optional<tir::ArrayCopy::Calls> ArrayReadCalls(checker::Checker *checker, checker::Type *source,
                                                           ir::AstNode const *origin)
{
    // These built-in contracts have unique length and integer index entries.
    // Preserve their virtual dispatch on the actual receiver.
    if (!source->IsResizableArrayType() && !source->IsReadonlyArrayType() && !source->IsStringType()) {
        return std::nullopt;
    }
    auto *owner = source->AsObjectType();
    auto *length = FindInstanceMethod(checker, owner, "length", 0);
    auto *element = FindInstanceMethod(checker, owner, Signatures::GET_INDEX_METHOD, 1);
    using Kind = tir::CallSite::Kind;
    if (length == nullptr || element == nullptr || !checker->MaybeUnboxType(length->ReturnType())->IsIntType() ||
        !checker->MaybeUnboxType(element->Params()[0]->TsType())->IsIntType()) {
        return std::nullopt;
    }
    return tir::ArrayCopy::Calls {{Kind::VIRTUAL, origin, length->ReturnType(), length},
                                  {Kind::VIRTUAL, origin, element->ReturnType(), element}};
}

static tir::Value const *BuildIndexedSpread(BodyBuilder const &body, ir::SpreadElement const *spread,
                                            checker::Type const *element, checker::Type const *storage)
{
    if (spread->GetResolvedSpreadKind() != ir::SpreadElement::ResolvedSpreadKind::INDEXABLE) {
        return nullptr;
    }
    auto *checker = body.ctx->GetChecker();
    auto *source = checker->NormalizeSpreadType(spread->GetResolvedSpreadSourceType());
    if (source->IsTypeError()) {
        return nullptr;
    }
    auto calls = source->IsArrayType() ? std::nullopt : ArrayReadCalls(checker, source, spread);
    if (!source->IsArrayType() && !calls) {
        return nullptr;
    }
    auto *sourceElement = spread->GetResolvedSpreadElementType();
    if (sourceElement == nullptr) {
        return nullptr;
    }
    auto const conversion = checker->Relation()->CheckAssignment(sourceElement, element);
    if (conversion.result != checker::AssignmentResult::ACCEPTED) {
        return nullptr;
    }
    auto *input = body.Operand(spread->Argument(), source);
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    input = ForwardAs(body.ctx, input, source);
    auto convert = [&](tir::Value const *value) {
        return ConvertAssignedValue(body, value, sourceElement, conversion.destination);
    };
    return BuildArrayCopy(body.ctx, body.Scope(), spread, input, storage, convert, calls);
}

template <class Append>
static bool ReadTupleSpread(BodyBuilder const &body, tir::Block &block, ir::SpreadElement const *spread, Append append)
{
    auto *source = spread->GetResolvedSpreadSourceType();
    if (source == nullptr || spread->GetResolvedSpreadKind() != ir::SpreadElement::ResolvedSpreadKind::TUPLE) {
        return false;
    }
    auto *checker = body.ctx->GetChecker();
    auto *view = checker->NormalizeSpreadType(source);
    if (!view->IsTupleType()) {
        return false;
    }
    auto *input = body.Operand(spread->Argument(), view);
    if (input == nullptr || input->Type()->IsNeverType()) {
        return false;
    }

    auto *tuple = view->AsTupleType();
    auto *allocator = body.ctx->Allocator();
    tir::ValueBuilder values {body.ctx, spread};
    auto *saved = values.Read(values.Bind(block, ForwardAs(body.ctx, input, view)));
    for (size_t i = 0; i < tuple->GetTupleSize(); ++i) {
        tir::Field read {saved, GetTupleField(checker, tuple, i), tuple->GetTypeAtIndex(i)};
        if (!append(allocator->New<tir::Value>(tir::Value {spread, read}))) {
            return false;
        }
    }
    return true;
}

static tir::Value const *ConvertForAssignment(BodyBuilder const &body, tir::Value const *value,
                                              checker::Type const *destination)
{
    auto const conversion = body.ctx->GetChecker()->Relation()->CheckAssignment(value->Type(), destination);
    return conversion.result == checker::AssignmentResult::ACCEPTED
               ? ConvertAssignedValue(body, value, value->Type(), conversion.destination)
               : nullptr;
}

static bool AppendIndexedSpread(BodyBuilder const &body, tir::Block &block, ir::SpreadElement const *spread,
                                tir::Value const *buffer, checker::Signature const *push)
{
    if (spread->GetResolvedSpreadKind() != ir::SpreadElement::ResolvedSpreadKind::INDEXABLE) {
        return false;
    }
    auto *checker = body.ctx->GetChecker();
    auto *source = checker->NormalizeSpreadType(spread->GetResolvedSpreadSourceType());
    auto *sourceElement = spread->GetResolvedSpreadElementType();
    if (source->IsTypeError() || sourceElement == nullptr) {
        return false;
    }
    auto *allocator = body.ctx->Allocator();
    auto calls = source->IsArrayType() ? std::nullopt : ArrayReadCalls(checker, source, spread);
    if (!source->IsArrayType() && !calls) {
        return false;
    }
    auto *input = body.Operand(spread->Argument(), source);
    if (input == nullptr || input->Type()->IsNeverType()) {
        return false;
    }

    tir::ValueBuilder values {body.ctx, spread};
    auto *receiver = values.Read(values.Bind(block, ForwardAs(body.ctx, input, source)));
    auto *cursor = values.Bind(block, values.Int32(0));
    auto *index = values.Read(cursor);
    auto *width = checker->GlobalIntType();
    auto *length = calls ? values.VirtualCall(calls->length.target, receiver)
                         : allocator->New<tir::Value>(tir::Value {
                               spread, tir::ArrayAccess {receiver, source, width, tir::ArrayAccess::Length {}}});
    auto *read =
        calls ? values.VirtualCall(calls->element.target, receiver, {&index, 1}) : values.Element(receiver, index);
    if (length == nullptr || read == nullptr) {
        return false;
    }
    auto conversion = checker->Relation()->CheckAssignment(sourceElement, push->Params()[0]->TsType());
    if (conversion.result != checker::AssignmentResult::ACCEPTED) {
        return false;
    }
    auto *value = ConvertAssignedValue(body, read, sourceElement, conversion.destination);
    auto *append = values.VirtualCall(push, buffer, {&value, 1});
    if (append == nullptr) {
        return false;
    }

    // A resizable array's virtual length may change between iteration steps.
    using lexer::TokenType;
    tir::Condition test {
        spread, tir::Comparison {TokenType::PUNCTUATOR_LESS_THAN, index, PrimitiveOperand(body, length, width), width}};
    auto *advance = values.Binary(TokenType::PUNCTUATOR_PLUS, index, values.Int32(1), width);
    auto *update = allocator->New<tir::Value>(tir::Value {spread, tir::LocalWrite {cursor, advance}});
    tir::Block iteration {nullptr, ArenaVector<tir::Statement>(allocator->Adapter())};
    iteration.statements.emplace_back(tir::Evaluate {append});
    block.statements.emplace_back(allocator->New<tir::Loop>(
        tir::Loop {spread, tir::Loop::Test::BEFORE_BODY, test, std::move(iteration), update}));
    return true;
}

static tir::Value const *IteratorElement(BodyBuilder const &body, tir::Block &step, tir::Loop &loop,
                                         checker::IteratorProtocol const &protocol, tir::Value const *iterator)
{
    tir::ValueBuilder values {body.ctx, loop.origin};
    auto *next = values.VirtualCall(protocol.next, iterator);
    if (next == nullptr) {
        return nullptr;
    }
    auto *item = values.Read(values.Bind(step, next));
    auto *allocator = body.ctx->Allocator();
    auto read = [&](varbinder::LocalVariable const *field) -> tir::Value const * {
        return allocator->New<tir::Value>(tir::Value {loop.origin, tir::Field {item, field, field->TsType()}});
    };
    auto *done = read(protocol.done);
    // A yielded value can be undefined. Only done terminates iteration,
    // before the value is read or converted.
    auto empty = [&] { return tir::Block {nullptr, ArenaVector<tir::Statement>(allocator->Adapter())}; };
    auto finish = empty();
    finish.statements.emplace_back(tir::Jump {loop.origin, loop.origin, tir::Jump::Kind::BREAK});
    tir::Condition test {loop.origin, tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, done}};
    step.statements.emplace_back(allocator->New<tir::If>(tir::If {test, std::move(finish), empty()}));
    loop.hasBreak = true;
    return allocator->New<tir::Value>(tir::Value {
        loop.origin, tir::Cast {read(protocol.value), protocol.element, tir::Cast::Mode::SOURCE_ASSERTION}});
}

static tir::Value const *OpenIterator(BodyBuilder const &body, ir::AstNode const *origin,
                                      checker::IteratorProtocol const &protocol, tir::Value const *input);

static tir::Value const *BuildIteratorLoop(BodyBuilder const &body, tir::Block &entry, tir::Loop &loop,
                                           checker::IteratorProtocol const &protocol, tir::Value const *input)
{
    tir::ValueBuilder values {body.ctx, loop.origin};
    if (protocol.receiverView != nullptr && input != nullptr) {
        auto *relation = body.ctx->GetChecker()->Relation();
        if (!relation->IsSubtypeOf(input->Type(), protocol.receiverView)) {
            return nullptr;
        }
        input = ForwardAs(body.ctx, input, protocol.receiverView);
    }
    auto *open = OpenIterator(body, loop.origin, protocol, input);
    return open == nullptr ? nullptr
                           : IteratorElement(body, loop.body, loop, protocol, values.Read(values.Bind(entry, open)));
}

static tir::Value const *BuildIndexedLoop(BodyBuilder const &body, tir::Block &entry, tir::Loop &loop,
                                          tir::Value const *input, checker::Type const *array)
{
    auto *allocator = body.ctx->Allocator();
    auto *checker = body.ctx->GetChecker();
    auto *origin = loop.origin;
    tir::ValueBuilder values {body.ctx, origin};
    auto *receiver = values.Read(values.Bind(entry, input));
    auto *width = checker->GlobalIntType();
    auto *length = allocator->New<tir::Value>(
        tir::Value {origin, tir::ArrayAccess {receiver, array, width, tir::ArrayAccess::Length {}}});
    auto *end = values.Read(values.Bind(entry, length));
    auto *cursor = values.Bind(entry, values.Int32(0));
    auto *index = values.Read(cursor);
    using lexer::TokenType;
    loop.condition = tir::Condition {origin, tir::Comparison {TokenType::PUNCTUATOR_LESS_THAN, index, end, width}};
    auto *advance = values.Binary(TokenType::PUNCTUATOR_PLUS, index, values.Int32(1), width);
    loop.update = allocator->New<tir::Value>(tir::Value {origin, tir::LocalWrite {cursor, advance}});
    return allocator->New<tir::Value>(
        tir::Value {origin, tir::ArrayAccess {receiver, array, tir::ArrayElementType(checker, array),
                                              tir::ArrayAccess::Element {index, nullptr}}});
}

struct ArrayView {
    checker::Type *arrayType;
    checker::Type *guardType;
};

static std::vector<ArrayView> ArrayViews(checker::Checker *checker, checker::UnionType const *source)
{
    std::vector<ArrayView> views;
    std::vector<checker::Type *> elements;
    for (auto *member : source->ConstituentTypes()) {
        if (member->IsArrayType()) {
            if (member->AsArrayType()->IsValueArray()) {
                views.push_back({member, member});
            } else {
                elements.push_back(member->AsArrayType()->ElementType());
            }
        }
    }
    if (!elements.empty()) {
        auto *element = checker::CreateUnionType(checker, std::move(elements));
        // Reference arrays share their length and load instructions. The
        // merged source element determines the guard applied after each read.
        views.push_back({checker->CreateArrayType(element, false, true),
                         checker->CreateArrayType(checker->GlobalAnyType(), false, true)});
    }
    return views;
}

static tir::Condition TestArray(BodyBuilder const &body, ir::AstNode const *origin, tir::Value const *input,
                                checker::Type const *guard)
{
    auto *type = body.ctx->GetChecker()->GlobalBooleanType();
    auto *test = body.ctx->Allocator()->New<tir::Value>(tir::Value {origin, tir::InstanceOf {input, guard, type}});
    return {origin, tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, test}};
}

static tir::Value const *ReadArrayUnion(BodyBuilder const &body, tir::Loop const &loop, tir::Value const *input,
                                        Span<ArrayView const> views, checker::Type const *type, tir::Value const *index)
{
    auto *allocator = body.ctx->Allocator();
    auto *checker = body.ctx->GetChecker();
    tir::ValueBuilder values {body.ctx, loop.origin};
    tir::Value const *selected = nullptr;
    for (auto it = views.rbegin(); it != views.rend(); ++it) {
        auto *receiver = values.Cast(input, it->arrayType);
        auto access = index == nullptr
                          ? tir::ArrayAccess {receiver, it->arrayType, type, tir::ArrayAccess::Length {}}
                          : tir::ArrayAccess {receiver, it->arrayType, tir::ArrayElementType(checker, it->arrayType),
                                              tir::ArrayAccess::Element {index, nullptr}};
        auto *operation = allocator->New<tir::Value>(tir::Value {loop.origin, access});
        auto *value = ForwardAs(body.ctx, operation, type);
        if (selected == nullptr) {
            selected = value;
            continue;
        }
        auto guard = TestArray(body, loop.origin, input, it->guardType);
        selected =
            allocator->New<tir::Value>(tir::Value {loop.origin, tir::Conditional {guard, value, selected, type}});
    }
    return selected;
}

static tir::Value const *BuildUnionLoop(BodyBuilder const &body, tir::Block &entry, tir::Loop &loop,
                                        tir::Value const *input, checker::UnionType const *source,
                                        checker::IteratorProtocol const *protocol)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto views = ArrayViews(checker, source);
    if (views.empty()) {
        return protocol == nullptr ? nullptr : BuildIteratorLoop(body, entry, loop, *protocol, input);
    }
    bool const mixed = source->AnyOfConstituentTypes([](auto *type) { return !type->IsArrayType(); });
    if (mixed && (protocol == nullptr || protocol->receiverView == nullptr)) {
        return nullptr;
    }

    auto *origin = loop.origin;
    tir::ValueBuilder values {body.ctx, origin};
    auto *receiver = values.Read(values.Bind(entry, input));
    auto *cursor = values.Bind(entry, values.Int32(0));
    auto *index = values.Read(cursor);
    auto *integer = checker->GlobalIntType();
    auto *length = ReadArrayUnion(body, loop, receiver, {views.data(), views.size()}, integer, nullptr);
    std::vector<checker::Type *> elements;
    std::vector<checker::Type *> guards;
    for (auto view : views) {
        elements.push_back(view.arrayType->AsArrayType()->ElementType());
        guards.push_back(view.guardType);
    }
    if (!mixed) {
        auto *end = values.Read(values.Bind(entry, length));
        loop.condition =
            tir::Condition {origin, tir::Comparison {lexer::TokenType::PUNCTUATOR_LESS_THAN, index, end, integer}};
        auto *advance = values.Binary(lexer::TokenType::PUNCTUATOR_PLUS, index, values.Int32(1), integer);
        loop.update = allocator->New<tir::Value>(tir::Value {origin, tir::LocalWrite {cursor, advance}});
        auto *element = checker::CreateUnionType(checker, std::move(elements));
        return ReadArrayUnion(body, loop, receiver, {views.data(), views.size()}, element, index);
    }

    auto guard = TestArray(body, origin, receiver, checker::CreateUnionType(checker, std::move(guards)));
    auto *onArray = values.Read(values.Bind(entry, std::get<tir::Condition::Predicate>(guard.operation).operand));
    tir::Condition indexed {origin, tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, onArray}};
    auto *open = OpenIterator(body, origin, *protocol, values.Cast(receiver, protocol->receiverView));
    if (open == nullptr) {
        return nullptr;
    }
    auto *undefined = checker->GlobalUndefinedType();
    auto *missing = allocator->New<tir::Value>(tir::Value {origin, tir::Constant {undefined, std::monostate {}}});
    auto *iteratorType = checker::CreateUnionType(checker, {const_cast<checker::Type *>(open->Type()), undefined});
    auto *iterator = values.Read(
        values.Bind(entry, allocator->New<tir::Value>(tir::Value {
                               origin, tir::Conditional {indexed, ForwardAs(body.ctx, missing, iteratorType),
                                                         ForwardAs(body.ctx, open, iteratorType), iteratorType}})));
    auto *end = values.Read(values.Bind(
        entry,
        allocator->New<tir::Value>(tir::Value {origin, tir::Conditional {indexed, length, values.Int32(0), integer}})));
    elements.push_back(protocol->element);
    auto *elementType = checker::CreateUnionType(checker, std::move(elements));
    auto *element = tir::NewLocal(body.ctx, loop.body.scope, elementType);
    auto *initial = allocator->New<tir::Value>(tir::Value {origin, tir::DefaultValue {elementType}});
    loop.body.statements.emplace_back(tir::Evaluate {initial, element});
    auto arrays = body.NewBlock(loop.body.scope);
    auto done = body.NewBlock(loop.body.scope);
    done.statements.emplace_back(tir::Jump {origin, origin, tir::Jump::Kind::BREAK});
    tir::Condition finished {origin,
                             tir::Comparison {lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL, index, end, integer}};
    arrays.statements.emplace_back(
        allocator->New<tir::If>(tir::If {finished, std::move(done), body.NewBlock(loop.body.scope)}));
    auto *arrayElement = ReadArrayUnion(body, loop, receiver, {views.data(), views.size()}, elementType, index);
    arrays.statements.emplace_back(
        tir::Evaluate {allocator->New<tir::Value>(tir::Value {origin, tir::LocalWrite {element, arrayElement}})});
    auto *advance = values.Binary(lexer::TokenType::PUNCTUATOR_PLUS, index, values.Int32(1), integer);
    arrays.statements.emplace_back(
        tir::Evaluate {allocator->New<tir::Value>(tir::Value {origin, tir::LocalWrite {cursor, advance}})});
    auto objects = body.NewBlock(loop.body.scope);
    auto *value = IteratorElement(body, objects, loop, *protocol,
                                  values.Cast(iterator, const_cast<checker::Type *>(open->Type())));
    if (value == nullptr) {
        return nullptr;
    }
    objects.statements.emplace_back(tir::Evaluate {allocator->New<tir::Value>(
        tir::Value {origin, tir::LocalWrite {element, ForwardAs(body.ctx, value, elementType)}})});
    loop.body.statements.emplace_back(
        allocator->New<tir::If>(tir::If {indexed, std::move(arrays), std::move(objects)}));
    return values.Read(element);
}

template <class Append>
static bool AppendIterableSpread(BodyBuilder const &body, tir::Block &block, ir::SpreadElement const *spread,
                                 Append append)
{
    auto *protocol = spread->Iterator();
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto *source = checker->NormalizeSpreadType(spread->GetResolvedSpreadSourceType());
    auto *input = body.Operand(spread->Argument(), source);
    if (input == nullptr || input->Type()->IsNeverType()) {
        return false;
    }
    auto empty = [&] { return tir::Block {nullptr, ArenaVector<tir::Statement>(allocator->Adapter())}; };
    auto appendLoop = [&](tir::Block &entry, auto read) {
        tir::Loop loop {spread, tir::Loop::Test::BEFORE_BODY, std::nullopt, empty(), nullptr};
        auto *value = read(entry, loop);
        auto *insert = value == nullptr ? nullptr : append(value);
        if (insert == nullptr) {
            return false;
        }
        loop.body.statements.emplace_back(tir::Evaluate {insert});
        entry.statements.emplace_back(allocator->New<tir::Loop>(std::move(loop)));
        return true;
    };
    auto iterate = [&](tir::Block &entry, tir::Value const *receiver) {
        return protocol != nullptr && appendLoop(entry, [&](tir::Block &start, tir::Loop &loop) {
                   return BuildIteratorLoop(body, start, loop, *protocol, receiver);
               });
    };
    if (!source->IsUnionType()) {
        return iterate(block, input);
    }
    auto views = ArrayViews(checker, source->AsUnionType());
    if (views.empty()) {
        return iterate(block, input);
    }
    // A structural object constituent still uses the source iterator
    // lowering until its checked method selections can be dispatched here.
    bool const hasObjects =
        source->AsUnionType()->AnyOfConstituentTypes([](auto *type) { return !type->IsArrayType(); });
    if (hasObjects && (protocol == nullptr || protocol->receiverView == nullptr)) {
        return false;
    }
    tir::ValueBuilder values {body.ctx, spread};
    auto *receiver = values.Read(values.Bind(block, input));
    auto alternatives = empty();
    if (hasObjects && !iterate(alternatives, values.Cast(receiver, protocol->receiverView))) {
        return false;
    }
    for (auto it = views.rbegin(); it != views.rend(); ++it) {
        auto branch = empty();
        if (!appendLoop(branch, [&](tir::Block &entry, tir::Loop &loop) {
                return BuildIndexedLoop(body, entry, loop, values.Cast(receiver, it->arrayType), it->arrayType);
            })) {
            return false;
        }
        if (alternatives.statements.empty()) {
            alternatives = std::move(branch);
            continue;
        }
        auto *test = allocator->New<tir::Value>(
            tir::Value {spread, tir::InstanceOf {receiver, it->guardType, checker->GlobalBooleanType()}});
        tir::Condition guard {spread, tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, test}};
        auto joined = empty();
        joined.statements.emplace_back(
            allocator->New<tir::If>(tir::If {guard, std::move(branch), std::move(alternatives)}));
        alternatives = std::move(joined);
    }
    block.statements.emplace_back(allocator->New<tir::Block>(std::move(alternatives)));
    return true;
}

static tir::Value const *BuildArraySpreads(BodyBuilder const &body, ir::AstNode const *origin, tir::Operands elements,
                                           checker::Type const *elementType, checker::Type const *layout,
                                           tir::Value const *first)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto *bufferType = checker->CreateResizableArrayType(const_cast<checker::Type *>(elementType));
    auto *push = FindInstanceMethod(checker, bufferType, "push", 1);
    if (push == nullptr) {
        return nullptr;
    }

    tir::Sequence sequence {allocator};
    tir::ValueBuilder values {body.ctx, origin};
    auto *absent = allocator->New<tir::Value>(
        tir::Value {origin, tir::Constant {checker->GlobalUndefinedType(), std::monostate {}}});
    auto *buffer = allocator->New<tir::Value>(tir::Value {
        origin, tir::ArrayAllocation {bufferType, values.Int32(0), absent, tir::ArrayAllocation::Kind::RAW}});
    auto *receiver = values.Read(values.Bind(sequence.code, buffer));
    auto buildPush = [&](tir::Value const *value) { return values.VirtualCall(push, receiver, {&value, 1}); };
    auto append = [&](tir::Value const *value) {
        auto *call = buildPush(value);
        if (call == nullptr) {
            return false;
        }
        sequence.code.statements.emplace_back(tir::Evaluate {call});
        return true;
    };
    if (first != nullptr && !append(first)) {
        return nullptr;
    }
    for (auto *element : elements) {
        if (element == nullptr) {
            return nullptr;
        }
        if (!element->IsSpreadElement()) {
            if (!append(body.Operand(element, elementType))) {
                return nullptr;
            }
            continue;
        }
        auto *spread = element->AsSpreadElement();
        if (spread->GetResolvedSpreadKind() == ir::SpreadElement::ResolvedSpreadKind::TUPLE) {
            if (!ReadTupleSpread(body, sequence.code, spread,
                                 [&](auto *value) { return append(ConvertForAssignment(body, value, elementType)); })) {
                return nullptr;
            }
        } else if (spread->GetResolvedSpreadKind() == ir::SpreadElement::ResolvedSpreadKind::ITERABLE) {
            if (!AppendIterableSpread(body, sequence.code, spread, [&](auto *value) {
                    return buildPush(ConvertForAssignment(body, value, elementType));
                })) {
                return nullptr;
            }
        } else if (!AppendIndexedSpread(body, sequence.code, spread, receiver, push)) {
            return nullptr;
        }
    }

    sequence.result = receiver;
    if (layout->IsArrayType()) {
        auto calls = ArrayReadCalls(checker, bufferType, origin);
        if (!calls) {
            return nullptr;
        }
        sequence.result =
            BuildArrayCopy(body.ctx, body.Scope(), origin, receiver, layout, [](auto *value) { return value; }, calls);
    }
    return allocator->New<tir::Value>(tir::Value {origin, std::move(sequence)});
}

static tir::Value const *BuildArray(BodyBuilder const &body, ir::AstNode const *origin, checker::Type const *type,
                                    tir::Operands elements, checker::Type const *storage = nullptr,
                                    tir::Value const *first = nullptr)
{
    if (!type->IsArrayType() && !type->IsResizableArrayType() && !type->IsReadonlyArrayType()) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    auto *checker = body.ctx->GetChecker();
    auto *elementType = checker->GetElementTypeOfArray(type);
    // The checker already checked source construction. LEGACY generic rest
    // forwarding can copy into the erased component class without knowing
    // the caller's concrete type argument (see CheckCallRestArrayClass).
    auto *layout = storage != nullptr ? storage : type;
    if (layout->IsReadonlyArrayType()) {
        // Readonly array views are backed by the same fresh mutable storage.
        layout = checker->CreateResizableArrayType(const_cast<checker::Type *>(elementType));
    }
    if (first == nullptr && elements.Size() == 1U && elements[0] != nullptr && elements[0]->IsSpreadElement() &&
        elements[0]->AsSpreadElement()->GetResolvedSpreadKind() == ir::SpreadElement::ResolvedSpreadKind::INDEXABLE) {
        return BuildIndexedSpread(body, elements[0]->AsSpreadElement(), elementType, layout);
    }
    if (std::any_of(elements.begin(), elements.end(),
                    [](auto *element) { return element != nullptr && element->IsSpreadElement(); })) {
        return BuildArraySpreads(body, origin, elements, elementType, layout, first);
    }
    ArenaVector<tir::Value const *> values(allocator->Adapter());
    values.reserve(elements.Size() + (first != nullptr ? 1U : 0U));
    if (first != nullptr) {
        values.push_back(first);
    }
    for (auto *element : elements) {
        if (element == nullptr) {
            return nullptr;
        }
        auto *value = body.Operand(element, elementType);
        if (value == nullptr) {
            return nullptr;
        }
        values.push_back(value);
    }
    return allocator->New<tir::Value>(tir::Value {origin, tir::ArrayLiteral {layout, std::move(values)}});
}

static tir::Value const *BuildTuple(BodyBuilder const &body, ir::AstNode const *origin, checker::TupleType const *tuple,
                                    tir::Operands elements, tir::Value const *first = nullptr)
{
    auto *checker = body.ctx->GetChecker();
    auto *wrapper = tuple->GetWrapperType();
    auto const &constructors = wrapper->ConstructSignatures(checker);
    auto const count = tuple->GetTupleSize();
    if (constructors.size() != 1U || constructors.front()->ArgCount() != count) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    bool const spread = std::any_of(elements.begin(), elements.end(),
                                    [](auto *element) { return element != nullptr && element->IsSpreadElement(); });
    tir::Sequence sequence {allocator};
    tir::ValueBuilder values {body.ctx, origin};
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    inputs.reserve(count);
    auto append = [&](tir::Value const *value) {
        if (value == nullptr) {
            return false;
        }
        inputs.push_back(spread ? values.Read(values.Bind(sequence.code, value)) : value);
        return true;
    };
    if (first != nullptr && (count == 0 || !append(first))) {
        return nullptr;
    }
    for (auto *element : elements) {
        if (element == nullptr) {
            return nullptr;
        }
        if (!element->IsSpreadElement()) {
            if (inputs.size() == count || !append(body.Operand(element, tuple->GetTypeAtIndex(inputs.size())))) {
                return nullptr;
            }
            continue;
        }
        if (!ReadTupleSpread(body, sequence.code, element->AsSpreadElement(), [&](auto *value) {
                return inputs.size() != count &&
                       append(ConvertForAssignment(body, value, tuple->GetTypeAtIndex(inputs.size())));
            })) {
            return nullptr;
        }
    }
    if (inputs.size() != count) {
        return nullptr;
    }
    tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, origin, wrapper, constructors.front()};
    auto *result = allocator->New<tir::Value>(tir::Value {origin, tir::Call {site, std::move(inputs)}});
    sequence.result = result;
    return spread ? allocator->New<tir::Value>(tir::Value {origin, std::move(sequence)}) : result;
}

static bool HasTypedCallLayout(checker::Signature const *target, size_t supplied)
{
    if (target == nullptr || !target->HasFunction() || supplied < target->MinArgCount()) {
        return false;
    }
    return target->HasRestParameter() || supplied <= target->ArgCount();
}

static tir::Value const *CopyAssignmentInput(public_lib::Context *context, tir::Value const *value)
{
    if (value == nullptr || !value->Type()->IsBigIntType()) {
        return value;
    }
    return ConstructBigInt(context, value);
}

static tir::Value const *BuildStoredValue(BodyBuilder const &body, ir::Expression const *source,
                                          checker::Type const *result)
{
    return CopyAssignmentInput(body.ctx, body.Operand(source, result));
}

static tir::Value *TrapAfter(public_lib::Context *ctx, tir::Value const *value)
{
    auto *allocator = ctx->Allocator();
    auto *origin = value->origin;
    tir::Sequence sequence {allocator};
    sequence.code.statements.emplace_back(tir::Evaluate {value});
    sequence.result = allocator->New<tir::Value>(tir::Value {origin, tir::Trap {ctx->GetChecker()->GlobalNeverType()}});
    return allocator->New<tir::Value>(tir::Value {origin, std::move(sequence)});
}

static tir::Value const *BuildThunk(BodyBuilder const &body, ir::Expression const *source, checker::ArrowType *type,
                                    BodyTransforms::Inputs inherited)
{
    auto *outer = body.Bindings();
    if (outer == nullptr || body.calls == nullptr) {
        return nullptr;
    }
    auto *receiver = body.adaptation == nullptr ? nullptr : body.adaptation->receiver;
    auto prepared =
        PrepareThunk(body.ctx, source, type, {body.function, body.calls->locals, outer, receiver, inherited});
    if (!prepared) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    tir::Block code {prepared->implementation->Scope(), ArenaVector<tir::Statement>(allocator->Adapter())};
    LocalBindings locals;
    prepared->BindCaptures(locals);
    FunctionBody::ReturnMapper const map;
    BodyBuilder::Adaptation adaptation {locals, map, prepared->bodyInputs, code.scope, prepared->receiver};
    // The expression retains its lexical owner. All storage and implicit
    // arguments now come from the lifted implementation's capture slots.
    BodyBuilder builder {body.ctx, body.function, code, body.calls, nullptr, &adaptation};
    auto *result = builder.Operand(source, type->ArrowSignature()->ReturnType());
    if (result == nullptr) {
        return nullptr;
    }
    code.statements.emplace_back(tir::Return {source, result});
    auto *value = allocator->New<tir::Value>(tir::Value {source, tir::ClosureAllocation {type}});
    body.calls->closures.emplace_back(DeferredClosure {std::move(*prepared), std::move(code), value});
    return value;
}

static tir::Value const *BuildArgument(BodyBuilder const &body, ir::Expression const *argument,
                                       checker::Type const *type)
{
    auto *transforms = body.ctx->bodyTransforms.get();
    if (transforms == nullptr) {
        return body.Operand(argument, type);
    }
    auto it = transforms->arguments.find(argument);
    if (it == transforms->arguments.end()) {
        return body.Operand(argument, type);
    }
    auto const &edit = it->second;
    auto inputs = body.adaptation == nullptr ? BodyTransforms::Inputs {} : body.adaptation->leading;
    auto inherited = transforms->capturesInputs.count(argument) != 0 ? inputs : BodyTransforms::Inputs {};
    auto *input =
        edit.thunk == nullptr ? body.Operand(argument, type) : BuildThunk(body, argument, edit.thunk, inherited);
    auto *result = input == nullptr ? nullptr : edit.wrap(inputs, input);
    return result != nullptr && body.ctx->GetChecker()->Relation()->IsSubtypeOf(result->Type(), type) ? result : nullptr;
}

static bool AddImplicitArguments(BodyBuilder const &body, ir::AstNode const *origin, checker::Signature const *source,
                                 ArenaVector<tir::Value const *> &inputs)
{
    auto *transforms = body.ctx->bodyTransforms.get();
    if (transforms == nullptr || body.adaptation == nullptr) {
        return false;
    }
    auto it = transforms->calls.find(origin);
    if (it == transforms->calls.end()) {
        return false;
    }
    auto arguments = it->second(body.adaptation->leading);
    auto types = transforms->Prefix(source);
    if (types.Size() != arguments.size() || types.Size() != source->Kind()->implicitArguments) {
        return false;
    }
    for (size_t i = 0; i < arguments.size(); ++i) {
        auto *input = arguments[i];
        if (input == nullptr || !body.ctx->GetChecker()->Relation()->IsSubtypeOf(input->Type(), types[i])) {
            return false;
        }
        inputs.push_back(input);
    }
    return true;
}

static tir::Value *BuildCallOperands(BodyBuilder const &body, tir::CallSite site, tir::Operands arguments,
                                     tir::Value const *receiver = nullptr, checker::Signature const *arrow = nullptr,
                                     bool discarded = false)
{
    auto *allocator = body.ctx->Allocator();
    auto *checker = body.ctx->GetChecker();
    auto *source = arrow != nullptr ? arrow : site.target;
    if (arrow == nullptr) {
        site.target = tir::ProjectCallTarget(body.ctx, site.origin, source);
        if (site.target == nullptr) {
            return nullptr;
        }
    }
    bool const spreadsTuple = arrow != nullptr && arrow->HasRestParameter() && !arrow->HasOpenRest() &&
                              arguments.Size() == source->ArgCount() + 1U && arguments[source->ArgCount()] != nullptr &&
                              arguments[source->ArgCount()]->IsSpreadElement();
    auto const fixed = arrow != nullptr && !spreadsTuple ? source->FixedParameterCount() : source->ArgCount();
    bool const packed = arrow != nullptr && arrow->RuntimeInvocationArity() >= checker::GlobalTypesHolder::FUNCTION_N_ARITY;
    tir::Sequence sequence {allocator};
    tir::ValueBuilder values {body.ctx, site.origin};
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    inputs.reserve(site.ParameterCount() + static_cast<size_t>(site.HasReceiver()));
    auto append = [&](tir::Value const *input) {
        inputs.push_back(spreadsTuple ? values.Read(values.Bind(sequence.code, input)) : input);
    };
    // A static call can take a checked implicit argument, such as a primitive
    // receiver or a class factory. It belongs in the rest container if there
    // are no fixed parameters.
    size_t const first = receiver != nullptr && !site.HasReceiver() ? 1U : 0U;
    auto *restPrefix = first > fixed ? receiver : nullptr;
    if (site.HasReceiver() && receiver != nullptr) {
        append(receiver);
    }
    if (!site.HasReceiver() && receiver != nullptr && restPrefix == nullptr) {
        append(receiver);
    }
    // Dispatch and extension receivers precede the implicit arguments. Keep
    // source indices for parameter conversion, defaults and rest packing.
    auto const offset = static_cast<size_t>(source->IsExtensionFunction());
    if (source->Kind() != nullptr && first >= offset && !AddImplicitArguments(body, site.origin, source, inputs)) {
        return nullptr;
    }
    size_t supplied = 0;
    for (size_t i = first; i < fixed; ++i) {
        if (supplied == arguments.Size()) {
            if (arrow == nullptr && !source->HasRestParameter()) {
                break;  // Ordinary trailing omissions are part of the call layout.
            }
            auto omitted = tir::Constant {checker->GlobalUndefinedType(), std::monostate {}};
            append(allocator->New<tir::Value>(tir::Value {site.origin, omitted}));
            continue;
        }
        auto *argument = arguments[supplied++];
        auto *type = checker::GetCallParameterType(checker, source, i, false);
        if (type == nullptr) {
            return nullptr;
        }
        if (argument == nullptr) {
            auto *undefined = checker->GlobalUndefinedType();
            if (!checker->Relation()->IsSubtypeOf(undefined, type)) {
                return nullptr;
            }
            append(allocator->New<tir::Value>(tir::Value {site.origin, tir::Constant {undefined, std::monostate {}}}));
            continue;
        }
        if (argument->IsSpreadElement()) {
            return nullptr;
        }
        auto *input = site.assignmentType != nullptr && i + 1U == fixed
                          ? BuildStoredValue(body, argument, site.assignmentType)
                          : BuildArgument(body, argument, type);
        if (input == nullptr) {
            return nullptr;
        }
        append(input);
        if (source->Kind() != nullptr && i + 1U == offset && !AddImplicitArguments(body, site.origin, source, inputs)) {
            return nullptr;
        }
        if (input->Type()->IsNeverType() && !packed && !spreadsTuple) {
            // Any missing slots are unreachable. Keep the receiver's and
            // preceding arguments' conversions in the call's checked layout.
            site.assignmentType = nullptr;
            auto *evaluation =
                allocator->New<tir::Value>(tir::Value {site.origin, tir::Call {site, std::move(inputs)}});
            return TrapAfter(body.ctx, evaluation);
        }
    }
    if (spreadsTuple) {
        auto *spread = arguments[supplied]->AsSpreadElement();
        size_t index = fixed;
        if (!ReadTupleSpread(body, sequence.code, spread,
                             [&](auto *input) {
                                 auto *type = checker::GetCallParameterType(checker, source, index, false);
                                 auto *value = type != nullptr ? ConvertForAssignment(body, input, type) : nullptr;
                                 if (value == nullptr) {
                                     return false;
                                 }
                                 inputs.push_back(value);
                                 ++index;
                                 return true;
                             }) ||
            index != source->InvocationArity()) {
            return nullptr;
        }
    } else if (source->HasOpenRest() || (arrow == nullptr && source->HasRestParameter())) {
        auto elements = supplied == arguments.Size() ? tir::Operands {} : arguments.SubSpan(supplied);
        auto *container = source->RestContainer();
        // An arrow receives a single erased array for an open rest. A
        // method receives the container described by its declaration.
        auto *storage = arrow != nullptr ? checker->CreateArrayType(checker->GlobalAnyType()) : nullptr;
        auto *rest = container->IsTupleType()
                         ? BuildTuple(body, site.origin, container->AsTupleType(), elements, restPrefix)
                         : BuildArray(body, site.origin, container, elements, storage, restPrefix);
        if (rest == nullptr) {
            return nullptr;
        }
        inputs.push_back(rest);
    } else if (supplied != arguments.Size()) {
        return nullptr;
    }
    if (packed) {
        // FunctionN accepts one Any[] slot. This outer array is distinct from
        // the container already built for an open rest argument.
        ES2PANDA_ASSERT(receiver != nullptr && site.ParameterCount() == 1U &&
                        inputs.size() == arrow->RuntimeInvocationArity() + 1U);
        auto *storage = site.ParameterAt(0).type;
        auto *element = tir::ArrayElementType(checker, storage);
        tir::Sequence pack {allocator};
        ArenaVector<tir::Value const *> elements(allocator->Adapter());
        elements.reserve(inputs.size() - 1U);
        // Evaluate and convert the arguments before allocating the invocation array.
        for (size_t i = 1U; i < inputs.size(); ++i) {
            auto *slot = tir::NewLocal(body.ctx, pack.code.scope, element);
            pack.code.statements.emplace_back(tir::Evaluate {inputs[i], slot});
            elements.push_back(values.Read(slot));
        }
        pack.result =
            allocator->New<tir::Value>(tir::Value {site.origin, tir::ArrayLiteral {storage, std::move(elements)}});
        inputs.resize(1U);
        inputs.push_back(allocator->New<tir::Value>(tir::Value {site.origin, std::move(pack)}));
    }
    if (discarded) {
        site.assignmentType = nullptr;
    }
    auto *value = allocator->New<tir::Value>(tir::Value {site.origin, tir::Call {site, std::move(inputs)}});
    if (spreadsTuple) {
        sequence.result = value;
        return allocator->New<tir::Value>(tir::Value {site.origin, std::move(sequence)});
    }
    return value;
}

static std::optional<tir::Evaluate> BuildPropertyInitializer(BodyBuilder const &body, ir::Property const *property,
                                                             tir::Value const *receiver,
                                                             checker::Signature const *mapSet)
{
    auto const &target = property->InitTarget();
    if (mapSet != nullptr) {
        auto *method = mapSet;
        std::array<ir::Expression const *, 2U> arguments {property->Key(), property->Value()};
        auto *call = BuildCallOperands(body, {tir::CallSite::Kind::VIRTUAL, property, method->ReturnType(), method},
                                       tir::Operands(arguments), receiver);
        return call == nullptr ? std::nullopt : std::optional {tir::Evaluate {call}};
    }
    if (std::holds_alternative<std::monostate>(target)) {
        return std::nullopt;
    }
    // A concrete literal already carries the exact selected field or setter,
    // including the substitution made through an inherited declaration.
    auto *input = BuildStoredValue(body, property->Value(), property->TsType());
    if (input == nullptr) {
        return std::nullopt;
    }
    if (auto *field = std::get_if<varbinder::LocalVariable *>(&target)) {
        if (tir::FieldStorage(*field) == nullptr || checker::Checker::IsVariableStatic(*field)) {
            return std::nullopt;
        }
        return tir::Evaluate {input, tir::Field {receiver, *field, property->TsType()}};
    }
    auto *setter = std::get_if<checker::Signature const *>(&target);
    if (setter == nullptr || (*setter)->IsExtensionAccessor()) {
        return std::nullopt;
    }
    auto *call = tir::ValueBuilder(body.ctx, property).VirtualCall(*setter, receiver, {&input, 1});
    return call == nullptr ? std::nullopt : std::optional {tir::Evaluate {call}};
}

static tir::Value const *BuildAnonymousLiteral(BodyBuilder const &body, ir::ObjectExpression const *expr)
{
    auto *allocator = body.ctx->Allocator();
    ArenaVector<tir::ObjectLiteral::Property> properties(allocator->Adapter());
    ArenaVector<tir::ObjectLiteral::Capture> captures(allocator->Adapter());
    bool captureInputs = false;
    for (auto *element : expr->Properties()) {
        auto *property = element->AsProperty();
        if (property->TsType() != nullptr && property->TsType()->IsMethodType()) {
            auto *method = property->Value();
            if (!method->IsArrowFunctionExpression()) {
                return nullptr;
            }
            auto *function = method->AsArrowFunctionExpression()->Function();
            auto *transforms = body.ctx->bodyTransforms.get();
            captureInputs |= transforms != nullptr && transforms->capturesInputs.count(function) != 0;
            for (auto *var : varbinder::FindCaptured(allocator, method)) {
                if (std::any_of(captures.begin(), captures.end(), [var](auto &item) { return item.source == var; })) {
                    continue;
                }
                LocalBinding binding {var->AsLocalVariable()};
                if (auto *outer = body.Bindings()) {
                    auto it = outer->find(var);
                    if (it == outer->end()) {
                        return nullptr;
                    }
                    binding = it->second;
                }
                captures.push_back({GenName(body.ctx).View(), var, binding.slot, binding.getter, binding.setter});
            }
            continue;
        }
        auto *input = BuildStoredValue(body, property->Value(), property->TsType());
        if (input == nullptr) {
            return nullptr;
        }
        auto *key = property->Key();
        auto name = key->IsIdentifier() ? key->AsIdentifier()->Name() : key->AsStringLiteral()->Str();
        properties.push_back({name, input, property});
    }
    if (captureInputs) {
        if (body.adaptation == nullptr || body.adaptation->leading.Empty()) {
            return nullptr;
        }
        for (auto *input : body.adaptation->leading) {
            captures.push_back({GenName(body.ctx).View(), nullptr, input, nullptr, nullptr});
        }
    }
    auto &head = body.root.objectLiterals;
    tir::ObjectLiteral literal {expr->TsType()->AsObjectType(), body.Scope(), std::move(properties),
                                std::move(captures), head};
    head = allocator->New<tir::Value>(tir::Value {expr, std::move(literal)});
    return head;
}

static tir::Value const *BuildMapSpread(BodyBuilder const &body, ir::SpreadElement const *spread,
                                        varbinder::LocalVariable *map, checker::Signature const *set,
                                        checker::Signature const *forEach)
{
    auto *source = spread->Argument();
    if (body.calls == nullptr) {
        return nullptr;
    }
    auto *input = body.Operand(source, source->TsType());
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    auto *callback = forEach->Params().front()->TsType()->AsArrowType();
    auto prepared = PrepareGeneratedClosure(body.ctx, spread, body.function, callback, {{map, {map}}});
    if (!prepared) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    auto *scope = prepared->implementation->Scope();
    auto *receiver = scope->ParamScope()->Params().front();
    auto const &params = prepared->parameters;
    tir::ValueBuilder values {body.ctx, spread};
    auto *key = ConvertForAssignment(body, values.Read(params[1]), set->Params()[0]->TsType());
    auto *item = ConvertForAssignment(body, values.Read(params[0]), set->Params()[1]->TsType());
    tir::Value const *arguments[] {key, item};
    auto *store = values.VirtualCall(set, values.Read(receiver), {arguments, 2});
    if (store == nullptr) {
        return nullptr;
    }
    tir::Block code {scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    code.statements.emplace_back(tir::Evaluate {store});
    code.statements.emplace_back(tir::Return {spread, nullptr});
    auto *closure = allocator->New<tir::Value>(tir::Value {spread, tir::ClosureAllocation {callback}});
    body.calls->closures.emplace_back(DeferredClosure {std::move(*prepared), std::move(code), closure});
    tir::Value const *argument = closure;
    return values.VirtualCall(forEach, input, {&argument, 1});
}

static tir::Value const *BuildObjectInitialization(BodyBuilder const &body, ir::ObjectExpression const *expr)
{
    if (!expr->TsType()->IsObjectType()) {
        return nullptr;
    }
    auto *type = expr->TsType()->AsObjectType();
    if (type->HasObjectFlag(checker::ObjectFlags::INTERFACE | checker::ObjectFlags::ABSTRACT)) {
        if (!body.ctx->config->options->IsStacklessCoros() &&
            (expr->HasMethodDefinition() || type->HasObjectFlag(checker::ObjectFlags::ABSTRACT))) {
            return nullptr;
        }
        return BuildAnonymousLiteral(body, expr);
    }
    auto *constructor = expr->ConstructorSignature();
    if (constructor == nullptr || constructor->HasRestParameter()) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    auto *owner = constructor->Owner()->GetDeclNode()->AsClassDefinition();
    ArenaVector<ir::Expression const *> arguments(allocator->Adapter());
    if (owner->IsAnonymous()) {
        arguments.resize(constructor->ArgCount(), nullptr);
    }
    bool hasWrites = false;
    for (auto *element : expr->Properties()) {
        if (element->IsSpreadElement()) {
            hasWrites = true;
            continue;
        }
        if (!element->IsProperty()) {
            return nullptr;
        }
        auto *property = element->AsProperty();
        if (auto *index = std::get_if<size_t>(&property->InitTarget())) {
            if (*index >= arguments.size() || arguments[*index] != nullptr) {
                return nullptr;
            }
            arguments[*index] = property->Value();
        } else {
            hasWrites = true;
        }
    }
    if (!HasTypedCallLayout(constructor, arguments.size())) {
        return nullptr;
    }
    // LEGACY: the anonymous constructor evaluates readonly inputs in its
    // parameter order before the mutable fields are initialized.
    auto *construction = BuildCallOperands(body, {tir::CallSite::Kind::CONSTRUCT, expr, expr->TsType(), constructor},
                                           tir::Operands(arguments));
    if (construction == nullptr || !hasWrites) {
        return construction;
    }
    auto *slot = tir::NewLocal(body.ctx, body.Scope(), expr->TsType());
    auto *receiver = tir::ValueBuilder(body.ctx, expr).Read(slot);
    tir::Sequence sequence {allocator};
    auto &steps = sequence.code.statements;
    steps.reserve(expr->Properties().size() + 1U);
    steps.emplace_back(tir::Evaluate {construction, slot});
    auto *map = expr->MapEntries();
    auto *mapSet = map != nullptr ? map->setter : nullptr;
    size_t traversal = 0;
    for (auto *element : expr->Properties()) {
        if (element->IsSpreadElement()) {
            if (map == nullptr || traversal == map->traversals.size()) {
                return nullptr;
            }
            auto *spread = BuildMapSpread(body, element->AsSpreadElement(), slot, mapSet, map->traversals[traversal++]);
            if (spread == nullptr) {
                return nullptr;
            }
            steps.emplace_back(tir::Evaluate {spread});
            continue;
        }
        auto *property = element->AsProperty();
        if (std::holds_alternative<size_t>(property->InitTarget())) {
            continue;
        }
        auto init = BuildPropertyInitializer(body, property, receiver, mapSet);
        if (!init) {
            return nullptr;
        }
        steps.push_back(*init);
    }
    sequence.result = receiver;
    return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static tir::Value const *ReadEnumValue(BodyBuilder const &body, checker::Type const *source, tir::Value const *value)
{
    if (value == nullptr || value->Type()->IsNeverType()) {
        return value;
    }
    auto *checker = body.ctx->GetChecker();
    auto *bound = checker->Relation()->GetConversionBound(source);
    ES2PANDA_ASSERT(bound != nullptr && bound->IsEnumType());
    // Resolve the payload entry on the enum itself. The same-named static
    // entry looks up a constant by name.
    auto *method = bound->AsEnumType()->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD,
                                                       checker::EnumType::VALUE_OF_METHOD_NAME);
    ES2PANDA_ASSERT(method != nullptr);
    auto const &entries = checker->GetTypeOfVariable(method)->AsMethodType()->CallSignatures();
    ES2PANDA_ASSERT(entries.size() == 1U);
    return tir::ValueBuilder(body.ctx, value->origin).VirtualCall(entries.front(), value);
}

static tir::Value const *BuildScalarOperand(BodyBuilder const &body, ir::Expression const *expr)
{
    auto *source = expr->TsType();
    auto *value = body.Operand(expr, source);
    if (value == nullptr || value->Type()->IsNeverType()) {
        return value;
    }
    if (source->IsNumericEnumType()) {
        value = ReadEnumValue(body, source, value);
        if (value == nullptr) {
            return nullptr;
        }
    }
    auto *type = body.ctx->GetChecker()->MaybeUnboxInRelation(value->Type());
    if (type == nullptr ||
        !type->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR | checker::TypeFlag::BOOLEAN)) {
        return nullptr;
    }
    return PrimitiveOperand(body, value, type);
}

static tir::Value const *BuildArrayIndex(BodyBuilder const &body, ir::Expression const *expr)
{
    if (expr == nullptr || expr->TsType() == nullptr) {
        return nullptr;
    }
    auto *index = BuildScalarOperand(body, expr);
    return index != nullptr && (index->Type()->IsNeverType() || tir::ArrayAccess::IsIndexType(index->Type())) ? index
                                                                                                              : nullptr;
}

static tir::Value const *BuildConstruction(BodyBuilder const &body, ir::NewClassInstanceExpression const *expr)
{
    // BuildValue checked assignability with the source arrow. The
    // constructor must name the actual class allocated at this point.
    auto *view = expr->TsType();
    auto *type = view->IsArrowType() ? expr->GetTypeRef()->TsType() : view;
    auto *target = expr->Signature();
    auto arguments = tir::Operands(expr->GetArguments());
    if (type->IsArrayType()) {
        if (arguments.Empty() || arguments.Size() > 2U) {
            return nullptr;
        }
        auto *length = BuildArrayIndex(body, arguments[0]);
        auto *fill = arguments.Size() == 1U ? nullptr : body.Operand(arguments[1], type->AsArrayType()->ElementType());
        if (length == nullptr || (arguments.Size() == 2U && fill == nullptr)) {
            return nullptr;
        }
        return body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::ArrayAllocation {type, length, fill}});
    }
    if (!type->IsObjectType() || !HasTypedCallLayout(target, arguments.Size()) ||
        !target->Function()->IsConstructor()) {
        return nullptr;
    }
    if (view->IsArrowType() && !body.ctx->GetChecker()->Relation()->IsRuntimeSubtypeOf(type, view)) {
        return nullptr;
    }
    if (type->IsStringType() && target->ArgCount() == 1U && arguments.Size() == 1U) {
        auto *parameter = target->Params().front()->TsType();
        if (!parameter->IsArrayType() || !parameter->AsArrayType()->IsValueArray()) {
            auto *input = body.Operand(arguments[0], parameter);
            if (input == nullptr || input->Type()->IsNeverType() || parameter->IsStringType()) {
                return input;
            }
            return body.ctx->Allocator()->New<tir::Value>(
                tir::Value {expr, tir::StringConversion {input, parameter, type}});
        }
    }
    return BuildCallOperands(body, {tir::CallSite::Kind::CONSTRUCT, expr, type, target}, arguments);
}

static tir::Value const *BuildSourceCall(BodyBuilder const &body, tir::SourceCall source, bool discarded = false)
{
    tir::Value const *receiver = nullptr;
    if (source.site.HasReceiver()) {
        auto *object = source.receiver;
        receiver = object == nullptr ? body.Receiver(source.site.origin) : body.Operand(object, source.receiverType);
        if (receiver == nullptr || receiver->Type()->IsNeverType()) {
            return receiver;
        }
        if (source.site.origin->IsCallExpression()) {
            auto *call = source.site.origin->AsCallExpression();
            if (auto *entry = tir::PrimitiveEntry(body.ctx->GetChecker(), call)) {
                source.site = {tir::CallSite::Kind::STATIC, call, call->TsType(), entry};
            }
        }
    }
    return BuildCallOperands(body, source.site, source.arguments, receiver, nullptr, discarded);
}

static tir::Operands CallArguments(ir::CallExpression const *call, ArenaVector<ir::Expression const *> &slots)
{
    auto const &arguments = call->Arguments();
    auto *trailing = call->TrailingLambda();
    if (trailing == nullptr) {
        return tir::Operands(arguments);
    }
    auto *signature = call->Signature();
    size_t const implicit = call->Factory() != nullptr || ir::GetExtensionReceiver(call) != nullptr ? 1U : 0U;
    ES2PANDA_ASSERT(!signature->HasRestParameter() && signature->ArgCount() > arguments.size() + implicit);
    slots.assign(arguments.begin(), arguments.end());
    slots.resize(signature->ArgCount() - implicit - 1U, nullptr);
    slots.push_back(trailing);
    return tir::Operands(slots);
}

static tir::Value const *BuildInvocation(BodyBuilder const &body, ir::CallExpression const *expr,
                                         tir::Operands arguments)
{
    auto *arrow = expr->ArrowView();
    auto *signature = arrow->ArrowSignature();
    auto arity = signature->RuntimeInvocationArity();
    if (!expr->TsType()->IsReferenceType()) {
        return nullptr;
    }
    auto *receiver = body.Operand(expr->Callee(), arrow);
    if (receiver == nullptr || receiver->Type()->IsNeverType()) {
        return receiver;
    }
    auto *entry = tir::InvocationEntry(body.ctx->GetChecker(), arity);
    tir::CallSite site {tir::CallSite::Kind::VIRTUAL, expr, entry->ReturnType(), entry};
    auto *value = BuildCallOperands(body, site, arguments, receiver, signature);
    if (value == nullptr) {
        return nullptr;
    }
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::Cast {value, expr->TsType()}});
}

static bool IsStaticQualifier(ir::Expression const *expr)
{
    varbinder::Variable const *binding = nullptr;
    if (expr->IsIdentifier()) {
        binding = expr->Variable();
    } else if (expr->IsMemberExpression()) {
        auto const *member = expr->AsMemberExpression();
        if (!member->IsComputed() && !member->IsOptional() && IsStaticQualifier(member->Object())) {
            binding = member->PropVar();
        }
    }
    auto const *decl = binding != nullptr ? binding->Declaration() : nullptr;
    return decl != nullptr && (decl->IsClassDecl() || decl->IsTypeAliasDecl() || decl->IsNameSpaceDecl() ||
                               (decl->Node() != nullptr && decl->Node()->IsImportNamespaceSpecifier()));
}

static tir::Value const *BuildUnionCall(BodyBuilder const &body, ir::CallExpression const *call,
                                        ir::MemberExpression const *member, tir::Operands operands);

static tir::Value const *BuildFactoryArgument(BodyBuilder const &body, ir::CallExpression const *call,
                                              checker::Signature const *target)
{
    auto const &factory = *call->Factory();
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto *arrow = factory.arrow;
    auto *parameter = checker::GetCallParameterType(checker, target, 0, false);
    auto prepared = PrepareGeneratedClosure(body.ctx, call, body.function, arrow, {});
    if (parameter == nullptr || !prepared) {
        return nullptr;
    }
    auto *scope = prepared->implementation->Scope();
    tir::Block code {scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    BodyBuilder builder {body.ctx, prepared->implementation, code, body.calls};
    auto *type = arrow->ArrowSignature()->ReturnType();
    auto *instance = BuildCallOperands(builder, {tir::CallSite::Kind::CONSTRUCT, call, type, factory.constructor}, {});
    if (instance == nullptr) {
        return nullptr;
    }
    code.statements.emplace_back(tir::Return {call, instance});
    auto *closure = allocator->New<tir::Value>(tir::Value {call, tir::ClosureAllocation {arrow}});
    body.calls->closures.emplace_back(DeferredClosure {std::move(*prepared), std::move(code), closure});
    return ConvertForAssignment(body, closure, parameter);
}

static tir::Value const *BuildCall(BodyBuilder const &body, ir::CallExpression const *call)
{
    ArenaVector<ir::Expression const *> slots(body.ctx->Allocator()->Adapter());
    auto const arguments = CallArguments(call, slots);
    if (call->ArrowView() != nullptr) {
        return BuildInvocation(body, call, arguments);
    }
    if (auto type = tir::Constant::ReflectedType(body.ctx->GetChecker(), call)) {
        return body.ctx->Allocator()->New<tir::Value>(tir::Value {call, *type});
    }
    auto *callee = call->Callee();
    if (callee->IsMemberExpression() && !callee->AsMemberExpression()->GetComponentTypeMemberAccessors().empty()) {
        return BuildUnionCall(body, call, callee->AsMemberExpression(), arguments);
    }
    auto *target = call->Signature();
    auto *extension = ir::GetExtensionReceiver(call);
    auto const supplied = arguments.Size() + (call->Factory() != nullptr || extension != nullptr ? 1U : 0U);
    if (!HasTypedCallLayout(target, supplied) || callee->TsType() == nullptr) {
        return nullptr;
    }
    if (call->IsConstructorCall()) {
        auto source = tir::SourceCall::From(call);
        source.arguments = arguments;
        return BuildSourceCall(body, source);
    }
    auto *calleeType = callee->TsType();
    if (extension != nullptr ||
        (calleeType->IsObjectType() && target->HasSignatureFlag(checker::SignatureFlags::STATIC) &&
         IsStaticQualifier(callee))) {
        tir::CallSite const site {tir::CallSite::Kind::STATIC, call, call->TsType(), target, call->UncheckedType()};
        if (extension != nullptr) {
            auto *parameter = checker::GetCallParameterType(body.ctx->GetChecker(), target, 0, false);
            auto *receiver = parameter == nullptr ? nullptr : body.Operand(extension, parameter);
            return receiver == nullptr || receiver->Type()->IsNeverType()
                       ? receiver
                       : BuildCallOperands(body, site, arguments, receiver);
        }
        auto *factory =
            call->Factory() == nullptr || body.calls == nullptr ? nullptr : BuildFactoryArgument(body, call, target);
        if (call->Factory() != nullptr && factory == nullptr) {
            return nullptr;
        }
        return BuildCallOperands(body, site, arguments, factory);
    }
    // A selector can expose both a method group and extensions. The checker
    // has already selected the entry, and the selector type is not an operand.
    if (!calleeType->IsMethodType() && !calleeType->IsExtensionFuncHelperType()) {
        return nullptr;
    }
    auto *relation = body.ctx->GetChecker()->Relation();
    // A read from a projected generic receiver can expose the captured return's bound.
    if (!relation->IsSubtypeOf(call->TsType(), target->ReturnType()) &&
        !relation->IsSubtypeOf(target->ReturnType(), call->TsType())) {
        return nullptr;
    }
    if (!callee->IsIdentifier() && !callee->IsIntrinsicNode()) {
        // A union member can have several selected targets. It still needs
        // dispatch lowering, even if they happen to have identical signatures.
        if (!callee->IsMemberExpression() || callee->AsMemberExpression()->IsComputed() ||
            (target->HasSignatureFlag(checker::SignatureFlags::STATIC) &&
             !IsStaticQualifier(callee->AsMemberExpression()->Object()))) {
            return nullptr;
        }
    }
    if (auto *transforms = body.ctx->bodyTransforms.get(); transforms != nullptr && body.adaptation != nullptr) {
        auto replacement = transforms->replacements.find(call);
        if (replacement != transforms->replacements.end()) {
            auto *value = replacement->second(body.adaptation->leading);
            auto *checker = body.ctx->GetChecker();
            if (value == nullptr || !call->Arguments().empty() ||
                !target->HasSignatureFlag(checker::SignatureFlags::STATIC) || !target->Params().empty() ||
                !checker->Relation()->IsIdenticalTo(checker->MaybeBoxType(value->Type()),
                                                    checker->MaybeBoxType(call->TsType()))) {
                return nullptr;
            }
            return value;
        }
    }
    auto source = tir::SourceCall::From(call);
    source.arguments = arguments;
    source.site.target = target;
    return BuildSourceCall(body, source);
}

static std::optional<tir::Field> BuildStaticField(checker::TypeRelation *relation, varbinder::Variable const *field,
                                                  checker::Type const *type)
{
    auto *slot = field->IsLocalVariable() ? tir::FieldStorage(field) : nullptr;
    // The checked binding can already carry its type before the storage
    // declaration is lowered, including for fields owned by imports.
    if (slot == nullptr || !slot->HasAnyModifier(ir::ModifierFlags::STATIC) ||
        !relation->IsIdenticalTo(type, slot->Id()->Variable()->TsType())) {
        return std::nullopt;
    }
    return tir::Field {nullptr, field->AsLocalVariable()};
}

static std::optional<tir::Field> BuildField(BodyBuilder const &body, ir::MemberExpression const *member)
{
    if (member->IsOptional() || !member->GetComponentTypeMemberAccessors().empty()) {
        return std::nullopt;
    }
    auto *field = member->IsComputed() ? GetTupleField(body.ctx->GetChecker(), member) : member->PropVar();
    if (field == nullptr) {
        return std::nullopt;
    }
    auto *type = member->TsType();
    if (checker::Checker::IsVariableStatic(field)) {
        if (member->IsComputed() || member->UncheckedType() != nullptr || !IsStaticQualifier(member->Object())) {
            return std::nullopt;
        }
        return BuildStaticField(body.ctx->GetChecker()->Relation(), field, type);
    }
    // Bound method groups have no storage.
    auto *slot = tir::FieldStorage(field);
    if (slot == nullptr) {
        return std::nullopt;
    }
    auto *receiver = body.Operand(member->Object(), GetMemberReceiverType(member));
    if (receiver == nullptr) {
        return std::nullopt;
    }
    return tir::Field {receiver, field, type == slot->Id()->Variable()->TsType() ? nullptr : type};
}

static checker::AccessorResolution const *Accessors(ir::Expression const *access)
{
    return access->IsMemberExpression() ? access->AsMemberExpression()->Accessors()
           : access->IsIdentifier()     ? access->AsIdentifier()->Accessors()
                                        : nullptr;
}

static bool CanBuildAccessor(ir::Expression const *access, checker::Signature const *target)
{
    if (target == nullptr || !target->HasFunction()) {
        return false;
    }
    bool const isStatic = target->HasSignatureFlag(checker::SignatureFlags::STATIC);
    if (!access->IsMemberExpression()) {
        return isStatic && !target->IsExtensionAccessor();
    }
    auto *member = access->AsMemberExpression();
    return !member->IsOptional() && member->GetComponentTypeMemberAccessors().empty() &&
           (member->IsComputed() || target->IsExtensionAccessor() || !isStatic || IsStaticQualifier(member->Object()));
}

static tir::Value const *BuildAccessor(BodyBuilder const &body, ir::Expression const *access,
                                       ir::AssignmentExpression const *assignment = nullptr, bool discarded = false)
{
    auto *accessors = Accessors(access);
    auto *target = assignment != nullptr ? accessors->Setter() : accessors->Getter();
    if (!CanBuildAccessor(access, target) ||
        (assignment == nullptr &&
         !body.ctx->GetChecker()->Relation()->IsIdenticalTo(target->ReturnType(), access->TsType()))) {
        return nullptr;
    }
    tir::AccessorCall operation(access, target, assignment);
    return BuildSourceCall(body, operation.View(), discarded);
}

static tir::Value const *BuildArrayAccess(BodyBuilder const &body, ir::MemberExpression const *member,
                                          checker::Type const *arrayType)
{
    if (member->IsOptional()) {
        return nullptr;
    }
    auto *receiver = body.Operand(member->Object(), arrayType);
    if (receiver == nullptr) {
        return nullptr;
    }
    tir::ArrayAccess access {receiver, arrayType, member->TsType(), tir::ArrayAccess::Length {}};
    if (member->IsComputed()) {
        auto *input = BuildArrayIndex(body, member->Property());
        if (input == nullptr) {
            return nullptr;
        }
        access.operation = tir::ArrayAccess::Element {input, member->UncheckedType()};
    }
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {member, access});
}

static bool IsWritableArrayElement(ir::MemberExpression const *member)
{
    auto *array = member->ReceiverType();
    return array != nullptr && array->IsArrayType() && !array->HasTypeFlag(checker::TypeFlag::READONLY) &&
           member->IsComputed() && !member->IsOptional() && member->Accessors() == nullptr &&
           member->GetComponentTypeMemberAccessors().empty();
}

static tir::Value const *BuildArrayStore(BodyBuilder const &body, ir::MemberExpression const *member,
                                         ir::AstNode const *origin, checker::Type const *type, tir::Value const *input)
{
    if (!IsWritableArrayElement(member) || input == nullptr) {
        return nullptr;
    }
    auto *array = member->ReceiverType();
    auto *receiver = body.Operand(member->Object(), array);
    auto *index = receiver == nullptr ? nullptr : BuildArrayIndex(body, member->Property());
    if (index == nullptr) {
        return nullptr;
    }
    return body.ctx->Allocator()->New<tir::Value>(
        tir::Value {origin, tir::ArrayAccess {receiver, array, type, tir::ArrayAccess::Store {index, input}}});
}

static std::optional<tir::Field> BuildWriteField(BodyBuilder const &body, ir::Expression const *target)
{
    if (target->IsIdentifier()) {
        auto *variable = target->Variable();
        if (variable == nullptr || !checker::Checker::IsVariableStatic(variable) || Accessors(target) != nullptr) {
            return std::nullopt;
        }
        return BuildStaticField(body.ctx->GetChecker()->Relation(), variable, target->TsType());
    }
    if (!target->IsMemberExpression()) {
        return std::nullopt;
    }
    auto *member = target->AsMemberExpression();
    if (member->Accessors() != nullptr ||
        (member->ReceiverType() != nullptr && member->ReceiverType()->IsArrayType())) {
        return std::nullopt;
    }
    return BuildField(body, member);
}

static std::optional<tir::Evaluate> BuildFieldStore(BodyBuilder const &body, ir::AssignmentExpression const *assignment)
{
    if (assignment->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        return std::nullopt;
    }
    auto field = BuildWriteField(body, assignment->Left());
    if (!field) {
        return std::nullopt;
    }
    auto *value = BuildStoredValue(body, assignment->Right(), assignment->TsType());
    return value == nullptr ? std::nullopt : std::optional {tir::Evaluate {value, *field}};
}

static tir::Value const *BuildBigIntOperand(BodyBuilder const &body, ir::Expression const *expr, bool floating)
{
    auto *checker = body.ctx->GetChecker();
    auto *input = body.Operand(expr, expr->TsType());
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    if (expr->TsType()->IsBigIntType()) {
        if (!floating) {
            return input;
        }
        // LEGACY comparisons with floating-point operands round the bigint
        // to double. Keep that behavior when emitting the checked operation.
        return body.ctx->Allocator()->New<tir::Value>(
            tir::Value {expr, tir::BigIntToDouble {input, checker->GlobalDoubleType()}});
    }
    auto *from = checker->MaybeUnboxInRelation(expr->TsType());
    if (from == nullptr || !from->HasTypeFlag(checker::TypeFlag::NUMERIC)) {
        return nullptr;
    }
    input = PrimitiveOperand(body, input, from);
    if (floating) {
        return PrimitiveOperand(body, input, checker->GlobalDoubleType());
    }
    if (from->IsDoubleType() || from->IsFloatType()) {
        return nullptr;
    }
    return ConstructBigInt(body.ctx, PrimitiveOperand(body, input, checker->GlobalLongType()));
}

static std::optional<tir::Condition> BuildComparison(BodyBuilder const &body, ir::BinaryExpression const *test)
{
    auto *type = test->OperationType();
    if (!tir::Comparison::Supports(test->OperatorType(), type)) {
        return std::nullopt;
    }
    auto *checker = body.ctx->GetChecker();
    bool const orderedBigInt = test->IsOrderedComparison() && type->IsBigIntType();
    auto isFloating = [checker](ir::Expression const *expr) {
        auto *primitive = checker->MaybeUnboxInRelation(expr->TsType());
        return primitive != nullptr && (primitive->IsFloatType() || primitive->IsDoubleType());
    };
    bool const floating = orderedBigInt && (isFloating(test->Left()) || isFloating(test->Right()));
    auto operand = [&](ir::Expression const *expr) {
        if (orderedBigInt) {
            return BuildBigIntOperand(body, expr, floating);
        }
        if (type->IsReferenceType()) {
            return body.Operand(expr, expr->TsType());
        }
        // Primitive promotion happens after each operand is unboxed at its own width.
        auto *primitive = body.ctx->GetChecker()->MaybeUnboxInRelation(expr->TsType());
        return primitive == nullptr ? nullptr : PrimitiveOperand(body, body.Operand(expr, expr->TsType()), primitive);
    };
    auto *left = operand(test->Left());
    if (left == nullptr) {
        return std::nullopt;
    }
    auto *right = operand(test->Right());
    if (right == nullptr) {
        return std::nullopt;
    }
    return tir::Condition {
        test, tir::Comparison {test->OperatorType(), left, right, floating ? checker->GlobalDoubleType() : type}};
}

static bool IsLogicalNot(ir::Expression const *expr)
{
    return expr->IsUnaryExpression() &&
           expr->AsUnaryExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK;
}

static std::optional<tir::Condition> BuildCondition(BodyBuilder const &body, ir::Expression const *test)
{
    using Kind = tir::Condition::Kind;
    if (test->TsType() == nullptr) {
        return std::nullopt;
    }
    if (IsLogicalNot(test)) {
        auto condition = BuildCondition(body, test->AsUnaryExpression()->Argument());
        if (condition) {
            condition->negated = !condition->negated;
        }
        return condition;
    }
    if (test->IsBinaryExpression()) {
        auto const *binary = test->AsBinaryExpression();
        auto const op = binary->OperatorType();
        if (binary->IsLogicalExtended()) {
            auto left = BuildCondition(body, binary->Left());
            if (!left) {
                return std::nullopt;
            }
            auto right = BuildCondition(body, binary->Right());
            if (!right) {
                return std::nullopt;
            }
            using Logical = tir::Condition::Logical;
            auto logical = op == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ? Logical::Op::AND : Logical::Op::OR;
            auto *allocator = body.ctx->Allocator();
            return tir::Condition {
                test, Logical {logical, allocator->New<tir::Condition>(*left), allocator->New<tir::Condition>(*right)}};
        }
        if (binary->IsEquality() || binary->IsOrderedComparison()) {
            return BuildComparison(body, binary);
        }
    }
    auto *value = body.Operand(test, test->TsType());
    if (value == nullptr) {
        return std::nullopt;
    }
    return tir::Condition {test, tir::Condition::Predicate {Kind::TRUTHY, value}};
}

static tir::Value const *BuildBoolean(BodyBuilder const &body, ir::Expression const *expr)
{
    auto condition = BuildCondition(body, expr);
    if (!condition) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    auto *type = expr->TsType();
    auto literal = [&](bool value) {
        return allocator->New<tir::Value>(tir::Value {expr, tir::Constant {type, value}});
    };
    bool const inverted = std::exchange(condition->negated, false);
    tir::Conditional result {*condition, literal(!inverted), literal(inverted), type};
    return allocator->New<tir::Value>(tir::Value {expr, result});
}

static bool CanDiscardKnownTest(ir::Expression const *test)
{
    auto isLocalRead = [](ir::Expression const *expr) {
        if (!expr->IsIdentifier() || expr->AsIdentifier()->Accessors() != nullptr) {
            return false;
        }
        auto *variable = expr->Variable();
        auto *decl = variable != nullptr ? variable->Declaration() : nullptr;
        auto *node = decl != nullptr ? decl->Node() : nullptr;
        return node != nullptr && node->IsIdentifier() && node->Parent() != nullptr &&
               node->Parent()->IsVariableDeclarator();
    };
    if (test->IsLiteral() || isLocalRead(test)) {
        return true;
    }
    if (!test->IsBinaryExpression() || !test->AsBinaryExpression()->IsEquality()) {
        return false;
    }
    auto isNullishLiteral = [](ir::Expression const *expr) {
        return expr->IsNullLiteral() || expr->IsUndefinedLiteral();
    };
    auto *comparison = test->AsBinaryExpression();
    return (isNullishLiteral(comparison->Left()) && isLocalRead(comparison->Right())) ||
           (isNullishLiteral(comparison->Right()) && isLocalRead(comparison->Left()));
}

static tir::Value const *BuildConditional(BodyBuilder const &body, ir::ConditionalExpression const *expr,
                                          checker::Type const *expected = nullptr)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto *test = expr->Test();
    auto *type = expected != nullptr ? expected : expr->TsType();
    // LEGACY the checker can leave a statically skipped arm without bindings.
    // Preserve the selected arm even when reflection violates the tested type.
    if (auto known = checker::TryResolveConditionalTestValue(checker, test)) {
        auto *selected = *known ? expr->Consequent() : expr->Alternate();
        if (selected->TsType() != nullptr &&
            (expected != nullptr || checker->Relation()->IsIdenticalTo(type, selected->TsType()))) {
            if (CanDiscardKnownTest(test)) {
                return body.Operand(selected, type);
            }
            auto *effect = body.Operand(test, test->TsType(), true);
            if (effect == nullptr || effect->Type()->IsNeverType()) {
                return effect;
            }
            auto *value = body.Operand(selected, type);
            if (value == nullptr) {
                return nullptr;
            }
            tir::Sequence sequence {allocator};
            sequence.code.statements.emplace_back(tir::Evaluate {effect});
            sequence.result = value;
            return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
        }
    }

    auto condition = BuildCondition(body, test);
    if (condition && condition->NeverCompletes()) {
        auto *never = checker->GlobalNeverType();
        auto *trap = allocator->New<tir::Value>(tir::Value {expr, tir::Trap {never}});
        return allocator->New<tir::Value>(tir::Value {expr, tir::Conditional {*condition, trap, trap, never}});
    }
    if (!condition) {
        return nullptr;
    }
    auto *consequent = body.Operand(expr->Consequent(), type);
    if (consequent == nullptr) {
        return nullptr;
    }
    auto *alternate = body.Operand(expr->Alternate(), type);
    if (alternate == nullptr) {
        return nullptr;
    }
    tir::Conditional conditional {*condition, consequent, alternate, type};
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, conditional});
}

static tir::Value const *BuildCoalesce(BodyBuilder const &body, ir::BinaryExpression const *expr)
{
    auto *checker = body.ctx->GetChecker();
    auto *type = expr->Left()->TsType();
    auto *left = body.Operand(expr->Left(), type);
    if (left == nullptr || type->IsNeverType() ||
        (!type->IsVoidType() && checker->Relation()->IsDisjointFromNullish(type))) {
        return left;
    }
    auto *right = body.Operand(expr->Right(), expr->TsType());
    if (right == nullptr) {
        return nullptr;
    }
    return tir::ValueBuilder(body.ctx, expr).Coalesce(body.Scope(), left, right, expr->TsType());
}

static tir::Value const *BuildArithmetic(BodyBuilder const &body, ir::BinaryExpression const *expr)
{
    auto *checker = body.ctx->GetChecker();
    auto *type = checker->MaybeUnboxType(expr->TsType());
    auto op = expr->OperatorType();
    if (!tir::Arithmetic::Supports(op, type) || expr->OperationType() == nullptr ||
        checker->MaybeUnboxType(expr->OperationType()) != type) {
        return nullptr;
    }
    auto operand = [&](ir::Expression const *source) {
        return type->IsBigIntType() ? BuildBigIntOperand(body, source, false) : BuildScalarOperand(body, source);
    };
    auto *left = operand(expr->Left());
    if (left == nullptr || left->Type()->IsNeverType()) {
        return left;
    }
    auto *right = operand(expr->Right());
    if (right == nullptr) {
        return nullptr;
    }
    return tir::ValueBuilder(body.ctx, expr).Binary(op, left, right, expr->TsType());
}

static varbinder::LocalVariable const *LocalSlot(ir::ScriptFunction const *function, ir::Expression const *expr)
{
    if (!expr->IsIdentifier()) {
        return nullptr;
    }
    auto *variable = expr->Variable();
    if (variable == nullptr || !variable->IsLocalVariable() || variable->LexicalBound()) {
        return nullptr;
    }
    auto *scope = function->Scope();
    auto *declaredScope = variable->GetScope();
    if (declaredScope != nullptr &&
        (declaredScope == scope->ParamScope() || declaredScope->EnclosingVariableScope() == scope)) {
        return variable->AsLocalVariable();
    }
    // LEGACY: lowered block expressions can retain a scope parent from the
    // original location. The declaration still belongs to its actual body.
    auto *declaration = variable->Declaration();
    auto *node = declaration != nullptr ? declaration->Node() : nullptr;
    return variable->HasFlag(varbinder::VariableFlags::LOCAL) && node != nullptr &&
                   util::Helpers::GetContainingFunction(node) == function
               ? variable->AsLocalVariable()
               : nullptr;
}

LocalBindings const *BodyBuilder::Bindings() const
{
    if (adaptation != nullptr) {
        return &adaptation->locals;
    }
    if (calls == nullptr) {
        return nullptr;
    }
    auto it = calls->bindings.find(function);
    return it == calls->bindings.end() ? nullptr : &it->second;
}

LocalBinding BodyBuilder::Binding(ir::Expression const *expr) const
{
    if (auto *bindings = Bindings()) {
        auto it = bindings->find(expr->Variable());
        if (it != bindings->end()) {
            return it->second;
        }
    }
    return {adaptation == nullptr ? LocalSlot(function, expr) : nullptr};
}

static tir::Value const *BuildStringConcat(BodyBuilder const &body, ir::Expression const *expr,
                                           tir::Value const *previous = nullptr)
{
    auto *allocator = body.ctx->Allocator();
    ArenaVector<tir::Value const *> parts(allocator->Adapter());
    auto const *type = previous == nullptr ? expr->TsType() : expr->AsAssignmentExpression()->OperationType();
    auto const op = expr->IsTemplateLiteral() ? tir::StringOperation::INTERPOLATION : tir::StringOperation::ADDITION;
    auto add = [&](ir::Expression const *item) {
        if (item->TsType() == nullptr) {
            return false;
        }
        auto *value = item->IsTemplateElement()
                          ? allocator->New<tir::Value>(
                                tir::Value {item, tir::Constant {item->TsType(), item->AsTemplateElement()->Cooked()}})
                          : body.Operand(item, item->TsType());
        if (op == tir::StringOperation::ADDITION && item->TsType()->IsStringEnumType()) {
            value = ReadEnumValue(body, item->TsType(), value);
        }
        if (value == nullptr) {
            return false;
        }
        parts.push_back(value);
        if (value->Type()->IsNeverType()) {
            type = value->Type();
        }
        return true;
    };
    if (previous != nullptr) {
        parts.push_back(previous);
        if (!add(expr->AsAssignmentExpression()->Right())) {
            return nullptr;
        }
    } else if (!tir::VisitStringParts(expr, add)) {
        return nullptr;
    }
    return allocator->New<tir::Value>(tir::Value {expr, tir::StringConcat {std::move(parts), type, op}});
}

static tir::Value const *BuildUpdateValue(BodyBuilder const &body, ir::Expression const *expr,
                                          tir::Value const *previous)
{
    auto *update = expr->IsUpdateExpression() ? expr->AsUpdateExpression() : nullptr;
    auto *assignment = update == nullptr ? expr->AsAssignmentExpression() : nullptr;
    auto *type = expr->TsType();
    auto *checker = body.ctx->GetChecker();
    auto *width = checker->MaybeUnboxType(type);
    auto op = tir::Arithmetic::UpdateOperator(update != nullptr ? update->OperatorType() : assignment->OperatorType());
    if (assignment != nullptr && op == lexer::TokenType::PUNCTUATOR_PLUS && assignment->OperationType() != nullptr &&
        assignment->OperationType()->IsStringType()) {
        auto *concat = BuildStringConcat(body, assignment, previous);
        return concat == nullptr ? nullptr : ConvertForAssignment(body, concat, type);
    }
    auto *checked = assignment == nullptr ? type : assignment->OperationType();
    auto *operation = checked == nullptr ? nullptr : checker->MaybeUnboxType(checked);
    if (operation == nullptr || !tir::Arithmetic::Supports(op, operation)) {
        return nullptr;
    }
    if (type->IsBigIntType() && operation->IsBigIntType() && previous->Type()->IsBigIntType()) {
        auto *allocator = body.ctx->Allocator();
        tir::Value one {expr, tir::Constant {checker->GlobalLongType(), int64_t {1}}};
        auto *right = assignment == nullptr ? ConstructBigInt(body.ctx, allocator->New<tir::Value>(one))
                                            : BuildBigIntOperand(body, assignment->Right(), false);
        return right == nullptr ? nullptr : tir::ValueBuilder(body.ctx, expr).Binary(op, previous, right, operation);
    }
    if (!width->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR | checker::TypeFlag::BOOLEAN)) {
        return nullptr;
    }
    auto *from = checker->MaybeUnboxInRelation(previous->Type());
    if (from == nullptr) {
        return nullptr;
    }
    auto *left = PrimitiveOperand(body, previous, from);
    tir::Value const *input;
    if (assignment != nullptr) {
        input = BuildScalarOperand(body, assignment->Right());
        if (input == nullptr) {
            return nullptr;
        }
    } else {
        tir::Constant one {width, int64_t {1}};
        if (width->IsFloatType() || width->IsDoubleType()) {
            one.data = 1.0;
        }
        input = body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, one});
    }
    auto *result =
        tir::ValueBuilder(body.ctx, expr)
            .Binary(op, PrimitiveOperand(body, left, operation), PrimitiveOperand(body, input, operation), operation);
    return PrimitiveOperand(body, result, width);
}

static bool ReturnsPrevious(ir::Expression const *expr, bool discarded)
{
    return !discarded && expr->IsUpdateExpression() && !expr->AsUpdateExpression()->IsPrefix();
}

static tir::Value const *StoreLocal(BodyBuilder const &body, ir::AstNode const *origin, LocalBinding binding,
                                    tir::Value const *input)
{
    if (input == nullptr || binding.slot == nullptr) {
        return nullptr;
    }
    if (binding.setter != nullptr) {
        auto *argument = ConvertForAssignment(body, input, binding.setter->Params()[0]->TsType());
        tir::ValueBuilder values {body.ctx, origin};
        return values.VirtualCall(binding.setter, binding.ReadStorage(values), {&argument, 1});
    }
    return binding.getter != nullptr
               ? nullptr
               : body.ctx->Allocator()->New<tir::Value>(tir::Value {origin, tir::LocalWrite {binding.slot, input}});
}

static ir::Expression const *UpdateStorage(ir::Expression const *target)
{
    while (target->IsTSNonNullExpression()) {
        target = target->AsTSNonNullExpression()->Expr();
    }
    return target;
}

static tir::Value const *CheckUpdateRead(BodyBuilder const &body, ir::Expression const *expr, tir::Value const *value)
{
    auto *target =
        expr->IsUpdateExpression() ? expr->AsUpdateExpression()->Argument() : expr->AsAssignmentExpression()->Left();
    auto *checker = body.ctx->GetChecker();
    if (!target->IsTSNonNullExpression() || checker->Relation()->IsDisjointFromNullish(value->Type())) {
        return value;
    }
    auto *type =
        checker::CanCompleteNormally(checker, target, target->TsType()) ? target->TsType() : checker->GlobalNeverType();
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {target, tir::NonNull {value, type}});
}

static tir::Value const *BuildLocalWrite(BodyBuilder const &body, ir::Expression const *expr,
                                         ir::Expression const *target, bool discarded)
{
    auto binding = body.Binding(UpdateStorage(target));
    auto *type = target->TsType();
    if (binding.slot == nullptr || type == nullptr ||
        (binding.getter != nullptr && binding.setter == nullptr)) {
        return nullptr;
    }
    auto *assignment = expr->IsAssignmentExpression() ? expr->AsAssignmentExpression() : nullptr;
    tir::ValueBuilder values {body.ctx, target};
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    tir::Value const *previous = nullptr;
    tir::Value const *input;
    bool const plain = assignment != nullptr && assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION;
    bool const widerSlot = !body.ctx->GetChecker()->Relation()->IsIdenticalTo(expr->TsType(), binding.Type());
    if (plain) {
        input = BuildStoredValue(body, assignment->Right(), expr->TsType());
    } else {
        // The operation still uses the checked read width, which may be
        // narrower than the variable's storage type after flow analysis.
        auto *read = body.Operand(target, type);
        if (read == nullptr || expr->TsType() != type) {
            return nullptr;
        }
        // LEGACY: an update through an assertion on a definitely nullish
        // local is diagnosed by the generated assignment. Keep that
        // diagnostic until source checking defines the rejected write.
        if (read->Type()->IsNeverType() && target->IsTSNonNullExpression()) {
            return nullptr;
        }
        if ((binding.setter != nullptr || widerSlot) && ReturnsPrevious(expr, discarded)) {
            previous = values.Read(values.Bind(sequence.code, read));
        }
        input = BuildUpdateValue(body, expr, previous == nullptr ? read : previous);
    }
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    if (discarded) {
        return StoreLocal(body, expr, binding, input);
    }
    if (binding.setter != nullptr || widerSlot) {
        // Assignment yields its converted operand and postfix yields the old
        // operand, independently of the cell's erased return representation.
        auto *saved = previous == nullptr ? values.Read(values.Bind(sequence.code, input)) : input;
        auto *store = StoreLocal(body, expr, binding, saved);
        if (store == nullptr) {
            return nullptr;
        }
        sequence.code.statements.emplace_back(tir::Evaluate {store});
        sequence.result = previous == nullptr ? saved : previous;
        return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
    }
    tir::LocalWrite write {binding.slot, input, ReturnsPrevious(expr, discarded)};
    return allocator->New<tir::Value>(tir::Value {expr, write});
}

static tir::Value const *BindSequenceValue(BodyBuilder const &body, tir::Sequence &sequence, tir::Value const *input)
{
    auto *slot = tir::NewLocal(body.ctx, body.Scope(), input->Type());
    sequence.code.statements.emplace_back(tir::Evaluate {input, slot});
    return tir::ValueBuilder(body.ctx, input->origin).Read(slot);
}

static tir::Value const *BuildLogicalValue(BodyBuilder const &body, ir::BinaryExpression const *expr)
{
    auto *left = body.Operand(expr->Left(), expr->Left()->TsType());
    if (left == nullptr || left->Type()->IsNeverType()) {
        return left;
    }
    auto *right = body.Operand(expr->Right(), expr->Right()->TsType());
    if (right == nullptr) {
        return nullptr;
    }
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    auto *saved = BindSequenceValue(body, sequence, left);
    tir::Condition test {expr->Left(), tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, saved}};
    bool const isAnd = expr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND;
    tir::Conditional result {test, isAnd ? right : saved, isAnd ? saved : right, expr->TsType()};
    sequence.result = allocator->New<tir::Value>(tir::Value {expr, result});
    return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static std::optional<tir::Field> ResolveUnionField(checker::Checker *checker, ir::MemberExpression const *member,
                                                   UnionDispatchArm const &arm, tir::Value const *receiver)
{
    auto const &[facet, operation] = member->GetComponentTypeMemberAccessors()[arm.binding];
    auto *field = std::get_if<varbinder::LocalVariable *>(&operation);
    varbinder::LocalVariable const *slot = field != nullptr ? *field : nullptr;
    auto *type = slot != nullptr ? slot->TsType() : nullptr;
    if (member->IsComputed() && facet->IsTupleType()) {
        auto position = static_cast<size_t>(member->Property()->AsNumberLiteral()->Number().GetLong());
        slot = GetTupleField(checker, facet->AsTupleType(), position);
        type = facet->AsTupleType()->GetTypeAtIndex(position);
    }
    if (slot == nullptr || tir::FieldStorage(slot) == nullptr || checker::Checker::IsVariableStatic(slot)) {
        return std::nullopt;
    }
    // A common receiver can cover several applications of one declaration.
    // The first facet locates the field. Its instantiation cannot refine a
    // value read through the common representation.
    auto *result = arm.receiver == facet ? type : member->TsType();
    return tir::Field {receiver, slot, result};
}

static tir::Value const *BuildUnionReadArm(BodyBuilder const &body, ir::MemberExpression const *member,
                                           UnionDispatchArm const &arm, tir::Value const *object,
                                           tir::Value const *index)
{
    auto *allocator = body.ctx->Allocator();
    auto *checker = body.ctx->GetChecker();
    auto const &[facet, operation] = member->GetComponentTypeMemberAccessors()[arm.binding];
    tir::ValueBuilder values {body.ctx, member};
    auto *receiver = values.Cast(object, arm.receiver);
    if (arm.receiver->IsArrayType()) {
        auto *type = index == nullptr ? checker->GlobalIntType() : tir::ArrayElementType(checker, arm.receiver);
        tir::ArrayAccess read {receiver, arm.receiver, type, tir::ArrayAccess::Length {}};
        if (index != nullptr) {
            auto *width = checker->MaybeUnboxType(index->Type());
            if (!tir::ArrayAccess::IsIndexType(width)) {
                return nullptr;
            }
            read.operation = tir::ArrayAccess::Element {PrimitiveOperand(body, index, width), member->UncheckedType()};
        }
        return allocator->New<tir::Value>(tir::Value {member, read});
    }
    if (auto *match = std::get_if<checker::SignatureMatch const *>(&operation)) {
        auto const &selection = arm.projectedMethod ? *arm.projectedMethod : **match;
        auto *method = selection.applied;
        if (index == nullptr || method->ArgCount() != 1U) {
            return nullptr;
        }
        auto *argument = ConvertForAssignment(body, index, method->Params()[0]->TsType());
        return values.VirtualCall(method, receiver, {&argument, 1});
    }
    if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&operation)) {
        auto *getter = (*accessors)->Getter();
        if (getter == nullptr || getter->IsExtensionAccessor()) {
            return nullptr;
        }
        if (arm.receiver != facet) {
            auto application = checker::BuildApplicationSubstitution(arm.receiver->AsObjectType());
            getter = getter->Function()->Signature()->Substitute(checker->Relation(), &application);
        }
        if (index != nullptr && getter->ArgCount() == 1U) {
            auto *argument = ConvertForAssignment(body, index, getter->Params()[0]->TsType());
            return values.VirtualCall(getter, receiver, {&argument, 1});
        }
        return values.VirtualCall(getter, receiver);
    }
    auto field = ResolveUnionField(checker, member, arm, receiver);
    return field ? allocator->New<tir::Value>(tir::Value {member, *field}) : nullptr;
}

template <class Build>
static tir::Value const *BuildUnionDispatch(BodyBuilder const &body, ir::AstNode const *origin,
                                            checker::Type const *type, std::vector<UnionDispatchArm> const &plan,
                                            tir::Value const *object, tir::Sequence sequence, Build build)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto convert = [&](tir::Value const *input) -> tir::Value const * {
        if (input == nullptr || input->Type()->IsNeverType() ||
            checker->Relation()->IsIdenticalTo(input->Type(), type)) {
            return input;
        }
        // Each alternative has already been checked and contributes to the
        // merged result. A common erased array carrier loses that view.
        return ForwardAs(body.ctx, input, type);
    };
    for (auto it = plan.rbegin(); it != plan.rend(); ++it) {
        auto *branch = convert(build(*it));
        if (branch == nullptr) {
            return nullptr;
        }
        if (sequence.result == nullptr) {
            sequence.result = branch;
            continue;
        }
        auto *boolean = checker->GlobalBooleanType();
        auto *test = allocator->New<tir::Value>(tir::Value {origin, tir::InstanceOf {object, it->test, boolean}});
        tir::Condition guard {origin, tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, test}};
        sequence.result =
            allocator->New<tir::Value>(tir::Value {origin, tir::Conditional {guard, branch, sequence.result, type}});
    }
    return allocator->New<tir::Value>(tir::Value {origin, std::move(sequence)});
}

static tir::Value const *BuildUnionStoreArm(BodyBuilder const &body, ir::Expression const *assignment,
                                            ir::MemberExpression const *member, UnionDispatchArm const &arm,
                                            tir::Value const *object, tir::Value const *input)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto const &[facet, operation] = member->GetComponentTypeMemberAccessors()[arm.binding];
    tir::ValueBuilder values {body.ctx, assignment};
    auto *receiver = values.Cast(object, arm.receiver);
    if (receiver == nullptr) {
        return nullptr;
    }
    tir::Sequence branch {allocator};
    if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&operation)) {
        auto *setter = (*accessors)->Setter();
        if (setter == nullptr || setter->IsExtensionAccessor()) {
            return nullptr;
        }
        if (arm.receiver != facet) {
            auto application = checker::BuildApplicationSubstitution(arm.receiver->AsObjectType());
            setter = setter->Function()->Signature()->Substitute(checker->Relation(), &application);
        }
        auto *store = values.VirtualCall(setter, receiver, {&input, 1});
        if (store == nullptr) {
            return nullptr;
        }
        branch.code.statements.emplace_back(tir::Evaluate {store});
    } else {
        auto field = ResolveUnionField(checker, member, arm, receiver);
        if (!field) {
            return nullptr;
        }
        branch.code.statements.emplace_back(tir::Evaluate {input, *field});
    }
    branch.result = input;
    return allocator->New<tir::Value>(tir::Value {assignment, std::move(branch)});
}

static std::optional<std::vector<UnionDispatchArm>> PlanMemberDispatch(checker::Checker *checker,
                                                                       ir::MemberExpression const *member, bool store)
{
    auto *source = member->Object()->TsType();
    auto plan = PlanUnionDispatch(checker, source, member->GetComponentTypeMemberAccessors(), store);
    if (!plan) {
        auto name = member->IsComputed() ? util::StringView {"index"} : member->Property()->AsIdentifier()->Name();
        checker->LogError(diagnostic::UNRESOLVED_UNION_MEMBER, {name, source}, member->Start());
    }
    return plan;
}

static tir::Value const *BuildUnionStore(BodyBuilder const &body, ir::AssignmentExpression const *assignment,
                                         ir::MemberExpression const *member)
{
    auto *checker = body.ctx->GetChecker();
    auto *source = member->Object();
    auto plan = PlanMemberDispatch(checker, member, true);
    if (!plan) {
        return nullptr;
    }
    auto *object = body.Operand(source, source->TsType());
    if (object == nullptr || object->Type()->IsNeverType()) {
        return object;
    }
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    object = BindSequenceValue(body, sequence, object);
    auto *type = assignment->TsType();
    auto *input = BuildStoredValue(body, assignment->Right(), type);
    if (input == nullptr) {
        return nullptr;
    }
    if (input->Type()->IsNeverType()) {
        sequence.result = input;
        return allocator->New<tir::Value>(tir::Value {assignment, std::move(sequence)});
    }
    // A named property or tuple slot admits one common conversion. Evaluate
    // both source expressions once before selecting the receiver entry.
    input = BindSequenceValue(body, sequence, input);
    return BuildUnionDispatch(body, assignment, type, *plan, object, std::move(sequence), [&](auto const &arm) {
        return BuildUnionStoreArm(body, assignment, member, arm, object, input);
    });
}

static tir::Value const *OpenIterator(BodyBuilder const &body, ir::AstNode const *origin,
                                      checker::IteratorProtocol const &protocol, tir::Value const *input)
{
    tir::ValueBuilder values {body.ctx, origin};
    if (protocol.entries.Empty()) {
        return values.VirtualCall(protocol.open, input);
    }
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    ir::MemberExpression::ComponentTypeMemberAccessors bindings(allocator->Adapter());
    ArenaVector<checker::SignatureMatch> methods(allocator->Adapter());
    methods.reserve(protocol.entries.Size());
    for (auto const &entry : protocol.entries) {
        methods.push_back({entry.open->Function()->Signature(), entry.open});
        bindings.emplace_back(entry.receiver, &methods.back());
    }
    auto plan = PlanUnionDispatch(checker, protocol.receiverView, {bindings.data(), bindings.size()}, false);
    if (!plan) {
        checker->LogError(diagnostic::UNRESOLVED_UNION_MEMBER, {Signatures::ITERATOR_METHOD, protocol.receiverView},
                          origin->Start());
        return nullptr;
    }
    tir::Sequence sequence {allocator};
    input = values.Read(values.Bind(sequence.code, input));
    return BuildUnionDispatch(
        body, origin, protocol.next->Owner(), *plan, input, std::move(sequence), [&](auto const &arm) {
            auto *method = arm.projectedMethod ? arm.projectedMethod->applied : protocol.entries[arm.binding].open;
            return values.VirtualCall(method, values.Cast(input, arm.receiver));
        });
}

static tir::Value const *BuildUnionRead(BodyBuilder const &body, ir::MemberExpression const *member)
{
    if (member->IsOptional()) {
        return nullptr;
    }
    auto *checker = body.ctx->GetChecker();
    auto plan = PlanMemberDispatch(checker, member, false);
    if (!plan) {
        return nullptr;
    }
    auto *object = body.Operand(member->Object(), member->Object()->TsType());
    if (object == nullptr || object->Type()->IsNeverType()) {
        return object;
    }
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    object = BindSequenceValue(body, sequence, object);
    tir::Value const *index = nullptr;
    if (member->IsComputed() && std::any_of(plan->begin(), plan->end(), [&](auto const &arm) {
            return !member->GetComponentTypeMemberAccessors()[arm.binding].first->IsTupleType();
        })) {
        auto *key = member->Property();
        index = body.Operand(key, key->TsType());
        if (key->TsType()->IsNumericEnumType() &&
            std::any_of(plan->begin(), plan->end(), [](auto const &arm) { return arm.receiver->IsArrayType(); })) {
            // A native array consumes the payload. Union index checking
            // requires the same conversion for each nominal indexer here.
            index = ReadEnumValue(body, key->TsType(), index);
        }
        if (index == nullptr) {
            return nullptr;
        }
        if (index->Type()->IsNeverType()) {
            sequence.result = index;
            return allocator->New<tir::Value>(tir::Value {member, std::move(sequence)});
        }
        index = BindSequenceValue(body, sequence, index);
    }
    return BuildUnionDispatch(body, member, member->TsType(), *plan, object, std::move(sequence),
                              [&](auto const &arm) { return BuildUnionReadArm(body, member, arm, object, index); });
}

static tir::Value const *BuildUnionCallArm(BodyBuilder const &body, ir::CallExpression const *call,
                                           ir::MemberExpression const *member, UnionDispatchArm const &arm,
                                           tir::Value const *object, Span<tir::Value const *const> arguments)
{
    auto const &binding = member->GetComponentTypeMemberAccessors()[arm.binding].second;
    auto *match = std::get_if<checker::SignatureMatch const *>(&binding);
    if (match == nullptr) {
        return nullptr;
    }
    auto const &selection = arm.projectedMethod ? *arm.projectedMethod : **match;
    auto *target = tir::ProjectCallTarget(body.ctx, call, checker::BindMethodResult(selection.applied, arm.receiver));
    if (!HasTypedCallLayout(target, arguments.Size()) || target->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        return nullptr;
    }

    auto *allocator = body.ctx->Allocator();
    auto *checker = body.ctx->GetChecker();
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    inputs.reserve(arguments.Size() + 1U);
    auto *receiver = tir::ValueBuilder(body.ctx, call).Cast(object, arm.receiver);
    if (receiver == nullptr) {
        return nullptr;
    }
    inputs.push_back(receiver);
    for (size_t i = 0; i < arguments.Size(); ++i) {
        auto *argument = arguments[i];
        auto *parameter = i < target->ArgCount() ? target->Params()[i]->TsType() : target->RestContainer();
        if (parameter == nullptr) {
            return nullptr;
        }
        auto const conversion = checker->Relation()->CheckAssignment(argument->Type(), parameter);
        if (conversion.result != checker::AssignmentResult::ACCEPTED) {
            return nullptr;
        }
        auto *input = ConvertAssignedValue(body, argument, argument->Type(), conversion.destination);
        if (input == nullptr) {
            return nullptr;
        }
        inputs.push_back(input);
    }

    tir::CallSite site {tir::CallSite::Kind::VIRTUAL, call, target->ReturnType(), target};
    return allocator->New<tir::Value>(tir::Value {call, tir::Call {site, std::move(inputs)}});
}

static tir::Value const *BuildUnionCall(BodyBuilder const &body, ir::CallExpression const *call,
                                        ir::MemberExpression const *member, tir::Operands operands)
{
    auto *signature = call->Signature();
    if (member->IsComputed() || member->IsOptional() || !HasTypedCallLayout(signature, operands.Size())) {
        return nullptr;
    }
    auto *checker = body.ctx->GetChecker();
    auto plan = PlanMemberDispatch(checker, member, false);
    if (!plan) {
        return nullptr;
    }
    auto *object = body.Operand(member->Object(), member->Object()->TsType());
    if (object == nullptr || object->Type()->IsNeverType()) {
        return object;
    }

    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    object = BindSequenceValue(body, sequence, object);
    ArenaVector<tir::Value const *> arguments(allocator->Adapter());
    if (signature->Kind() != nullptr) {
        if (!AddImplicitArguments(body, call, signature, arguments)) {
            return nullptr;
        }
        for (auto &input : arguments) {
            input = BindSequenceValue(body, sequence, input);
        }
    }
    auto const restIndex = arguments.size() + signature->ArgCount();
    auto const fixed = std::min<size_t>(operands.Size(), signature->ArgCount());
    for (size_t i = 0; i < fixed; ++i) {
        auto *argument = operands[i];
        if (argument == nullptr) {
            arguments.push_back(allocator->New<tir::Value>(
                tir::Value {call, tir::Constant {checker->GlobalUndefinedType(), std::monostate {}}}));
            continue;
        }
        if (argument->IsSpreadElement()) {
            return nullptr;
        }
        // Union checking has established a common argument conversion.
        // Apply conversions that must happen while the source argument is
        // evaluated: conditional arms and enum payload extraction.
        auto *parameter = checker::GetCallParameterType(checker, call->Signature(), i, false);
        if (parameter == nullptr) {
            return nullptr;
        }
        auto *type = argument->TsType();
        auto *relation = checker->Relation();
        auto *expected =
            argument->IsConditionalExpression() && !relation->IsAssignableTo(type, parameter) ? parameter : type;
        auto *input = BuildArgument(body, argument, expected);
        if (input == nullptr) {
            return nullptr;
        }
        if (input->Type()->IsNeverType()) {
            sequence.result = input;
            return allocator->New<tir::Value>(tir::Value {call, std::move(sequence)});
        }
        auto *bound = relation->GetConversionBound(type);
        if (bound != nullptr && bound->IsEnumType() && !checker->Relation()->IsSubtypeOf(bound, parameter)) {
            input = ReadEnumValue(body, argument->TsType(), input);
            if (input == nullptr) {
                return nullptr;
            }
        }
        if (input->Type()->IsVoidType()) {
            input = ForwardAs(body.ctx, input, checker->GlobalUndefinedType());
        }
        arguments.push_back(BindSequenceValue(body, sequence, input));
    }
    if (signature->HasRestParameter()) {
        // Union checking has established one applied rest container for
        // every receiver. Pack it once using its ordinary call semantics.
        while (arguments.size() < restIndex) {
            arguments.push_back(allocator->New<tir::Value>(
                tir::Value {call, tir::Constant {checker->GlobalUndefinedType(), std::monostate {}}}));
        }
        auto tail = fixed == operands.Size() ? tir::Operands {} : operands.SubSpan(fixed);
        auto *container = signature->RestContainer();
        auto *rest = container->IsTupleType() ? BuildTuple(body, call, container->AsTupleType(), tail)
                                              : BuildArray(body, call, container, tail);
        if (rest == nullptr) {
            return nullptr;
        }
        if (rest->Type()->IsNeverType()) {
            sequence.result = rest;
            return allocator->New<tir::Value>(tir::Value {call, std::move(sequence)});
        }
        arguments.push_back(BindSequenceValue(body, sequence, rest));
    }
    return BuildUnionDispatch(body, call, call->TsType(), *plan, object, std::move(sequence), [&](auto const &arm) {
        return BuildUnionCallArm(body, call, member, arm, object, {arguments.data(), arguments.size()});
    });
}

static tir::Value const *BuildMemberRead(BodyBuilder const &body, ir::MemberExpression const *member)
{
    if (!member->GetComponentTypeMemberAccessors().empty()) {
        return BuildUnionRead(body, member);
    }
    auto *array = member->ReceiverType();
    auto *property = member->Property();
    if (array != nullptr && array->IsArrayType() &&
        (member->IsComputed() || (property->IsIdentifier() && property->AsIdentifier()->Name() == "length"))) {
        return BuildArrayAccess(body, member, array);
    }
    if (member->Accessors() != nullptr) {
        return BuildAccessor(body, member);
    }
    auto field = BuildField(body, member);
    if (!field) {
        return nullptr;
    }
    auto *origin = member->IsComputed() ? property : static_cast<ir::Expression const *>(member);
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {origin, *field});
}

template <class Store>
static tir::Value const *FinishUpdate(BodyBuilder const &body, ir::Expression const *expr, tir::Sequence sequence,
                                      tir::Value const *read, bool discarded, Store store)
{
    if (read == nullptr) {
        return nullptr;
    }
    auto *old = CheckUpdateRead(body, expr, read);
    auto finish = [&](auto *value) {
        sequence.result = value;
        return body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, std::move(sequence)});
    };
    if (old->Type()->IsNeverType()) {
        return finish(old);
    }
    auto *previous = ReturnsPrevious(expr, discarded) ? BindSequenceValue(body, sequence, old) : nullptr;
    auto *input = BuildUpdateValue(body, expr, previous == nullptr ? old : previous);
    if (input == nullptr) {
        return nullptr;
    }
    if (input->Type()->IsNeverType()) {
        return finish(input);
    }
    if (previous == nullptr) {
        input = BindSequenceValue(body, sequence, input);
    }
    if (!store(sequence.code, input)) {
        return nullptr;
    }
    return finish(previous == nullptr ? input : previous);
}

static tir::Value const *BuildUnionUpdate(BodyBuilder const &body, ir::Expression const *expr,
                                          ir::MemberExpression const *member, bool discarded)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto *source = member->Object();
    auto *object = body.Operand(source, source->TsType());
    if (object == nullptr || object->Type()->IsNeverType()) {
        return object;
    }

    auto bindings = member->GetComponentTypeMemberAccessors();
    // Computed union writes are currently admitted only for tuple slots.
    // Other index operations have no checked setter to dispatch.
    if (member->IsComputed() && std::any_of(bindings.begin(), bindings.end(),
                                            [](auto const &binding) { return !binding.first->IsTupleType(); })) {
        return nullptr;
    }
    for (auto const &[receiver, operation] : bindings) {
        (void)receiver;
        if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&operation)) {
            auto *getter = (*accessors)->Getter();
            auto *setter = (*accessors)->Setter();
            if (getter == nullptr || setter == nullptr ||
                !checker->Relation()->IsIdenticalTo(getter->ReturnType(), setter->Params().back()->TsType())) {
                return nullptr;
            }
        }
    }

    auto loads = PlanMemberDispatch(checker, member, false);
    auto stores = PlanMemberDispatch(checker, member, true);
    if (!loads || !stores) {
        return nullptr;
    }
    tir::Sequence sequence {allocator};
    object = BindSequenceValue(body, sequence, object);
    auto *left =
        BuildUnionDispatch(body, member, member->TsType(), *loads, object, tir::Sequence {allocator},
                           [&](auto const &arm) { return BuildUnionReadArm(body, member, arm, object, nullptr); });
    return FinishUpdate(body, expr, std::move(sequence), left, discarded, [&](tir::Block &code, auto *input) {
        auto *store = BuildUnionDispatch(
            body, expr, expr->TsType(), *stores, object, tir::Sequence {allocator},
            [&](auto const &arm) { return BuildUnionStoreArm(body, expr, member, arm, object, input); });
        if (store == nullptr) {
            return false;
        }
        code.statements.emplace_back(tir::Evaluate {store});
        return true;
    });
}

static tir::Value const *BuildArrayUpdate(BodyBuilder const &body, ir::Expression const *expr,
                                          ir::MemberExpression const *member, bool discarded)
{
    if (!IsWritableArrayElement(member)) {
        return nullptr;
    }
    auto *element = BuildArrayAccess(body, member, member->ReceiverType());
    if (element == nullptr) {
        return nullptr;
    }
    auto read = std::get<tir::ArrayAccess>(element->operation);
    auto &index = std::get<tir::ArrayAccess::Element>(read.operation).index;
    if (read.receiver->Type()->IsNeverType()) {
        return read.receiver;
    }

    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    // An update uses one address. Reading it can throw before the right
    // operand is evaluated, even if the update result is discarded.
    read.receiver = BindSequenceValue(body, sequence, read.receiver);
    if (index->Type()->IsNeverType()) {
        sequence.result = index;
        return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
    }
    index = BindSequenceValue(body, sequence, index);
    auto *old = allocator->New<tir::Value>(tir::Value {member, read});
    return FinishUpdate(body, expr, std::move(sequence), old, discarded, [&](tir::Block &code, auto *value) {
        tir::ArrayAccess store {read.receiver, read.arrayType, expr->TsType(), tir::ArrayAccess::Store {index, value}};
        code.statements.emplace_back(tir::Evaluate {allocator->New<tir::Value>(tir::Value {expr, store})});
        return true;
    });
}

static tir::Value const *BuildFieldWrite(BodyBuilder const &body, ir::Expression const *expr, tir::Field field,
                                         tir::Value const *input, bool discarded)
{
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    if (field.receiver != nullptr) {
        if (field.receiver->Type()->IsNeverType()) {
            return field.receiver;
        }
        field.receiver = BindSequenceValue(body, sequence, field.receiver);
    }
    if (input == nullptr) {
        auto *read = allocator->New<tir::Value>(tir::Value {expr, field});
        return FinishUpdate(body, expr, std::move(sequence), read, discarded, [&](tir::Block &code, auto *value) {
            code.statements.emplace_back(tir::Evaluate {value, field});
            return true;
        });
    }
    auto *stored = BindSequenceValue(body, sequence, input);
    sequence.code.statements.emplace_back(tir::Evaluate {stored, field});
    sequence.result = stored;
    return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static tir::Value const *BuildAccessorUpdate(BodyBuilder const &body, ir::Expression const *expr,
                                             ir::Expression const *access, checker::AccessorResolution const &accessors,
                                             bool discarded)
{
    auto *getter = accessors.Getter();
    auto *setter = accessors.Setter();
    if (!CanBuildAccessor(access, getter) || !CanBuildAccessor(access, setter)) {
        return nullptr;
    }
    tir::AccessorCall read(access, getter);
    auto source = read.View();
    auto *type = expr->TsType();
    auto write = tir::AccessorCall::SetterSite(access, expr, setter, nullptr);
    auto *checker = body.ctx->GetChecker();
    auto *relation = checker->Relation();
    auto *width = checker->MaybeUnboxType(type);
    auto *storeType = write.ParameterAt(write.ParameterCount() - 1U).type;
    auto *storeWidth = checker->MaybeUnboxType(storeType);
    if (!relation->IsIdenticalTo(getter->ReturnType(), type) && relation->IsDisjointFromNullish(getter->ReturnType())) {
        return nullptr;
    }

    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    auto cast = [&](tir::Value const *inputValue, checker::Type const *targetType) {
        return allocator->New<tir::Value>(tir::Value {expr, tir::Cast {inputValue, targetType}});
    };
    tir::Value const *receiver = nullptr;
    tir::Value const *key = nullptr;
    if (access->IsMemberExpression()) {
        auto *member = access->AsMemberExpression();
        if (source.site.HasReceiver() || write.HasReceiver() || getter->IsExtensionAccessor() ||
            setter->IsExtensionAccessor()) {
            receiver = body.Operand(member->Object(), member->Object()->TsType());
            if (receiver == nullptr || receiver->Type()->IsNeverType()) {
                return receiver;
            }
            receiver = BindSequenceValue(body, sequence, receiver);
        }
        if (member->IsComputed()) {
            key = body.Operand(member->Property(), member->Property()->TsType());
            if (key == nullptr) {
                return nullptr;
            }
            if (key->Type()->IsNeverType()) {
                sequence.result = key;
                return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
            }
            key = BindSequenceValue(body, sequence, key);
        }
    }
    auto prefix = [&](tir::CallSite const &site) -> std::optional<ArenaVector<tir::Value const *>> {
        ArenaVector<tir::Value const *> values(allocator->Adapter());
        size_t parameter = 0;
        if (site.HasReceiver()) {
            values.push_back(receiver);
        } else if (site.target->IsExtensionAccessor()) {
            auto *value = ConvertForAssignment(body, receiver, site.ParameterAt(parameter++).type);
            if (value == nullptr) {
                return std::nullopt;
            }
            values.push_back(value);
        }
        if (key != nullptr) {
            auto *value = ConvertForAssignment(body, key, site.ParameterAt(parameter).type);
            if (value == nullptr) {
                return std::nullopt;
            }
            values.push_back(value);
        }
        return values;
    };
    auto inputs = prefix(source.site);
    auto outputs = prefix(write);
    if (!inputs || !outputs) {
        return nullptr;
    }
    auto *left = CheckUpdateRead(
        body, expr, allocator->New<tir::Value>(tir::Value {access, tir::Call {source.site, std::move(*inputs)}}));
    if (left->Type()->IsNeverType()) {
        sequence.result = left;
        return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
    }
    if (!relation->IsIdenticalTo(left->Type(), type)) {
        return nullptr;
    }
    auto *previous = ReturnsPrevious(expr, discarded) ? BindSequenceValue(body, sequence, left) : nullptr;
    auto *computed = BuildUpdateValue(body, expr, previous != nullptr ? previous : left);
    if (computed == nullptr) {
        return nullptr;
    }
    if (!discarded && expr->IsUpdateExpression() && previous == nullptr) {
        computed = BindSequenceValue(body, sequence, computed);
    }
    auto *argument = width != storeWidth && storeWidth->HasTypeFlag(checker::TypeFlag::NUMERIC)
                         ? cast(computed, storeWidth)
                         : ConvertForAssignment(body, computed, storeType);
    if (argument == nullptr) {
        return nullptr;
    }
    if (!discarded && expr->IsAssignmentExpression() && width == storeWidth) {
        // The result is the actual argument, including any boxing for an
        // erased setter declaration.
        write.assignmentType = type;
    } else if (!discarded && expr->IsAssignmentExpression()) {
        argument = BindSequenceValue(body, sequence, argument);
    }
    outputs->push_back(argument);
    auto *store = allocator->New<tir::Value>(tir::Value {expr, tir::Call {write, std::move(*outputs)}});
    if (discarded) {
        sequence.result = store;
    } else if (write.assignmentType != nullptr) {
        sequence.result = cast(store, type);
    } else {
        sequence.code.statements.emplace_back(tir::Evaluate {store});
        if (previous != nullptr) {
            sequence.result = previous;
        } else if (expr->IsUpdateExpression()) {
            sequence.result = computed;
        } else {
            // Asymmetric setters return their converted argument at the
            // checked expression width, including any loss of precision.
            sequence.result = cast(argument, width);
        }
    }
    return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static tir::Value const *BuildSequence(BodyBuilder const &body, ir::BlockExpression const *expr)
{
    auto const &statements = expr->Statements();
    if (statements.empty() || !statements.back()->IsExpressionStatement()) {
        return nullptr;
    }
    auto *scope = body.adaptation == nullptr ? expr->Scope() : nullptr;
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator, scope};
    // The block owns its jumps and locals, including temporaries introduced
    // by the remaining syntax lowering for compound assignments.
    BodyBuilder builder {body.ctx, body.function, body.root, body.calls, nullptr, body.adaptation};
    for (size_t i = 0; i + 1 < statements.size(); ++i) {
        if (!builder.Statement(sequence.code, statements[i])) {
            return nullptr;
        }
    }
    if (!sequence.code.FallsThrough()) {
        sequence.result =
            allocator->New<tir::Value>(tir::Value {expr, tir::Trap {body.ctx->GetChecker()->GlobalNeverType()}});
    } else {
        sequence.result = builder.Operand(statements.back()->AsExpressionStatement()->GetExpression(), expr->TsType());
    }
    return sequence.result == nullptr ? nullptr : allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static tir::Value const *BuildSequence(BodyBuilder const &body, ir::SequenceExpression const *expr)
{
    auto const &operands = expr->Sequence();
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    for (size_t i = 0; i + 1U < operands.size(); ++i) {
        auto *operand = body.Operand(operands[i], operands[i]->TsType(), true);
        if (operand == nullptr) {
            return nullptr;
        }
        if (operand->Type()->IsNeverType()) {
            sequence.result = operand;
            return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
        }
        sequence.code.statements.emplace_back(tir::Evaluate {operand});
    }
    sequence.result = body.Operand(operands.back(), expr->TsType());
    return sequence.result == nullptr ? nullptr : allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static tir::Value const *BuildAssertion(BodyBuilder const &body, ir::TSAsExpression const *expr)
{
    auto *source = expr->Expr();
    auto *type = expr->TsType();
    if (source->TsType() == nullptr) {
        return nullptr;
    }
    // Contextualized literals already have their checked type. An erased
    // carrier must prove membership in the target wrapper before unboxing.
    auto *checker = body.ctx->GetChecker();
    auto *from = checker->MaybeUnboxType(source->TsType());
    auto *to = checker->MaybeUnboxType(type);
    auto *input = body.Operand(source, source->TsType());
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    if (from->IsPrimitiveType() && to->IsPrimitiveType() && !from->IsVoidType() && !to->IsVoidType() &&
        from->IsBooleanType() == to->IsBooleanType()) {
        // Source checking has rejected numeric as conversions. Identical
        // scalar assertions, including contextualized literals, need no cast.
        return checker->Relation()->IsIdenticalTo(from, to) ? input : nullptr;
    }
    type = checker->MaybeBoxType(type);
    if (!type->IsReferenceType()) {
        return nullptr;
    }
    return body.ctx->Allocator()->New<tir::Value>(
        tir::Value {expr, tir::Cast {input, type, tir::Cast::Mode::SOURCE_ASSERTION}});
}

static tir::Value const *BuildUnary(BodyBuilder const &body, ir::UnaryExpression const *expr)
{
    auto *checker = body.ctx->GetChecker();
    auto *source = expr->Argument();
    auto *type = checker->MaybeUnboxType(expr->TsType());
    auto op = expr->OperatorType();
    auto *input = type->IsBigIntType() ? body.Operand(source, source->TsType()) : BuildScalarOperand(body, source);
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    if (!tir::Unary::Supports(op, type) || (type->IsBigIntType() && !input->Type()->IsBigIntType())) {
        return nullptr;
    }
    return body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::Unary {op, input, type}});
}

static tir::Value const *ConvertAssignedValue(BodyBuilder const &body, tir::Value const *value,
                                              checker::Type const *source, checker::Type const *destination)
{
    if (value == nullptr || value->Type()->IsNeverType() || destination == nullptr) {
        return value;
    }
    auto *checker = body.ctx->GetChecker();
    auto *relation = checker->Relation();
    auto *bound = relation->GetConversionBound(source);
    if (bound != nullptr && bound->IsEnumType()) {
        value = ReadEnumValue(body, source, value);
        if (value == nullptr || value->Type()->IsNeverType()) {
            return value;
        }
    }
    if (relation->IsSubtypeOf(checker->MaybeBoxType(value->Type()), destination)) {
        return value;
    }
    auto *from = checker->MaybeUnboxInRelation(value->Type());
    auto *to = checker->MaybeUnboxType(destination);
    if (from == nullptr || !from->IsPrimitiveType() || !to->IsPrimitiveType()) {
        return nullptr;
    }
    // Unbox at the input width before widening. The selected constituent
    // supplies that width even when the storage type is a reference union.
    return PrimitiveOperand(body, PrimitiveOperand(body, value, from), to);
}

template <class Store>
static bool Destructure(BodyBuilder const &body, ir::Destructuring const *pattern, tir::Value const *input, Store store)
{
    auto *checker = body.ctx->GetChecker();
    auto *allocator = body.ctx->Allocator();
    auto *type = input->Type();
    auto *tuple = type->IsTupleType() ? type->AsTupleType() : nullptr;
    auto *indexer = type->IsResizableArrayType() || type->IsReadonlyArrayType()
                        ? FindInstanceMethod(checker, const_cast<checker::Type *>(type)->AsObjectType(),
                                             Signatures::GET_INDEX_METHOD, 1)
                        : nullptr;
    auto const &targets = pattern->Elements();
    for (size_t i = 0; i < targets.size(); ++i) {
        auto *target = targets[i];
        if (target->IsOmittedExpression()) {
            continue;
        }
        tir::ValueBuilder values {body.ctx, target};
        tir::Value const *element = nullptr;
        if (tuple != nullptr) {
            tir::Field field {input, GetTupleField(checker, tuple, i), tuple->GetTypeAtIndex(i)};
            element = allocator->New<tir::Value>(tir::Value {target, field});
        } else if (indexer != nullptr) {
            auto *index = values.Int32(static_cast<int32_t>(i));
            element = values.VirtualCall(indexer, input, {&index, 1});
        } else {
            element = values.Element(input, values.Int32(static_cast<int32_t>(i)));
        }
        if (element == nullptr || !store(target, element)) {
            return false;
        }
    }
    return true;
}

static tir::Value const *StoreAccessorValue(BodyBuilder const &body, ir::Expression const *target,
                                            checker::Signature const *setter, tir::Value const *element)
{
    if (!CanBuildAccessor(target, setter)) {
        return nullptr;
    }
    auto site = tir::AccessorCall::SetterSite(target, target, setter, nullptr);
    auto *allocator = body.ctx->Allocator();
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    if (target->IsMemberExpression()) {
        auto *member = target->AsMemberExpression();
        if (site.HasReceiver()) {
            inputs.push_back(body.Operand(member->Object(), GetMemberReceiverType(member)));
        } else if (setter->IsExtensionAccessor()) {
            inputs.push_back(body.Operand(member->Object(), site.ParameterAt(0).type));
        }
        if (member->IsComputed()) {
            inputs.push_back(body.Operand(member->Property(), site.ParameterAt(0).type));
        }
    }
    auto *stored = ConvertForAssignment(body, element, site.ParameterAt(site.ParameterCount() - 1U).type);
    inputs.push_back(CopyAssignmentInput(body.ctx, stored));
    if (inputs.size() != site.ParameterCount() + site.HasReceiver() ||
        std::any_of(inputs.begin(), inputs.end(), [](auto *input) { return input == nullptr; })) {
        return nullptr;
    }
    return allocator->New<tir::Value>(tir::Value {target, tir::Call {site, std::move(inputs)}});
}

static bool StoreValue(BodyBuilder const &body, tir::Block &block, ir::Expression const *target,
                       checker::Type const *type, tir::Value const *element)
{
    if (auto *accessors = Accessors(target)) {
        auto *call = StoreAccessorValue(body, target, accessors->Setter(), element);
        if (call == nullptr) {
            return false;
        }
        block.statements.emplace_back(tir::Evaluate {call});
        return true;
    }
    auto *stored = CopyAssignmentInput(body.ctx, ConvertForAssignment(body, element, type));
    if (stored == nullptr) {
        return false;
    }
    if (auto field = BuildWriteField(body, target)) {
        block.statements.emplace_back(tir::Evaluate {stored, *field});
        return true;
    }
    if (target->IsMemberExpression() && IsWritableArrayElement(target->AsMemberExpression())) {
        auto *write = BuildArrayStore(body, target->AsMemberExpression(), target, type, stored);
        if (write == nullptr) {
            return false;
        }
        block.statements.emplace_back(tir::Evaluate {write});
        return true;
    }
    auto *write = StoreLocal(body, target, body.Binding(target), stored);
    if (write == nullptr) {
        return false;
    }
    block.statements.emplace_back(tir::Evaluate {write});
    return true;
}

static tir::Value const *BuildDestructuringAssignment(BodyBuilder const &body, ir::AssignmentExpression const *expr)
{
    auto *source = expr->Right();
    auto *input = body.Operand(source, source->TsType());
    if (input == nullptr || input->Type()->IsNeverType()) {
        return input;
    }
    auto *allocator = body.ctx->Allocator();
    tir::Sequence sequence {allocator};
    // Keep the receiver of every subsequent read even when the first target
    // assigns to the original variable. Each read still follows its target's
    // address evaluation and any preceding stores.
    auto *saved = BindSequenceValue(body, sequence, ForwardAs(body.ctx, input, source->TsType()));
    if (!Destructure(body, expr->Left()->AsDestructuring(), saved, [&](auto *target, auto *element) {
            return StoreValue(body, sequence.code, target, target->TsType(), element);
        })) {
        return nullptr;
    }
    sequence.result = saved;
    return allocator->New<tir::Value>(tir::Value {expr, std::move(sequence)});
}

static tir::Value const *QueueMethodReference(BodyBuilder const &body, ir::Expression const *expr,
                                              ir::MethodDefinition *target, checker::Type const *expected)
{
    auto *type = expr->TsType()->AsArrowType();
    auto *checker = body.ctx->GetChecker();
    if (!checker->Relation()->IsSubtypeOf(type, expected)) {
        return nullptr;
    }
    tir::Value const *receiver = nullptr;
    if (!target->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        auto *source = expr->IsGenericInstantiatedNode() ? expr->AsGenericInstantiatedNode()->GetExpression() : expr;
        if (!source->IsMemberExpression()) {
            return nullptr;
        }
        auto *member = source->AsMemberExpression();
        receiver = body.Operand(member->Object(), GetMemberReceiverType(member));
        if (receiver == nullptr || receiver->Type()->IsNeverType()) {
            return receiver;
        }
    }
    auto *value = body.ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::ClosureAllocation {type}});
    body.calls->closures.emplace_back(
        DeferredMethodReference {body.function->Scope()->DeclaringProgram(), value, target, receiver});
    return value;
}

tir::Value const *BodyBuilder::Operand(ir::Expression const *expr, checker::Type const *expected, bool discarded) const
{
    if (expr == nullptr || expr->TsType() == nullptr) {
        return nullptr;
    }
    auto *relation = ctx->GetChecker()->Relation();
    if (calls != nullptr && expr->TsType()->IsArrowType()) {
        if (auto *reference = ReferencedMethod(expr)) {
            return QueueMethodReference(*this, expr, reference, expected);
        }
    }
    if (!relation->IsSubtypeOf(expr->TsType(), expected)) {
        if (!checker::CanCompleteNormally(ctx->GetChecker(), expr, expr->TsType())) {
            return Operand(expr, expr->TsType(), discarded);
        }
        auto const conversion = relation->CheckAssignment(expr->TsType(), expected);
        if (conversion.result != checker::AssignmentResult::ACCEPTED) {
            // The checker can admit a conditional by checking its value arms
            // against the destination. Convert before the arms merge.
            return expr->IsConditionalExpression() && conversion.result == checker::AssignmentResult::REJECTED
                       ? BuildConditional(*this, expr->AsConditionalExpression(), expected)
                       : nullptr;
        }
        auto *input = Operand(expr, expr->TsType(), discarded);
        return ConvertAssignedValue(*this, input, expr->TsType(), conversion.destination);
    }
    if (expr->IsAssignmentExpression() || expr->IsUpdateExpression()) {
        auto *assignment = expr->IsAssignmentExpression() ? expr->AsAssignmentExpression() : nullptr;
        auto *target = assignment != nullptr ? assignment->Left() : expr->AsUpdateExpression()->Argument();
        if (assignment != nullptr && assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
            if (target->IsDestructuring()) {
                return BuildDestructuringAssignment(*this, assignment);
            }
            if (target->IsMemberExpression() &&
                !target->AsMemberExpression()->GetComponentTypeMemberAccessors().empty()) {
                return BuildUnionStore(*this, assignment, target->AsMemberExpression());
            }
            if (Accessors(target) != nullptr) {
                return BuildAccessor(*this, target, assignment, discarded);
            }
            if (target->IsMemberExpression()) {
                auto *receiver = target->AsMemberExpression()->ReceiverType();
                if (receiver != nullptr && receiver->IsArrayType()) {
                    auto *type = assignment->TsType();
                    return BuildArrayStore(*this, target->AsMemberExpression(), assignment, type,
                                           BuildStoredValue(*this, assignment->Right(), type));
                }
            }
            if (auto store = BuildFieldStore(*this, assignment)) {
                return BuildFieldWrite(*this, expr, std::get<tir::Field>(store->destination), store->value, discarded);
            }
        } else {
            auto *storage = UpdateStorage(target);
            if (storage->IsMemberExpression() &&
                !storage->AsMemberExpression()->GetComponentTypeMemberAccessors().empty()) {
                return BuildUnionUpdate(*this, expr, storage->AsMemberExpression(), discarded);
            }
            if (auto *accessors = Accessors(storage)) {
                return BuildAccessorUpdate(*this, expr, storage, *accessors, discarded);
            }
            if (storage->IsMemberExpression() && IsWritableArrayElement(storage->AsMemberExpression())) {
                return BuildArrayUpdate(*this, expr, storage->AsMemberExpression(), discarded);
            }
            if (auto field = BuildWriteField(*this, storage)) {
                if (!relation->IsIdenticalTo(target->TsType(), expr->TsType())) {
                    return nullptr;
                }
                return BuildFieldWrite(*this, expr, *field, nullptr, discarded);
            }
        }
        return BuildLocalWrite(*this, expr, target, discarded);
    }
    if (expr->IsArrayExpression()) {
        auto elements = tir::Operands(expr->AsArrayExpression()->Elements());
        auto *type = expr->TsType();
        if (type->IsTupleType()) {
            return BuildTuple(*this, expr, type->AsTupleType(), elements);
        }
        return BuildArray(*this, expr, type, elements);
    }
    if (expr->IsLiteral()) {
        return BuildLiteral(ctx, expr);
    }
    if (expr->IsArrowFunctionExpression() && calls != nullptr) {
        auto inputs = adaptation == nullptr ? Span<varbinder::LocalVariable *const> {} : adaptation->leading;
        auto *receiver =
            function->IsArrow() && adaptation != nullptr ? adaptation->receiver : LexicalReceiver(function);
        return calls->BuildClosure(ctx, expr->AsArrowFunctionExpression(), Bindings(), inputs, function, receiver);
    }
    if (expr->IsCallExpression()) {
        auto *value = BuildCall(*this, expr->AsCallExpression());
        auto *checker = ctx->GetChecker();
        if (value == nullptr || value->Type()->IsNeverType() ||
            checker::CanCompleteNormally(checker, expr, expr->TsType())) {
            return value;
        }
        // An applied result may be empty even when the declaration returns a
        // type parameter. End execution if that entry unexpectedly returns.
        return TrapAfter(ctx, value);
    }
    if (expr->IsNewClassInstanceExpression()) {
        return BuildConstruction(*this, expr->AsNewClassInstanceExpression());
    }
    if (expr->IsObjectExpression()) {
        return BuildObjectInitialization(*this, expr->AsObjectExpression());
    }
    if (expr->IsMemberExpression()) {
        return BuildMemberRead(*this, expr->AsMemberExpression());
    }
    // A bound super method captures this. Its invoke entry is responsible
    // for direct dispatch to the selected base method.
    if (expr->IsThisExpression() || expr->IsSuperExpression()) {
        return Receiver(expr);
    }
    if (expr->IsIntrinsicNode()) {
        auto const *node = expr->AsIntrinsicNode();
        auto const *intrinsic = ir::IntrinsicInfo::For(node);
        return intrinsic->Lower(ctx, node, [this](auto *input, auto *type) { return Operand(input, type); });
    }
    if (expr->IsSequenceExpression()) {
        return BuildSequence(*this, expr->AsSequenceExpression());
    }
    if (expr->IsBlockExpression()) {
        return BuildSequence(*this, expr->AsBlockExpression());
    }
    if (expr->IsTSAsExpression()) {
        return BuildAssertion(*this, expr->AsTSAsExpression());
    }
    if (expr->IsTSNonNullExpression()) {
        auto *source = expr->AsTSNonNullExpression()->Expr();
        auto *input = Operand(source, source->TsType());
        if (input == nullptr || relation->IsDisjointFromNullish(source->TsType())) {
            return input;
        }
        // The checker may recover a member lookup type after an assertion
        // that always throws. There is no value on that path.
        auto *checker = ctx->GetChecker();
        auto *result =
            checker::CanCompleteNormally(checker, expr, expr->TsType()) ? expr->TsType() : checker->GlobalNeverType();
        return ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::NonNull {input, result}});
    }
    if (expr->IsTemplateLiteral() || (expr->IsBinaryExpression() && tir::IsStringAddition(expr->AsBinaryExpression()))) {
        return BuildStringConcat(*this, expr);
    }
    if (expr->IsConditionalExpression()) {
        return BuildConditional(*this, expr->AsConditionalExpression());
    }
    if (expr->IsChainExpression()) {
        // The pre-check normalizer supplies the saved receiver and nullish
        // branch. The marker still distinguishes the checked selector.
        return Operand(expr->AsChainExpression()->GetExpression(), expected, discarded);
    }
    if (expr->IsUnaryExpression()) {
        return IsLogicalNot(expr) ? BuildBoolean(*this, expr) : BuildUnary(*this, expr->AsUnaryExpression());
    }
    if (expr->IsAwaitExpression()) {
        if (!function->IsDeclaredAsync()) {
            return nullptr;
        }
        auto *arg = expr->AsAwaitExpression()->Argument();
        auto *input = Operand(arg, arg->TsType());
        if (input == nullptr || input->Type()->IsNeverType()) {
            return input;
        }
        return ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::Await {input, expr->TsType()}});
    }
    if (expr->IsTypeofExpression()) {
        auto *arg = expr->AsTypeofExpression()->Argument();
        auto *input = Operand(arg, arg->TsType());
        if (input == nullptr || input->Type()->IsNeverType()) {
            return input;
        }
        return ctx->Allocator()->New<tir::Value>(tir::Value {expr, tir::TypeOf {input, expr->TsType()}});
    }
    if (expr->IsBinaryExpression()) {
        auto *binary = expr->AsBinaryExpression();
        if (binary->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) {
            auto *arg = binary->Left();
            auto *input = Operand(arg, arg->TsType());
            if (input == nullptr || input->Type()->IsNeverType()) {
                return input;
            }
            return ctx->Allocator()->New<tir::Value>(
                tir::Value {expr, tir::InstanceOf {input, binary->Right()->TsType(), expr->TsType()}});
        }
        if (binary->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
            return BuildCoalesce(*this, binary);
        }
        if (binary->IsEquality() || binary->IsOrderedComparison()) {
            return BuildBoolean(*this, binary);
        }
        if (binary->IsLogicalExtended()) {
            return ctx->GetChecker()->MaybeUnboxType(expr->TsType())->IsBooleanType()
                       ? BuildBoolean(*this, binary)
                       : BuildLogicalValue(*this, binary);
        }
        return BuildArithmetic(*this, binary);
    }
    if (!expr->IsIdentifier()) {
        return nullptr;
    }
    auto *variable = expr->Variable();
    if (variable != nullptr && checker::Checker::IsVariableStatic(variable)) {
        if (expr->AsIdentifier()->Accessors() != nullptr) {
            return BuildAccessor(*this, expr);
        }
        auto field = BuildStaticField(relation, variable, expr->TsType());
        return field ? ctx->Allocator()->New<tir::Value>(tir::Value {expr, *field}) : nullptr;
    }
    auto binding = Binding(expr);
    if (binding.slot == nullptr || !relation->IsSubtypeOf(expr->TsType(), binding.Type())) {
        return nullptr;
    }
    tir::ValueBuilder values {ctx, expr};
    if (binding.getter == nullptr) {
        return values.Read(binding.slot, expr->TsType() == binding.Type() ? nullptr : expr->TsType());
    }
    auto *value = binding.Read(values);
    // The getter exposes the declared type. Keep a narrower checked use
    // local to this read, including the guard on an erased callback.
    return relation->IsIdenticalTo(expr->TsType(), binding.Type()) ? value : values.Cast(value, expr->TsType());
}

static bool DeclareLocal(BodyBuilder const &body, ArenaVector<tir::Statement> &steps, varbinder::Scope *scope,
                         varbinder::LocalVariable *binding, ir::AstNode const *origin, tir::Value const *input);

// An unbraced arm does not introduce a scope. Reserve its bindings in
// the enclosing block even if a constant condition discards that arm.
static bool DeclareBranchLocals(BodyBuilder const &body, tir::Block &block, ir::Statement *arm)
{
    if (arm == nullptr) {
        return true;
    }
    if (arm->IsIfStatement()) {
        auto *branch = arm->AsIfStatement();
        return DeclareBranchLocals(body, block, branch->Consequent()) &&
               DeclareBranchLocals(body, block, branch->Alternate());
    }
    if (!arm->IsVariableDeclaration()) {
        return true;
    }
    auto declare = [&](auto *id) {
        if (id->IsOmittedExpression()) {
            return true;
        }
        auto *slot = id->Variable()->AsLocalVariable();
        return DeclareLocal(body, block.statements, block.scope, slot, id, nullptr);
    };
    for (auto *decl : arm->AsVariableDeclaration()->Declarators()) {
        auto *id = decl->Id();
        if (id->IsDestructuring()) {
            auto const &elements = id->AsDestructuring()->Elements();
            if (!std::all_of(elements.begin(), elements.end(), declare)) {
                return false;
            }
        } else if (!declare(id)) {
            return false;
        }
    }
    return true;
}

bool BodyBuilder::Branch(tir::Block &block, ir::IfStatement *statement) const
{
    if (!statement->Parent()->IsIfStatement() && !DeclareBranchLocals(*this, block, statement)) {
        return false;
    }
    auto *test = statement->Test();
    auto *allocator = ctx->Allocator();
    auto const known = test->IsBigIntLiteral() ? std::nullopt : checker::GetLiteralTruthiness(test);
    if (known) {
        auto *arm = *known ? statement->Consequent() : statement->Alternate();
        if (arm == nullptr) {
            return true;
        }
        auto *selected = allocator->New<tir::Block>(NewBlock(block.scope));
        if (!FillBlock(*selected, arm)) {
            return false;
        }
        block.statements.emplace_back(selected);
        return true;
    }
    auto condition = BuildCondition(*this, test);
    if (!condition) {
        return false;
    }
    auto consequent = NewBlock(block.scope);
    auto alternate = NewBlock(block.scope);
    if (!condition->NeverCompletes() &&
        (!FillBlock(consequent, statement->Consequent()) ||
         (statement->Alternate() != nullptr && !FillBlock(alternate, statement->Alternate())))) {
        return false;
    }
    block.statements.emplace_back(
        allocator->New<tir::If>(tir::If {*condition, std::move(consequent), std::move(alternate)}));
    return true;
}

bool BodyBuilder::Loop(tir::Block &block, ir::LoopStatement *source, ir::Expression *test, ir::Statement *body,
                       tir::Loop::Test position, ir::Expression *update) const
{
    std::optional<tir::Condition> condition;
    if (test != nullptr && !(test->IsBooleanLiteral() && test->AsBooleanLiteral()->Value())) {
        condition = BuildCondition(*this, test);
        if (!condition) {
            return false;
        }
    }
    bool const enters = position == tir::Loop::Test::AFTER_BODY || !condition || !condition->NeverCompletes();
    auto *step = enters && update != nullptr ? Operand(update, update->TsType(), true) : nullptr;
    if (enters && update != nullptr && step == nullptr) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    auto *loop = allocator->New<tir::Loop>(tir::Loop {source, position, condition, NewBlock(source->Scope()), step});
    JumpScope scope {source, targets, loop->hasBreak};
    if (enters && !BodyBuilder {ctx, function, root, calls, &scope, adaptation}.FillBlock(loop->body, body)) {
        return false;
    }
    block.statements.emplace_back(loop);
    return true;
}

bool BodyBuilder::For(tir::Block &block, ir::ForUpdateStatement *statement) const
{
    auto *decls = statement->Scope()->DeclScope();
    if (decls->NeedLexEnv()) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    auto *region = allocator->New<tir::Block>(NewBlock(decls->InitScope()));
    auto *init = statement->Init();
    if (init != nullptr && init->IsVariableDeclaration()) {
        if (!Statement(*region, init->AsVariableDeclaration())) {
            return false;
        }
    } else if (init != nullptr) {
        auto *expr = init->AsExpression();
        auto *value = Operand(expr, expr->TsType());
        if (value == nullptr) {
            return false;
        }
        region->statements.emplace_back(tir::Evaluate {value});
    }
    if (!Loop(*region, statement, statement->Test(), statement->Body(), tir::Loop::Test::BEFORE_BODY,
              statement->Update())) {
        return false;
    }
    block.statements.emplace_back(region);
    return true;
}

static varbinder::LocalVariable *DeclareStorage(BodyBuilder const &body, varbinder::Scope *scope,
                                                varbinder::LocalVariable *source);
bool BodyBuilder::ForOf(tir::Block &block, ir::ForOfStatement *statement) const
{
    auto *checker = ctx->GetChecker();
    auto *source = statement->Right();
    auto *bound = checker->GetMemberLookupType(source->TsType());
    auto *protocol = statement->Iterator();
    auto *decls = statement->Scope()->DeclScope();
    if (decls->NeedLexEnv() || (!bound->IsArrayType() && !bound->IsUnionType() && protocol == nullptr)) {
        return false;
    }
    auto *input = Operand(source, bound);
    if (input == nullptr || input->Type()->IsNeverType()) {
        return false;
    }
    auto *lhs = statement->Left();
    bool const declares = lhs->IsVariableDeclaration();
    if (declares) {
        lhs = lhs->AsVariableDeclaration()->Declarators().front()->Id();
    }
    if (!lhs->IsIdentifier()) {
        return false;
    }
    auto *variable = lhs->Variable();
    if (variable == nullptr || !variable->IsLocalVariable() || (declares && variable->LexicalBound())) {
        return false;
    }

    auto *allocator = ctx->Allocator();
    auto *region = allocator->New<tir::Block>(NewBlock(decls));
    auto iteration = NewBlock(declares ? variable->GetScope() : statement->Scope());
    tir::Loop loop {statement, tir::Loop::Test::BEFORE_BODY, std::nullopt, std::move(iteration), nullptr};
    auto *element = bound->IsUnionType()  ? BuildUnionLoop(*this, *region, loop, input, bound->AsUnionType(), protocol)
                    : protocol == nullptr ? BuildIndexedLoop(*this, *region, loop, input, bound)
                                          : BuildIteratorLoop(*this, *region, loop, *protocol, input);
    if (element == nullptr) {
        return false;
    }
    if (declares) {
        auto *value = ConvertForAssignment(*this, element, variable->TsType());
        if (value == nullptr ||
            !DeclareLocal(*this, loop.body.statements, loop.body.scope, variable->AsLocalVariable(), lhs, value)) {
            return false;
        }
    } else if (!StoreValue(*this, loop.body, lhs->AsExpression(), variable->TsType(), element)) {
        return false;
    }
    JumpScope scope {statement, targets, loop.hasBreak};
    if (!BodyBuilder {ctx, function, root, calls, &scope, adaptation}.Statement(loop.body, statement->Body())) {
        return false;
    }
    region->statements.emplace_back(allocator->New<tir::Loop>(std::move(loop)));
    block.statements.emplace_back(region);
    return true;
}

bool BodyBuilder::Switch(tir::Block &block, ir::SwitchStatement *statement) const
{
    auto *source = statement->Discriminant();
    auto *tag = Operand(source, source->TsType());
    if (tag == nullptr || statement->Scope() == nullptr) {
        return false;
    }
    if (tag->Type()->IsNeverType()) {
        block.statements.emplace_back(tir::Evaluate {tag});
        return true;
    }

    auto *allocator = ctx->Allocator();
    auto *scope = adaptation == nullptr ? statement->Scope() : adaptation->scope;
    auto *slot = tir::NewLocal(ctx, scope, tag->Type());
    auto *selection = allocator->New<tir::Switch>(tir::Switch {statement,
                                                               scope,
                                                               {tag, slot},
                                                               ArenaVector<tir::Switch::Case>(allocator->Adapter()),
                                                               statement->IsExhaustive()});
    JumpScope region {statement, targets, selection->hasBreak};
    BodyBuilder builder {ctx, function, root, calls, &region, adaptation};
    auto *checker = ctx->GetChecker();
    auto *saved = tir::ValueBuilder(ctx, source).Read(slot);
    auto *left = checker->MaybeUnboxInRelation(slot->TsType());
    for (auto *clause : statement->Cases()) {
        auto &entry = selection->cases.emplace_back(tir::Switch::Case {clause, std::nullopt, NewBlock(scope)});
        if (auto *test = clause->Test()) {
            auto *value = Operand(test, test->TsType());
            if (value == nullptr) {
                return false;
            }
            // Each case compares against the original value. A preceding
            // case can overwrite the source variable or compare at a different width.
            auto *right = checker->MaybeUnboxInRelation(test->TsType());
            auto *width = checker::PrimitiveComparisonType(checker, left, right);
            auto *lhs = width == nullptr ? saved : PrimitiveOperand(*this, saved, left);
            auto *rhs = width == nullptr ? value : PrimitiveOperand(*this, value, right);
            auto *type = width == nullptr ? checker->GlobalAnyType() : width;
            entry.miss =
                tir::Condition {test, tir::Comparison {lexer::TokenType::PUNCTUATOR_NOT_EQUAL, lhs, rhs, type}};
        }
        if (!builder.Statements(entry.body, clause->Consequent())) {
            return false;
        }
    }
    block.statements.emplace_back(selection);
    return true;
}

bool BodyBuilder::Try(tir::Block &block, ir::TryStatement *statement) const
{
    auto *allocator = ctx->Allocator();
    auto *region = allocator->New<tir::Try>(
        tir::Try {statement, NewBlock(block.scope), ArenaVector<tir::Try::Catch>(allocator->Adapter()), std::nullopt});
    if (!FillBlock(region->body, statement->Block())) {
        return false;
    }
    for (auto *clause : statement->CatchClauses()) {
        auto *binding = clause->Param()->Variable();
        if (binding == nullptr || !binding->IsLocalVariable() || binding->LexicalBound() ||
            clause->Scope() == nullptr || binding->GetScope() != clause->Scope()->ParamScope()) {
            return false;
        }
        auto *source = binding->AsLocalVariable();
        auto *scope = clause->Body()->Scope();
        auto *physical = DeclareStorage(*this, adaptation == nullptr ? scope : adaptation->scope, source);
        auto &handler =
            region->handlers.emplace_back(tir::Try::Catch {clause, physical, clause->TsType(), NewBlock(scope)});
        if (calls != nullptr && calls->locals.shared.count(binding) != 0 &&
            !DeclareLocal(*this, handler.body.statements, handler.body.scope, source, clause,
                          tir::ValueBuilder(ctx, clause).Read(physical))) {
            return false;
        }
        if (!FillBlock(handler.body, clause->Body())) {
            return false;
        }
    }
    if (auto *finalizer = statement->FinallyBlock()) {
        region->finalizer = NewBlock(block.scope);
        if (!FillBlock(*region->finalizer, finalizer)) {
            return false;
        }
    }
    block.statements.emplace_back(region);
    return true;
}

bool BodyBuilder::Jump(tir::Block &block, ir::Statement *statement) const
{
    auto isBreak = statement->IsBreakStatement();
    auto *target = isBreak ? statement->AsBreakStatement()->Target() : statement->AsContinueStatement()->Target();
    if (!isBreak && target != nullptr && target->IsLabelledStatement()) {
        // A rewritten loop can put its continuation inside the labelled body.
        target = target->AsLabelledStatement()->ContinueTarget();
    }
    for (auto *scope = targets; scope != nullptr; scope = scope->parent) {
        if (scope->target == target) {
            if (isBreak) {
                scope->hasBreak = true;
            }
            block.statements.emplace_back(
                tir::Jump {statement, target, isBreak ? tir::Jump::Kind::BREAK : tir::Jump::Kind::CONTINUE});
            return true;
        }
    }
    return false;
}

bool BodyBuilder::FillBlock(tir::Block &block, ir::Statement *source) const
{
    if (!source->IsBlockStatement()) {
        return Statement(block, source);
    }
    auto *body = source->AsBlockStatement();
    if (body != function->Body() && adaptation == nullptr) {
        block.scope = body->Scope();
    }
    return block.scope != nullptr && Statements(block, body->Statements());
}

bool BodyBuilder::Statements(tir::Block &block, ArenaVector<ir::Statement *> const &statements) const
{
    for (auto *statement : statements) {
        auto const first = block.statements.size();
        if (!Statement(block, statement)) {
            return false;
        }
        if (!std::all_of(block.statements.begin() + first, block.statements.end(), tir::FallsThrough)) {
            break;
        }
    }
    return true;
}

bool BodyBuilder::Statement(tir::Block &block, ir::Statement *statement) const
{
    if (ctx->unreachableStatements.count(statement) != 0) {
        auto *trap =
            ctx->Allocator()->New<tir::Value>(tir::Value {statement, tir::Trap {ctx->GetChecker()->GlobalNeverType()}});
        block.statements.emplace_back(tir::Evaluate {trap});
        return true;
    }
    if (statement->IsLabelledStatement()) {
        auto *region = ctx->Allocator()->New<tir::Labelled>(tir::Labelled {statement, NewBlock(block.scope)});
        JumpScope scope {statement, targets, region->hasBreak};
        BodyBuilder builder {ctx, function, root, calls, &scope, adaptation};
        if (!builder.FillBlock(region->body, statement->AsLabelledStatement()->Body())) {
            return false;
        }
        block.statements.emplace_back(region);
        return true;
    }
    if (statement->IsSwitchStatement()) {
        return Switch(block, statement->AsSwitchStatement());
    }
    if (statement->IsTryStatement()) {
        return Try(block, statement->AsTryStatement());
    }
    if (statement->IsForUpdateStatement()) {
        return For(block, statement->AsForUpdateStatement());
    }
    if (statement->IsForOfStatement()) {
        return ForOf(block, statement->AsForOfStatement());
    }
    if (statement->IsWhileStatement()) {
        auto *loop = statement->AsWhileStatement();
        return Loop(block, loop, loop->Test(), loop->Body(), tir::Loop::Test::BEFORE_BODY);
    }
    if (statement->IsDoWhileStatement()) {
        auto *loop = statement->AsDoWhileStatement();
        return Loop(block, loop, loop->Test(), loop->Body(), tir::Loop::Test::AFTER_BODY);
    }
    if (statement->IsBreakStatement() || statement->IsContinueStatement()) {
        return Jump(block, statement);
    }
    if (statement->IsBlockStatement()) {
        auto *nested = ctx->Allocator()->New<tir::Block>(NewBlock(block.scope));
        if (!FillBlock(*nested, statement)) {
            return false;
        }
        block.statements.emplace_back(nested);
        return true;
    }
    if (statement->IsIfStatement()) {
        return Branch(block, statement->AsIfStatement());
    }
    if (statement->IsReturnStatement()) {
        auto *ret = statement->AsReturnStatement();
        auto *argument = ret->Argument();
        bool const escapes = ctx->unreachableExits.count(ret) == 0;
        auto *type = function->IsDeclaredAsync() || !escapes ? ret->ReturnType() : function->Signature()->ReturnType();
        auto *result = Operand(argument, type);
        if (argument != nullptr && result == nullptr) {
            return false;
        }
        if (argument == nullptr && escapes && !function->IsDeclaredAsync() && !type->IsVoidType() &&
            !type->IsUndefinedType()) {
            auto *checker = ctx->GetChecker();
            auto *undefined = checker->GlobalUndefinedType();
            if (!checker->Relation()->IsSubtypeOf(undefined, type)) {
                return false;
            }
            result =
                ctx->Allocator()->New<tir::Value>(tir::Value {statement, tir::Constant {undefined, std::monostate {}}});
        }
        if (escapes && adaptation != nullptr && adaptation->map) {
            result = adaptation->map(result);
            if (result == nullptr ||
                !ctx->GetChecker()->Relation()->IsSubtypeOf(result->Type(), ctx->GetChecker()->MaybeBoxType(type))) {
                return false;
            }
        }
        block.statements.emplace_back(tir::Return {statement, result, escapes});
        return true;
    }
    if (statement->IsThrowStatement()) {
        auto *argument = statement->AsThrowStatement()->Argument();
        auto *thrown = Operand(argument, ctx->GetChecker()->GlobalBuiltinThrowableType());
        if (thrown == nullptr) {
            return false;
        }
        block.statements.emplace_back(tir::Throw {statement, thrown});
        return true;
    }
    return Evaluate(block.statements, block.scope, statement);
}

static varbinder::LocalVariable *DeclareStorage(BodyBuilder const &body, varbinder::Scope *scope,
                                                varbinder::LocalVariable *source)
{
    if (body.adaptation == nullptr) {
        if (body.calls != nullptr && !body.calls->locals.shared.empty()) {
            body.calls->bindings[body.function].emplace(source, LocalBinding {source});
        }
        return source;
    }
    // A lifted body stores its locals in the implementation's scope.
    auto *slot = tir::NewLocal(body.ctx, scope, source->TsType());
    body.adaptation->locals.emplace(source, LocalBinding {slot});
    return slot;
}

static bool DeclareLocal(BodyBuilder const &body, ArenaVector<tir::Statement> &steps, varbinder::Scope *scope,
                         varbinder::LocalVariable *binding, ir::AstNode const *origin, tir::Value const *input)
{
    if (input != nullptr && input->Type()->IsNeverType()) {
        steps.emplace_back(tir::Evaluate {input});
        return true;
    }
    if (body.calls == nullptr || body.calls->locals.shared.count(binding) == 0) {
        if (input == nullptr) {
            input = body.ctx->Allocator()->New<tir::Value>(tir::Value {origin, tir::DefaultValue {binding->TsType()}});
        }
        steps.emplace_back(tir::Evaluate {input, DeclareStorage(body, scope, binding)});
        return true;
    }
    auto *checker = body.ctx->GetChecker();
    auto plan = PlanCaptureBox(checker, binding->TsType(), input != nullptr);
    auto *getter = FindInstanceMethod(checker, plan.type, "get", 0);
    auto *setter = FindInstanceMethod(checker, plan.type, "set", 1);
    ES2PANDA_ASSERT(getter != nullptr && setter != nullptr);
    auto *allocator = body.ctx->Allocator();
    ArenaVector<tir::Value const *> args(allocator->Adapter());
    if (input != nullptr) {
        auto *initializer = ConvertForAssignment(body, input, binding->TsType());
        if (initializer == nullptr) {
            return false;
        }
        args.push_back(initializer);
    } else if (plan.defaultArgument != nullptr) {
        args.push_back(
            allocator->New<tir::Value>(tir::Value {origin, tir::Constant {plan.defaultArgument, std::monostate {}}}));
    }
    auto *value = allocator->New<tir::Value>(tir::Value {
        origin, tir::Call {{tir::CallSite::Kind::CONSTRUCT, origin, plan.type, plan.constructor}, std::move(args)}});
    auto *slot = tir::NewLocal(body.ctx, scope, plan.type);
    auto &locals = body.adaptation == nullptr ? body.calls->bindings[body.function] : body.adaptation->locals;
    locals.insert_or_assign(binding, LocalBinding {slot, getter, setter});
    steps.emplace_back(tir::Evaluate {value, slot});
    return true;
}

static bool InitializeLocal(BodyBuilder const &body, ArenaVector<tir::Statement> &steps, varbinder::Scope *scope,
                            ir::VariableDeclarator const *decl, ir::Expression const *id, tir::Value const *input)
{
    if (!decl->Parent()->Parent()->IsIfStatement()) {
        return DeclareLocal(body, steps, scope, id->Variable()->AsLocalVariable(), id, input);
    }
    if (decl->Init() == nullptr) {
        return true;
    }
    auto *write = StoreLocal(body, id, body.Binding(id), input);
    if (write == nullptr) {
        return false;
    }
    steps.emplace_back(tir::Evaluate {write});
    return true;
}

static bool BuildDestructuringDeclaration(BodyBuilder const &body, ArenaVector<tir::Statement> &steps,
                                          varbinder::Scope *scope, ir::VariableDeclarator const *declaration)
{
    auto *source = declaration->Init();
    auto *input = source == nullptr ? nullptr : body.Operand(source, source->TsType());
    if (input == nullptr) {
        return false;
    }
    if (input->Type()->IsNeverType()) {
        steps.emplace_back(tir::Evaluate {input});
        return true;
    }
    auto *temporary = tir::NewLocal(body.ctx, scope, source->TsType());
    steps.emplace_back(tir::Evaluate {input, temporary});
    auto *saved = tir::ValueBuilder(body.ctx, declaration).Read(temporary);
    return Destructure(body, declaration->Id()->AsDestructuring(), saved, [&](auto *target, auto *element) {
        auto *slot = target->IsIdentifier() ? LocalSlot(body.function, target) : nullptr;
        if (slot == nullptr || (body.adaptation == nullptr && slot->GetScope() != scope)) {
            return false;
        }
        auto *stored = ConvertForAssignment(body, element, slot->TsType());
        if (stored == nullptr) {
            return false;
        }
        return InitializeLocal(body, steps, scope, declaration, target, stored);
    });
}

bool BodyBuilder::Evaluate(ArenaVector<tir::Statement> &steps, varbinder::Scope *scope, ir::Statement *statement) const
{
    if (statement->IsEmptyStatement()) {
        return true;
    }
    if (statement->IsExpressionStatement()) {
        auto *expr = statement->AsExpressionStatement()->GetExpression();
        if (expr->IsAssignmentExpression()) {
            if (auto store = BuildFieldStore(*this, expr->AsAssignmentExpression())) {
                steps.push_back(*store);
                return true;
            }
        }
        if (auto *value = Operand(expr, expr->TsType(), true); value != nullptr) {
            steps.emplace_back(tir::Evaluate {value});
            return true;
        }
        return false;
    }
    if (!statement->IsVariableDeclaration()) {
        return false;
    }
    for (auto *decl : statement->AsVariableDeclaration()->Declarators()) {
        if (decl->Id()->IsDestructuring()) {
            if (!BuildDestructuringDeclaration(*this, steps, scope, decl)) {
                return false;
            }
            if (!tir::FallsThrough(steps.back())) {
                return true;
            }
            continue;
        }
        auto *slot = decl->Id()->Variable();
        if (!decl->Id()->IsIdentifier() || slot == nullptr || !slot->IsLocalVariable() || slot->LexicalBound() ||
            (adaptation == nullptr && slot->GetScope() != scope)) {
            return false;
        }
        auto *init = decl->Init();
        auto *type = slot->TsType();
        tir::Value const *value = nullptr;
        if (init == nullptr) {
            // An uninhabited local has no default value and no reachable read.
            if (type->IsNeverType()) {
                continue;
            }
            if (type->IsVoidType()) {
                return false;
            }
        } else {
            value = Operand(init, type);
        }
        if ((value == nullptr && init != nullptr) ||
            !InitializeLocal(*this, steps, scope, decl, decl->Id(), value)) {
            return false;
        }
    }
    return true;
}

static bool BuildInitializer(BodyBuilder const &builder, tir::Block &code, ir::ClassProperty *field)
{
    auto *type = field->TsType();
    if (type == nullptr) {
        return false;
    }
    auto *value = builder.Operand(field->Value(), type);
    if (field->Value() != nullptr && value == nullptr) {
        return false;
    }
    code.statements.emplace_back(tir::InitializeField {field, value});
    return true;
}

static bool BuildStaticInitializer(BodyBuilder const &builder, tir::Block &code, ir::BlockStatement *source)
{
    auto plan = tir::PlanStaticInitializer(builder.function);
    for (size_t i = 0; i <= plan.fields.size(); ++i) {
        if (plan.blockIndex == i && !builder.FillBlock(code, source)) {
            return false;
        }
        if (i < plan.fields.size() && !BuildInitializer(builder, code, plan.fields[i])) {
            return false;
        }
    }
    return true;
}

static bool BuildInitializers(BodyBuilder const &builder, tir::Block &code)
{
    auto *owner = builder.function->Signature()->Owner()->GetDeclNode()->AsClassDefinition();
    for (auto *node : owner->Body()) {
        if (node->IsClassProperty() && !node->HasAnyModifier(ir::ModifierFlags::STATIC) &&
            !BuildInitializer(builder, code, node->AsClassProperty())) {
            return false;
        }
    }
    return true;
}

static bool BuildConstructor(BodyBuilder const &builder, tir::Block &code)
{
    auto *function = builder.function;
    auto *body = function->Body()->AsBlockStatement();
    auto plan = tir::PlanConstructor(builder.ctx->GetChecker(), function, body);
    if (auto *base = plan.implicitBase) {
        auto *self = builder.Receiver(function);
        if (!HasTypedCallLayout(base, 0) || self == nullptr) {
            return false;
        }
        auto *call =
            BuildCallOperands(builder, {tir::CallSite::Kind::DIRECT, function, base->ReturnType(), base}, {}, self);
        if (call == nullptr) {
            return false;
        }
        code.statements.emplace_back(tir::Evaluate {call});
    }
    auto const &statements = body->Statements();
    for (size_t i = 0; i <= statements.size(); ++i) {
        if (plan.fieldIndex == i && !BuildInitializers(builder, code)) {
            return false;
        }
        if (i < statements.size() && !builder.Statement(code, statements[i])) {
            return false;
        }
    }
    return true;
}

static bool HasFieldMethodLayout(ir::ScriptFunction *function, size_t count)
{
    auto *signature = function->Signature();
    auto *scope = function->Scope();
    auto *body = function->Body();
    return signature != nullptr && scope != nullptr && body != nullptr && body->IsBlockStatement() &&
           body->AsBlockStatement()->Statements().empty() && !signature->HasRestParameter() &&
           signature->ArgCount() == count && function->Params().size() == count &&
           scope->ParamScope()->Params().size() == count + 1U;
}

static varbinder::LocalVariable *OwnField(ir::ScriptFunction *function, ir::ClassProperty *field)
{
    auto *binding = field->Id()->Variable();
    if (field->Parent() != function->Signature()->Owner()->GetDeclNode() ||
        field->HasAnyModifier(ir::ModifierFlags::STATIC) || binding == nullptr || !binding->IsLocalVariable() ||
        tir::FieldStorage(binding) != field) {
        return nullptr;
    }
    return binding->AsLocalVariable();
}

static bool StoreFieldParameter(public_lib::Context *ctx, tir::Block &code, tir::Field field,
                                ir::ScriptFunction *function, size_t index)
{
    auto *parameter = ReadParameter(ctx, function, index);
    if (!ctx->GetChecker()->Relation()->IsIdenticalTo(parameter->Type(), field.variable->TsType())) {
        return false;
    }
    auto *input = CopyAssignmentInput(ctx, parameter);
    if (input == nullptr) {
        return false;
    }
    code.statements.emplace_back(tir::Evaluate {input, field});
    return true;
}

bool BuildFieldAccessorBody(public_lib::Context *ctx, ir::ScriptFunction *function, ir::ClassProperty *field)
{
    if (!function->IsGetterOrSetter() || !HasFieldMethodLayout(function, function->IsGetter() ? 0U : 1U)) {
        return false;
    }
    auto *self = ReadThis(ctx, function, field);
    auto *binding = OwnField(function, field);
    if (self == nullptr || binding == nullptr) {
        return false;
    }
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    tir::Field storage {self, binding};
    auto *result = function->Signature()->ReturnType();
    if (function->IsGetter()) {
        if (!ctx->GetChecker()->Relation()->IsIdenticalTo(binding->TsType(), result)) {
            return false;
        }
        auto *read = ctx->Allocator()->New<tir::Value>(tir::Value {field, storage});
        code.statements.emplace_back(tir::Return {field, read});
    } else if (field->HasAnyModifier(ir::ModifierFlags::READONLY) ||
               (!result->IsVoidType() && !result->IsUndefinedType()) ||
               !StoreFieldParameter(ctx, code, storage, function, 0)) {
        return false;
    }
    tir::InstallBody(ctx, function, std::move(code));
    return true;
}

bool BuildFieldConstructorBody(public_lib::Context *ctx, ir::ScriptFunction *function,
                               std::vector<ir::ClassProperty *> const &fields)
{
    if (!function->IsConstructor() || !HasFieldMethodLayout(function, fields.size())) {
        return false;
    }
    auto *self = ReadThis(ctx, function, function);
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (self == nullptr ||
        (function->Signature()->Owner()->SuperType() != nullptr &&
         ctx->GetChecker()->ImplicitSuperConstructor(function) == nullptr) ||
        !BuildConstructor({ctx, function, code}, code)) {
        return false;
    }
    // The constructor parameters follow the selected fields, which can
    // be a subset of the fields initialized by the common prologue.
    for (size_t i = 0; i < fields.size(); ++i) {
        auto *binding = OwnField(function, fields[i]);
        if (binding == nullptr || !StoreFieldParameter(ctx, code, {self, binding}, function, i)) {
            return false;
        }
    }
    tir::InstallBody(ctx, function, std::move(code));
    return true;
}

// Publish a body only when all its operations are supported. An unsuccessful
// attempt leaves the source available for callers that still produce AST.
static std::optional<tir::Block> TryBuildBody(public_lib::Context *context, ir::ScriptFunction *function,
                                              PlannedCalls &calls)
{
    auto *block = function->Body();
    if (block == nullptr || !block->IsBlockStatement() || function->IsArrow() ||
        (function->IsAsyncFunc() && !context->config->options->IsStacklessCoros()) ||
        function->Signature() == nullptr || !context->ShouldEmit(function)) {
        return std::nullopt;
    }
    auto *owner = function->Signature()->Owner()->GetDeclNode();
    if (owner->IsClassDefinition() ? owner->AsClassDefinition()->IsLocal() : !owner->IsTSInterfaceDeclaration()) {
        return std::nullopt;
    }
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(context->Allocator()->Adapter())};
    BodyBuilder builder {context, function, code, &calls};
    calls.locals = AnalyzeLocals(function, context->bodyTransforms.get());
    if (auto *transforms = context->bodyTransforms.get()) {
        auto transform = transforms->bodies.find(function);
        if (transform != transforms->bodies.end()) {
            BodyTransforms::Inputs leading {};
            if (auto it = context->entryLayouts.find(function); it != context->entryLayouts.end()) {
                auto const &slots = it->second->leading;
                leading = {slots.data(), slots.size()};
            } else if (auto entry = transforms->explicitInputs.find(function);
                       entry != transforms->explicitInputs.end()) {
                leading = {entry->second.data(), entry->second.size()};
            }
            if (!BuildAdaptedBody(context, function, code, calls, leading, transform->second)) {
                return std::nullopt;
            }
            return code;
        }
    }
    for (auto *param : function->Scope()->ParamScope()->Params()) {
        if (calls.locals.shared.count(param) == 0) {
            if (!calls.locals.shared.empty()) {
                calls.bindings[function].emplace(param, LocalBinding {param});
            }
            continue;
        }
        if (function->IsConstructor() || !DeclareLocal(builder, code.statements, code.scope, param, function,
                                                       tir::ValueBuilder(context, function).Read(param))) {
            return std::nullopt;
        }
    }
    bool built;
    if (function->IsConstructor()) {
        built = BuildConstructor(builder, code);
    } else if (function->IsStaticBlock()) {
        built = BuildStaticInitializer(builder, code, block->AsBlockStatement());
    } else {
        built = builder.FillBlock(code, block->AsBlockStatement());
    }
    if (!built) {
        return std::nullopt;
    }
    auto *resultType = function->Signature()->ReturnType();
    if (!code.FallsThrough() || function->IsDeclaredAsync() || resultType->IsVoidType() ||
        resultType->IsUndefinedType()) {
        return code;
    }
    auto *allocator = context->Allocator();
    auto *checker = context->GetChecker();
    if (context->unreachableExits.count(block) != 0) {
        auto *trap = allocator->New<tir::Value>(tir::Value {block, tir::Trap {checker->GlobalNeverType()}});
        code.statements.emplace_back(tir::Evaluate {trap});
        return code;
    }
    if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), resultType)) {
        return std::nullopt;
    }
    auto *undefined = allocator->New<tir::Value>(
        tir::Value {block, tir::Constant {checker->GlobalUndefinedType(), std::monostate {}}});
    code.statements.emplace_back(tir::Return {block, undefined});
    return code;
}

void BuildTypedBody(public_lib::Context *context, ir::ScriptFunction *function)
{
    PlannedCalls calls;
    if (auto code = TryBuildBody(context, function, calls);
        code && calls.InstallClosures(context, context->entryLayouts)) {
        tir::InstallBody(context, function, std::move(*code));
    }
}

checker::Type *LocalBinding::StorageType() const
{
    return slot->TsType();
}

tir::Value const *LocalBinding::ReadStorage(tir::ValueBuilder const &values) const
{
    return values.Read(slot);
}

checker::Type *LocalBinding::Type() const
{
    return getter == nullptr ? StorageType() : getter->ReturnType();
}

tir::Value const *LocalBinding::Read(tir::ValueBuilder const &values) const
{
    auto *storage = ReadStorage(values);
    return getter == nullptr ? storage : values.VirtualCall(getter, storage);
}

FunctionBody::FunctionBody(BodyBuilder const &builder, Span<Parameter const> params,
                           Span<ir::Statement *const> statements)
    : ctx(builder.ctx),
      values(ctx, builder.function),
      leading(builder.adaptation->leading),
      parameters(params),
      result(builder.function->Signature()->ReturnType()),
      builder_(builder),
      code_(builder.root),
      statements_(statements)
{
}

// The caller passes undefined for an omitted argument. Execute each checked
// initializer in parameter order, before a plugin can return a cached result.
// A later default can read an earlier initialized parameter.
static bool InitializeParameter(BodyBuilder const &builder, ir::ParameterExpression *param,
                                Span<ir::Statement *const> &statements, FunctionBody::Parameter &binding)
{
    auto *original = param->OriginalNode();
    if (original == nullptr || !original->IsParameterExpression() ||
        original->AsParameterExpression()->Initializer() == nullptr) {
        return param->Initializer() == nullptr;
    }
    if (statements.Empty() || ParameterForDefaultInitializer(statements[0]) != param) {
        return false;
    }
    auto const &decls = statements[0]->AsVariableDeclaration()->Declarators();
    if (decls.size() != 1 || !builder.Statement(builder.root, statements[0])) {
        return false;
    }
    auto *local = decls.front()->Id()->Variable();
    binding = {local->AsLocalVariable(), builder.adaptation->Lookup(local)};
    statements = statements.SubSpan(1);
    return binding.input.slot != nullptr;
}

bool BuildAdaptedBody(public_lib::Context *ctx, ir::ScriptFunction const *source, tir::Block &code, PlannedCalls &calls,
                      Span<varbinder::LocalVariable *const> leading, FunctionBody::Transform const &transform,
                      LiftedInputs *lifted)
{
    auto *signature = source->Signature();
    auto const count = checker::RuntimeParameterCount(signature);
    auto const written = source->Params().size();
    if (written > count || (written < count && (lifted == nullptr || signature->HasRestParameter())) ||
        (lifted != nullptr && lifted->parameters.Size() != count)) {
        return false;
    }
    auto [it, inserted] = calls.bindings.try_emplace(source);
    if (!inserted) {
        return false;
    }
    FunctionBody::ReturnMapper const identity;
    BodyBuilder::Adaptation adaptation {it->second, identity, leading, code.scope};
    BodyBuilder builder {ctx, source, code, &calls, nullptr, &adaptation};
    if (lifted != nullptr) {
        adaptation.locals = std::move(lifted->captures);
        adaptation.receiver = lifted->receiver;
    }
    Span<ir::Statement *const> statements(source->Body()->AsBlockStatement()->Statements());
    std::vector<FunctionBody::Parameter> bindings;
    bindings.reserve(written);
    // Contextually inferred parameters still occupy physical entry slots.
    // Without a source declaration, there is no local binding to remap.
    for (size_t i = 0; i < written; ++i) {
        auto *parameter = i < signature->ArgCount() ? signature->Params()[i] : signature->RestVar();
        // A contextual signature may borrow parameter entries. The
        // materialized parameter owns the binding used by this body.
        auto *materialized = source->Params()[i]->AsParameterExpression();
        auto *binding = materialized->Variable();
        auto *formal = binding != nullptr && binding->IsLocalVariable() ? binding->AsLocalVariable() : nullptr;
        auto *slot = lifted == nullptr ? formal : lifted->parameters[i];
        if (formal == nullptr || !ctx->GetChecker()->Relation()->IsIdenticalTo(parameter->TsType(), slot->TsType())) {
            return false;
        }
        LocalBinding input {slot};
        if (!adaptation.locals.emplace(formal, input).second) {
            return false;
        }
        if (calls.locals.shared.count(formal) != 0) {
            if (!DeclareLocal(builder, code.statements, code.scope, formal, source,
                              tir::ValueBuilder(ctx, source).Read(slot))) {
                return false;
            }
            input = adaptation.Lookup(formal);
        }
        bindings.push_back({formal, input});
        if (!InitializeParameter(builder, materialized, statements, bindings.back())) {
            return false;
        }
        bindings.back().written = calls.locals.written.count(bindings.back().source) != 0;
    }
    for (size_t i = written; i < count; ++i) {
        auto *slot = lifted->parameters[i];
        bindings.push_back({slot, LocalBinding {slot}});
    }
    FunctionBody body {builder, {bindings.data(), bindings.size()}, statements};
    return transform ? transform(body) : body.EmitSource();
}

bool FunctionBody::BindReceiver(LocalBinding binding) const
{
    auto *receiver = LexicalReceiver(builder_.function);
    if (receiver == nullptr || binding.slot == nullptr ||
        !ctx->GetChecker()->Relation()->IsIdenticalTo(receiver->TsType(), binding.Type())) {
        return false;
    }
    return builder_.adaptation->locals.emplace(receiver, binding).second;
}

bool FunctionBody::EmitSource(Span<LocalBinding const> reads, ReturnMapper const &map,
                              Span<varbinder::LocalVariable *const> inputs) const
{
    if (!code_.FallsThrough() || (!reads.Empty() && reads.Size() != parameters.Size())) {
        return false;
    }
    auto &locals = builder_.adaptation->locals;
    for (size_t i = 0; i < reads.Size(); ++i) {
        auto binding = reads[i];
        if (binding.slot == nullptr) {
            return false;
        }
        auto const &param = parameters[i];
        if (!ctx->GetChecker()->Relation()->IsIdenticalTo(param.input.Type(), binding.Type())) {
            return false;
        }
        locals.insert_or_assign(param.source, binding);
    }
    auto *body = builder_.function->Body();
    BodyBuilder::Adaptation adaptation {locals, map, inputs.Empty() ? leading : inputs, code_.scope,
                                        builder_.adaptation->receiver};
    BodyBuilder builder {ctx, builder_.function, code_, builder_.calls, nullptr, &adaptation};
    for (auto *statement : statements_) {
        if (!builder.Statement(code_, statement)) {
            return false;
        }
    }
    if (!code_.FallsThrough()) {
        return true;
    }
    tir::Value const *implicit = nullptr;
    if (!builder_.function->IsDeclaredAsync() && !result->IsVoidType() && !result->IsUndefinedType()) {
        auto *checker = ctx->GetChecker();
        auto *undefined = checker->GlobalUndefinedType();
        if (!checker->Relation()->IsSubtypeOf(undefined, result)) {
            return false;
        }
        implicit = ctx->Allocator()->New<tir::Value>(tir::Value {body, tir::Constant {undefined, std::monostate {}}});
    }
    if (!map) {
        code_.statements.emplace_back(tir::Return {body, implicit});
        return true;
    }
    auto *exit = map(implicit);
    if (exit == nullptr || !exit->Type()->IsUndefinedType()) {
        return false;
    }
    code_.statements.emplace_back(tir::Return {body, exit});
    return true;
}

bool BuildTypedBodies::Perform()
{
    auto *context = Context();
    auto const &scopes = context->parserProgram->Binder()->FunctionScopes();
    // Installing closures can append generated entries. Their constructor,
    // invoke and implementation bodies are already supplied by lowering.
    auto const count = scopes.size();
    for (size_t i = 0; i < count; ++i) {
        auto *function = scopes[i]->Node()->AsScriptFunction();
        if (context->bodies.count(function) != 0) {
            // Checked plugins inspect source until the typed phase takes ownership.
            function->SetBody(nullptr);
        } else {
            BuildTypedBody(context, function);
        }
    }
    return true;
}

}  // namespace ark::es2panda::compiler
