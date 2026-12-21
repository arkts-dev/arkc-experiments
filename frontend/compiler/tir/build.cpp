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
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/lreference.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "parser/parser.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>

namespace ark::es2panda::tir {

Value const *ValueBuilder::Read(varbinder::LocalVariable const *variable, checker::Type const *refinement) const
{
    return ctx_->Allocator()->New<Value>(Value {origin_, LocalRead {variable, refinement}});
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

static tir::Value const *BuildValue(public_lib::Context *context, varbinder::FunctionScope *scope,
                                    ir::Expression const *expr, checker::Type const *expected);

static tir::Value const *BuildPrimitiveOperand(public_lib::Context *context, varbinder::FunctionScope *scope,
                                               ir::Expression const *expr, checker::Type const *primitive)
{
    auto *input = BuildValue(context, scope, expr, expr->TsType());
    if (input == nullptr || input->Type() == primitive) {
        return input;
    }
    return context->Allocator()->New<tir::Value>(tir::Value {expr, tir::Cast {input, primitive}});
}

static tir::Value const *ReadThis(public_lib::Context *context, varbinder::FunctionScope *scope, ir::AstNode const *origin)
{
    auto const &parameters = scope->ParamScope()->Params();
    if (parameters.empty() || parameters.front()->Name() != varbinder::Binder::MANDATORY_PARAM_THIS) {
        return nullptr;
    }
    return tir::ValueBuilder(context, origin).Read(parameters.front());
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
    tir::Condition test {origin,
                         tir::NumericComparison {lexer::TokenType::PUNCTUATOR_NOT_EQUAL, length, expected, integer}};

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

static tir::Value const *ReadParameter(public_lib::Context *ctx, ir::ScriptFunction *function, size_t index)
{
    auto *parameter = function->Params()[index];
    auto *local = function->Scope()->ParamScope()->Params()[index + 1U];
    return tir::ValueBuilder(ctx, parameter).Read(local);
}

static tir::Value const *ReadArgument(public_lib::Context *ctx, tir::Value const *array, size_t index)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();
    auto *key = tir::ValueBuilder(ctx, array->origin).Int32(static_cast<int32_t>(index));
    tir::ArrayAccess access {array, array->Type(), checker->GlobalAnyType(), tir::ArrayAccess::Element {key, nullptr}};
    return allocator->New<tir::Value>(tir::Value {array->origin, access});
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
        call.inputs.push_back(ForwardAs(ctx, input(index++), call.site.ParameterAt(i).type));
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
            call.inputs.push_back(
                allocator->New<tir::Value>(tir::Value {source->origin, tir::RestArray {source, storage}}));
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
    call.inputs.push_back(ReadThis(ctx, scope, function));
    for (size_t i = 0; i < function->Params().size(); ++i) {
        call.inputs.push_back(ForwardAs(ctx, ReadParameter(ctx, function, i), site.ParameterAt(i).type));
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
        auto *self = ReadThis(ctx, scope, function);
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
    call.inputs.push_back(ReadThis(ctx, scope, function));
    if (arityGetter != nullptr) {
        BuildArityGetter(ctx, arityGetter, arity);
        call.inputs.push_back(packed);
    } else if (arity == 0U) {
        // Packing validates the arguments even when invoke takes no inputs.
        code.statements.emplace_back(tir::Evaluate {packed});
    } else {
        auto *slot = allocator->New<varbinder::LocalVariable>(varbinder::VariableFlags::LOCAL);
        slot->SetScope(scope);
        slot->SetTsType(packer->ReturnType());
        code.statements.emplace_back(tir::Evaluate {packed, slot});
        auto *array = builder.Read(slot);
        for (size_t i = 0; i < arity; ++i) {
            call.inputs.push_back(ReadArgument(ctx, array, i));
        }
    }
    InstallForwarder(ctx, function, std::move(code), std::move(call));
}

static tir::Value const *BuildLiteral(public_lib::Context *context, ir::Expression const *expr)
{
    auto *type = expr->TsType();
    auto make = [&](tir::Constant constant) {
        return context->Allocator()->New<tir::Value>(tir::Value {expr, constant});
    };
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

static tir::Value const *BuildArray(public_lib::Context *ctx, varbinder::FunctionScope *scope,
                                    ir::AstNode const *origin, checker::Type const *type, tir::Operands elements,
                                    checker::Type const *storage = nullptr)
{
    if (!type->IsArrayType() && !type->IsResizableArrayType()) {
        return nullptr;
    }
    auto *allocator = ctx->Allocator();
    auto *elementType = ctx->GetChecker()->GetElementTypeOfArray(type);
    ArenaVector<tir::Value const *> values(allocator->Adapter());
    values.reserve(elements.Size());
    for (auto *element : elements) {
        // A spread needs iteration or a copy, even if it is the only argument.
        if (element == nullptr || element->IsSpreadElement()) {
            return nullptr;
        }
        auto *value = BuildValue(ctx, scope, element, elementType);
        if (value == nullptr) {
            return nullptr;
        }
        values.push_back(value);
    }
    return allocator->New<tir::Value>(
        tir::Value {origin, tir::ArrayLiteral {storage != nullptr ? storage : type, std::move(values)}});
}

static bool HasTypedCallLayout(checker::Signature const *target, size_t supplied)
{
    if (target == nullptr || !target->HasFunction() || supplied < target->MinArgCount()) {
        return false;
    }
    return target->HasRestParameter() ? target->HasOpenRest() : supplied <= target->ArgCount();
}

static tir::Value const *BuildCallOperands(public_lib::Context *ctx, varbinder::FunctionScope *scope,
                                           tir::CallSite site, tir::Operands arguments,
                                           tir::Value const *receiver = nullptr,
                                           checker::Signature const *arrow = nullptr)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto *source = arrow != nullptr ? arrow : site.target;
    auto fixed = source->FixedParameterCount();
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    inputs.reserve(site.ParameterCount() + static_cast<size_t>(site.HasReceiver()));
    if (receiver != nullptr) {
        inputs.push_back(receiver);
    }
    // A primitive static entry takes the original receiver as its first argument.
    size_t const first = receiver != nullptr && !site.HasReceiver() ? 1U : 0U;
    size_t supplied = 0;
    for (size_t i = first; i < fixed; ++i) {
        if (supplied == arguments.Size()) {
            if (arrow == nullptr && !source->HasRestParameter()) {
                break;  // Ordinary trailing omissions are part of the call layout.
            }
            auto omitted = tir::Constant {checker->GlobalUndefinedType(), std::monostate {}};
            inputs.push_back(allocator->New<tir::Value>(tir::Value {site.origin, omitted}));
            continue;
        }
        auto *argument = arguments[supplied++];
        auto *type = checker::GetCallParameterType(checker, source, i, false);
        if (argument == nullptr || argument->IsSpreadElement() || type == nullptr) {
            return nullptr;
        }
        auto *input = BuildValue(ctx, scope, argument, type);
        if (input == nullptr) {
            return nullptr;
        }
        inputs.push_back(input);
    }
    if (source->HasOpenRest()) {
        auto elements = supplied == arguments.Size() ? tir::Operands {} : arguments.SubSpan(supplied);
        // An arrow receives a single erased array. Validate each expression
        // against the source element type before choosing its storage.
        auto *storage = arrow != nullptr ? checker->CreateArrayType(checker->GlobalAnyType()) : nullptr;
        auto *rest = BuildArray(ctx, scope, site.origin, source->RestContainer(), elements, storage);
        if (rest == nullptr) {
            return nullptr;
        }
        inputs.push_back(rest);
    } else if (supplied != arguments.Size()) {
        return nullptr;
    }
    return allocator->New<tir::Value>(tir::Value {site.origin, tir::Call {site, std::move(inputs)}});
}

static tir::Value const *BuildConstruction(public_lib::Context *context, varbinder::FunctionScope *scope,
                                           ir::NewClassInstanceExpression const *expr)
{
    // BuildValue checked assignability with the source arrow. The
    // constructor must name the actual class allocated at this point.
    auto *view = expr->TsType();
    auto *type = view->IsArrowType() ? expr->GetTypeRef()->TsType() : view;
    auto *target = expr->Signature();
    auto arguments = tir::Operands(expr->GetArguments());
    // Native arrays and String/primitive construction have their own lowering.
    if (!type->IsObjectType() || type->IsStringType() || type->IsResizableArrayType() ||
        type->AsObjectType()->IsBoxedPrimitive() || !HasTypedCallLayout(target, arguments.Size()) ||
        !target->Function()->IsConstructor()) {
        return nullptr;
    }
    if (view->IsArrowType() && !context->GetChecker()->Relation()->IsRuntimeSubtypeOf(type, view)) {
        return nullptr;
    }
    return BuildCallOperands(context, scope, {tir::CallSite::Kind::CONSTRUCT, expr, type, target}, arguments);
}

static tir::Value const *BuildSourceCall(public_lib::Context *context, varbinder::FunctionScope *scope,
                                         tir::SourceCall source)
{
    tir::Value const *receiver = nullptr;
    if (source.site.HasReceiver()) {
        auto *object = source.receiver;
        receiver = object == nullptr ? ReadThis(context, scope, source.site.origin)
                                     : BuildValue(context, scope, object, source.receiverType);
        if (receiver == nullptr) {
            return nullptr;
        }
        if (source.site.origin->IsCallExpression()) {
            auto *call = source.site.origin->AsCallExpression();
            if (auto *entry = tir::PrimitiveEntry(context->GetChecker(), call)) {
                source.site = {tir::CallSite::Kind::STATIC, call, call->TsType(), entry};
            }
        }
    }
    return BuildCallOperands(context, scope, source.site, source.arguments, receiver);
}

static tir::Value const *BuildInvocation(public_lib::Context *context, varbinder::FunctionScope *scope,
                                         ir::CallExpression const *expr)
{
    auto *arrow = expr->ArrowView();
    auto *signature = arrow->ArrowSignature();
    auto arity = signature->InvocationArity();
    if (arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY || !expr->TsType()->IsReferenceType()) {
        return nullptr;
    }
    auto *receiver = BuildValue(context, scope, expr->Callee(), arrow);
    if (receiver == nullptr) {
        return nullptr;
    }
    auto *entry = tir::InvocationEntry(context->GetChecker(), arity);
    tir::CallSite site {tir::CallSite::Kind::VIRTUAL, expr, entry->ReturnType(), entry};
    auto *call = BuildCallOperands(context, scope, site, tir::Operands(expr->Arguments()), receiver, signature);
    return call == nullptr ? nullptr
                           : context->Allocator()->New<tir::Value>(tir::Value {expr, tir::Cast {call, expr->TsType()}});
}

static tir::Value const *BuildCall(public_lib::Context *context, varbinder::FunctionScope *scope,
                                   ir::CallExpression const *call)
{
    if (call->ArrowView() != nullptr) {
        return BuildInvocation(context, scope, call);
    }
    auto *target = call->Signature();
    auto *callee = call->Callee();
    if (!HasTypedCallLayout(target, call->Arguments().size()) || callee->TsType() == nullptr) {
        return nullptr;
    }
    if (call->IsConstructorCall()) {
        return BuildSourceCall(context, scope, tir::SourceCall::From(call));
    }
    if (!callee->TsType()->IsMethodType() ||
        !context->GetChecker()->Relation()->IsIdenticalTo(call->TsType(), target->ReturnType())) {
        return nullptr;
    }
    if (!callee->IsIdentifier()) {
        // A union member can have several selected targets. It still needs
        // dispatch lowering, even if they happen to have identical signatures.
        if (!callee->IsMemberExpression() || callee->AsMemberExpression()->IsComputed() ||
            !callee->AsMemberExpression()->GetComponentTypeMemberAccessors().empty() ||
            target->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
            return nullptr;
        }
    }
    return BuildSourceCall(context, scope, tir::SourceCall::From(call));
}

static std::optional<tir::Field> BuildField(public_lib::Context *context, varbinder::FunctionScope *scope,
                                            ir::MemberExpression const *member)
{
    if (member->IsOptional() || !member->GetComponentTypeMemberAccessors().empty()) {
        return std::nullopt;
    }
    auto *field = member->IsComputed() ? GetTupleField(context->GetChecker(), member) : member->PropVar();
    if (field == nullptr || checker::Checker::IsVariableStatic(field)) {
        return std::nullopt;
    }
    // Bound method groups have no storage.
    auto *slot = tir::FieldStorage(field);
    if (slot == nullptr) {
        return std::nullopt;
    }
    auto *receiver = BuildValue(context, scope, member->Object(), GetMemberReceiverType(member));
    if (receiver == nullptr) {
        return std::nullopt;
    }
    auto *type = member->TsType();
    return tir::Field {receiver, field, type == slot->Id()->Variable()->TsType() ? nullptr : type};
}

static tir::Value const *BuildAccessor(public_lib::Context *context, varbinder::FunctionScope *scope,
                                       ir::MemberExpression const *member,
                                       ir::AssignmentExpression const *assignment = nullptr)
{
    auto *accessors = member->Accessors();
    auto *target = assignment != nullptr ? accessors->Setter() : accessors->Getter();
    if (target == nullptr || member->IsOptional() || !member->GetComponentTypeMemberAccessors().empty()) {
        return nullptr;
    }
    if (!member->IsComputed() && !target->IsExtensionAccessor() &&
        target->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        return nullptr;
    }
    if (assignment == nullptr &&
        !context->GetChecker()->Relation()->IsIdenticalTo(target->ReturnType(), member->TsType())) {
        return nullptr;
    }
    tir::AccessorCall operation(member, target, assignment);
    return BuildSourceCall(context, scope, operation.View());
}

static tir::Value const *BuildArrayAccess(public_lib::Context *context, varbinder::FunctionScope *scope,
                                          ir::MemberExpression const *member, checker::Type const *arrayType)
{
    if (member->IsOptional()) {
        return nullptr;
    }
    auto *receiver = BuildValue(context, scope, member->Object(), arrayType);
    if (receiver == nullptr) {
        return nullptr;
    }
    tir::ArrayAccess access {receiver, arrayType, member->TsType(), tir::ArrayAccess::Length {}};
    if (member->IsComputed()) {
        auto *index = member->Property();
        auto *type = index->TsType();
        if (type == nullptr) {
            return nullptr;
        }
        auto *primitive = context->GetChecker()->MaybeUnboxType(type);
        if (!tir::ArrayAccess::IsIndexType(primitive)) {
            return nullptr;
        }
        auto *input = BuildPrimitiveOperand(context, scope, index, primitive);
        if (input == nullptr) {
            return nullptr;
        }
        access.operation = tir::ArrayAccess::Element {input, member->UncheckedType()};
    }
    return context->Allocator()->New<tir::Value>(tir::Value {member, access});
}

static tir::Value const *BuildMemberRead(public_lib::Context *context, varbinder::FunctionScope *scope,
                                         ir::MemberExpression const *member)
{
    auto *array = member->ReceiverType();
    auto *property = member->Property();
    if (array != nullptr && array->IsArrayType() &&
        (member->IsComputed() || (property->IsIdentifier() && property->AsIdentifier()->Name() == "length"))) {
        return BuildArrayAccess(context, scope, member, array);
    }
    if (member->Accessors() != nullptr) {
        return BuildAccessor(context, scope, member);
    }
    auto field = BuildField(context, scope, member);
    if (!field) {
        return nullptr;
    }
    auto *origin = member->IsComputed() ? property : static_cast<ir::Expression const *>(member);
    return context->Allocator()->New<tir::Value>(tir::Value {origin, *field});
}

static tir::Value const *CopyAssignmentInput(public_lib::Context *context, tir::Value const *value)
{
    if (value == nullptr || !value->Type()->IsBigIntType()) {
        return value;
    }
    auto *checker = context->GetChecker();
    auto *type = checker->GlobalBuiltinBigIntType();
    auto const &constructors = type->ConstructSignatures(checker);
    auto copy = std::find_if(constructors.begin(), constructors.end(), [checker, type](auto *signature) {
        return signature->ArgCount() == 1U && signature->MinArgCount() == 1U && !signature->HasRestParameter() &&
               checker->Relation()->IsIdenticalTo(signature->Params()[0]->TsType(), type);
    });
    if (copy == constructors.end()) {
        return nullptr;
    }
    auto *allocator = context->Allocator();
    ArenaVector<tir::Value const *> inputs({value}, allocator->Adapter());
    tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, value->origin, type, *copy};
    return allocator->New<tir::Value>(tir::Value {value->origin, tir::Call {site, std::move(inputs)}});
}

static std::optional<tir::Statement> BuildStore(public_lib::Context *context, varbinder::FunctionScope *scope,
                                                 ir::AssignmentExpression const *assignment)
{
    if (assignment->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION ||
        !assignment->Left()->IsMemberExpression()) {
        return std::nullopt;
    }
    auto *member = assignment->Left()->AsMemberExpression();
    if (member->Accessors() != nullptr) {
        // Setter emission applies the parameter conversion before copying.
        if (assignment->Right()->TsType()->IsBigIntType()) {
            return std::nullopt;
        }
        auto *call = BuildAccessor(context, scope, member, assignment);
        return call != nullptr ? std::optional<tir::Statement> {tir::Evaluate {call}} : std::nullopt;
    }
    auto field = BuildField(context, scope, member);
    if (!field) {
        return std::nullopt;
    }
    auto *value = CopyAssignmentInput(context, BuildValue(context, scope, assignment->Right(), member->TsType()));
    if (value == nullptr) {
        return std::nullopt;
    }
    return tir::Evaluate {value, *field};
}

static std::optional<tir::Condition> BuildNumericComparison(public_lib::Context *context,
                                                            varbinder::FunctionScope *scope,
                                                            ir::BinaryExpression const *test)
{
    auto *checker = context->GetChecker();
    auto *lhs = checker->MaybeUnboxInRelation(test->Left()->TsType());
    auto *rhs = checker->MaybeUnboxInRelation(test->Right()->TsType());
    if (checker::PrimitiveNumericComparisonType(checker, lhs, rhs) != test->OperationType()) {
        return std::nullopt;
    }
    // Convert each operand to its own primitive width before comparison promotion.
    auto *left = BuildPrimitiveOperand(context, scope, test->Left(), lhs);
    if (left == nullptr) {
        return std::nullopt;
    }
    auto *right = BuildPrimitiveOperand(context, scope, test->Right(), rhs);
    if (right == nullptr) {
        return std::nullopt;
    }
    return tir::Condition {test, tir::NumericComparison {test->OperatorType(), left, right, test->OperationType()}};
}

static std::optional<tir::Condition> BuildCondition(public_lib::Context *context, varbinder::FunctionScope *scope,
                                                    ir::Expression const *test)
{
    using Kind = tir::Condition::Kind;
    auto *checker = context->GetChecker();
    auto const *operand = test;
    auto kind = Kind::BOOLEAN;
    if (test->IsBinaryExpression()) {
        auto const *binary = test->AsBinaryExpression();
        auto const op = binary->OperatorType();
        auto *type = binary->OperationType();
        if (tir::NumericComparison::Supports(op) && type != nullptr &&
            type->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR)) {
            return BuildNumericComparison(context, scope, binary);
        }
        if (op != lexer::TokenType::PUNCTUATOR_STRICT_EQUAL && op != lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL) {
            return std::nullopt;
        }
        if (binary->Left()->IsUndefinedLiteral()) {
            operand = binary->Right();
        } else if (binary->Right()->IsUndefinedLiteral()) {
            operand = binary->Left();
        } else {
            return std::nullopt;
        }
        if (operand->TsType() == nullptr || !operand->TsType()->IsReferenceType() ||
            binary->OperationType() == nullptr || !binary->OperationType()->IsReferenceType()) {
            return std::nullopt;
        }
        kind = op == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ? Kind::IS_UNDEFINED : Kind::IS_NOT_UNDEFINED;
    } else if (test->TsType() == nullptr ||
               (!checker->MaybeUnboxType(test->TsType())->IsBooleanType() && !test->TsType()->IsNeverType())) {
        return std::nullopt;
    }

    auto *value = BuildValue(context, scope, operand, operand->TsType());
    if (value == nullptr) {
        return std::nullopt;
    }
    return tir::Condition {test, tir::Condition::Predicate {kind, value}};
}

static tir::Value const *BuildConditional(public_lib::Context *context, varbinder::FunctionScope *scope,
                                          ir::ConditionalExpression const *expr)
{
    auto condition = BuildCondition(context, scope, expr->Test());
    // LEGACY conditional simplification can leave a statically skipped arm
    // unbound. Keep its treatment of type-known nullish tests on one path.
    if (!condition || checker::TryResolveConditionalTestValue(context->GetChecker(), expr->Test()).has_value()) {
        return nullptr;
    }
    auto *type = expr->TsType();
    auto *consequent = BuildValue(context, scope, expr->Consequent(), type);
    if (consequent == nullptr) {
        return nullptr;
    }
    auto *alternate = BuildValue(context, scope, expr->Alternate(), type);
    if (alternate == nullptr) {
        return nullptr;
    }
    tir::Conditional conditional {*condition, consequent, alternate, type};
    return context->Allocator()->New<tir::Value>(tir::Value {expr, conditional});
}

static tir::Value const *BuildArithmetic(public_lib::Context *context, varbinder::FunctionScope *scope,
                                         ir::BinaryExpression const *expr)
{
    auto *checker = context->GetChecker();
    auto *type = checker->MaybeUnboxType(expr->TsType());
    auto op = expr->OperatorType();
    // Mixed operands still need the promotion chosen by the source checker.
    if (!tir::Arithmetic::Supports(op, type) || expr->OperationType() == nullptr ||
        checker->MaybeUnboxType(expr->OperationType()) != type ||
        checker->MaybeUnboxType(expr->Left()->TsType()) != type ||
        checker->MaybeUnboxType(expr->Right()->TsType()) != type) {
        return nullptr;
    }
    auto *left = BuildValue(context, scope, expr->Left(), expr->TsType());
    if (left == nullptr) {
        return nullptr;
    }
    auto *right = BuildValue(context, scope, expr->Right(), expr->TsType());
    if (right == nullptr) {
        return nullptr;
    }
    return tir::ValueBuilder(context, expr).Binary(op, left, right, expr->TsType());
}

static varbinder::LocalVariable const *LocalSlot(varbinder::FunctionScope *scope, ir::Expression const *expr)
{
    if (!expr->IsIdentifier()) {
        return nullptr;
    }
    // Fields and imported constants can also be represented by LocalVariable.
    auto *variable = expr->Variable();
    if (variable == nullptr || !variable->IsLocalVariable() || variable->LexicalBound() ||
        variable->GetScope() == nullptr ||
        (variable->GetScope() != scope->ParamScope() && variable->GetScope()->EnclosingVariableScope() != scope)) {
        return nullptr;
    }
    return variable->AsLocalVariable();
}

static tir::Value const *BuildLocalWrite(public_lib::Context *context, varbinder::FunctionScope *scope,
                                          ir::Expression const *expr)
{
    auto *update = expr->IsUpdateExpression() ? expr->AsUpdateExpression() : nullptr;
    auto *assignment = update == nullptr ? expr->AsAssignmentExpression() : nullptr;
    auto *target = update != nullptr ? update->Argument() : assignment->Left();
    auto *slot = LocalSlot(scope, target);
    auto *type = target->TsType();
    // A refinement can have a different representation from its storage.
    if (slot == nullptr || type == nullptr || type != slot->TsType() || expr->TsType() != type || type->IsBigIntType()) {
        return nullptr;
    }
    auto *allocator = context->Allocator();
    auto *width = context->GetChecker()->MaybeUnboxType(type);
    auto op = update != nullptr ? update->OperatorType() : assignment->OperatorType();
    tir::Value const *input = nullptr;
    if (assignment != nullptr) {
        if (assignment->Right()->TsType() != type) {
            return nullptr;
        }
        input = BuildValue(context, scope, assignment->Right(), type);
        if (input == nullptr) {
            return nullptr;
        }
    }
    if (op != lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        op = tir::Arithmetic::UpdateOperator(op);
        if (!tir::Arithmetic::Supports(op, width) || (assignment != nullptr && assignment->OperationType() != type)) {
            return nullptr;
        }
        if (update != nullptr) {
            tir::Constant one {type, int64_t {1}};
            if (width->IsFloatType() || width->IsDoubleType()) {
                one.data = 1.0;
            }
            input = allocator->New<tir::Value>(tir::Value {expr, one});
        }
        auto *left = tir::ValueBuilder(context, target).Read(slot);
        input = tir::ValueBuilder(context, expr).Binary(op, left, input, type);
    }
    bool const postfix = update != nullptr && !update->IsPrefix() && !expr->Parent()->IsExpressionStatement();
    return allocator->New<tir::Value>(tir::Value {expr, tir::LocalWrite {slot, input, postfix}});
}

static tir::Value const *BuildValue(public_lib::Context *context, varbinder::FunctionScope *scope,
                                    ir::Expression const *expr, checker::Type const *expected)
{
    if (expr == nullptr || expr->TsType() == nullptr) {
        return nullptr;
    }
    auto *relation = context->GetChecker()->Relation();
    if (!relation->IsSubtypeOf(expr->TsType(), expected)) {
        // Numeric promotions and enum conversions still require their source lowering.
        return nullptr;
    }
    if (expr->IsAssignmentExpression() || expr->IsUpdateExpression()) {
        return BuildLocalWrite(context, scope, expr);
    }
    if (expr->IsArrayExpression()) {
        return BuildArray(context, scope, expr, expr->TsType(), tir::Operands(expr->AsArrayExpression()->Elements()));
    }
    if (expr->IsLiteral()) {
        return BuildLiteral(context, expr);
    }
    if (expr->IsCallExpression()) {
        return BuildCall(context, scope, expr->AsCallExpression());
    }
    if (expr->IsNewClassInstanceExpression()) {
        return BuildConstruction(context, scope, expr->AsNewClassInstanceExpression());
    }
    if (expr->IsMemberExpression()) {
        return BuildMemberRead(context, scope, expr->AsMemberExpression());
    }
    // A bound super method captures this. Its invoke entry is responsible
    // for direct dispatch to the selected base method.
    if (expr->IsThisExpression() || expr->IsSuperExpression()) {
        return ReadThis(context, scope, expr);
    }
    if (expr->IsConditionalExpression()) {
        return BuildConditional(context, scope, expr->AsConditionalExpression());
    }
    if (expr->IsBinaryExpression()) {
        return BuildArithmetic(context, scope, expr->AsBinaryExpression());
    }
    auto *slot = LocalSlot(scope, expr);
    if (slot == nullptr || !relation->IsSubtypeOf(expr->TsType(), slot->TsType())) {
        return nullptr;
    }
    auto *refinement = expr->TsType() == slot->TsType() ? nullptr : expr->TsType();
    return tir::ValueBuilder(context, expr).Read(slot, refinement);
}

static bool BuildStatement(public_lib::Context *ctx, ir::ScriptFunction *function, tir::Block &block,
                           ir::Statement *statement);

static bool BuildBranch(public_lib::Context *ctx, ir::ScriptFunction *function, tir::Block &block,
                        ir::IfStatement *statement)
{
    auto condition = BuildCondition(ctx, function->Scope(), statement->Test());
    if (!condition || condition->NeverCompletes()) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    tir::Block consequent {block.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    tir::Block alternate {block.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    if (!BuildStatement(ctx, function, consequent, statement->Consequent()) ||
        (statement->Alternate() != nullptr && !BuildStatement(ctx, function, alternate, statement->Alternate()))) {
        return false;
    }
    block.statements.emplace_back(
        allocator->New<tir::If>(tir::If {*condition, std::move(consequent), std::move(alternate)}));
    return true;
}

static bool BuildStatement(public_lib::Context *ctx, ir::ScriptFunction *function, tir::Block &block,
                           ir::Statement *statement)
{
    if (statement->IsBlockStatement()) {
        auto *source = statement->AsBlockStatement();
        if (source != function->Body()) {
            block.scope = source->Scope();
            if (block.scope == nullptr) {
                return false;
            }
        }
        for (auto *child : source->Statements()) {
            if (child->IsBlockStatement() || !BuildStatement(ctx, function, block, child)) {
                return false;
            }
        }
        return true;
    }
    if (statement->IsIfStatement()) {
        return BuildBranch(ctx, function, block, statement->AsIfStatement());
    }
    auto *scope = function->Scope();
    if (statement->IsReturnStatement()) {
        auto *argument = statement->AsReturnStatement()->Argument();
        auto *type = function->Signature()->ReturnType();
        auto *result = BuildValue(ctx, scope, argument, type);
        if (result == nullptr && (argument != nullptr || (!type->IsVoidType() && !type->IsUndefinedType()))) {
            return false;
        }
        block.statements.emplace_back(tir::Return {statement, result});
        return true;
    }
    if (statement->IsThrowStatement()) {
        auto *argument = statement->AsThrowStatement()->Argument();
        auto *thrown = BuildValue(ctx, scope, argument, ctx->GetChecker()->GlobalBuiltinThrowableType());
        if (thrown == nullptr) {
            return false;
        }
        block.statements.emplace_back(tir::Throw {statement, thrown});
        return true;
    }
    if (statement->IsExpressionStatement()) {
        auto *expr = statement->AsExpressionStatement()->GetExpression();
        if (expr->IsAssignmentExpression() && expr->AsAssignmentExpression()->Left()->IsMemberExpression()) {
            auto store = BuildStore(ctx, scope, expr->AsAssignmentExpression());
            if (!store) {
                return false;
            }
            block.statements.push_back(*store);
            return true;
        }
        auto *value = BuildValue(ctx, scope, expr, expr->TsType());
        if (value == nullptr) {
            return false;
        }
        block.statements.emplace_back(tir::Evaluate {value});
        return true;
    }
    if (!statement->IsVariableDeclaration()) {
        return false;
    }
    for (auto *decl : statement->AsVariableDeclaration()->Declarators()) {
        auto *slot = decl->Id()->Variable();
        if (!decl->Id()->IsIdentifier() || slot == nullptr || !slot->IsLocalVariable() ||
            slot->GetScope() != block.scope) {
            return false;
        }
        auto *value = BuildValue(ctx, scope, decl->Init(), slot->TsType());
        if (value == nullptr) {
            return false;
        }
        block.statements.emplace_back(tir::Evaluate {value, slot->AsLocalVariable()});
    }
    return true;
}

static bool BuildInitializers(public_lib::Context *ctx, ir::ScriptFunction *function, tir::Block &code)
{
    auto *owner = function->Signature()->Owner()->GetDeclNode()->AsClassDefinition();
    for (auto *node : owner->Body()) {
        if (!node->IsClassProperty() || node->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }
        auto *field = node->AsClassProperty();
        if (field->TsType() == nullptr) {
            return false;
        }
        auto *value = BuildValue(ctx, function->Scope(), field->Value(), field->TsType());
        if (field->Value() != nullptr && value == nullptr) {
            return false;
        }
        code.statements.emplace_back(tir::InitializeField {field, value});
    }
    return true;
}

static bool BuildConstructor(public_lib::Context *ctx, ir::ScriptFunction *function, tir::Block &code)
{
    auto *body = function->Body()->AsBlockStatement();
    auto plan = tir::PlanConstructor(ctx->GetChecker(), function, body);
    if (auto *base = plan.implicitBase) {
        auto *self = ReadThis(ctx, function->Scope(), function);
        if (!HasTypedCallLayout(base, 0) || self == nullptr) {
            return false;
        }
        auto *call = BuildCallOperands(ctx, function->Scope(),
                                       {tir::CallSite::Kind::DIRECT, function, base->ReturnType(), base}, {}, self);
        if (call == nullptr) {
            return false;
        }
        code.statements.emplace_back(tir::Evaluate {call});
    }
    auto const &statements = body->Statements();
    for (size_t i = 0; i <= statements.size(); ++i) {
        if (plan.fieldIndex == i && !BuildInitializers(ctx, function, code)) {
            return false;
        }
        if (i < statements.size() &&
            (statements[i]->IsBlockStatement() || !BuildStatement(ctx, function, code, statements[i]))) {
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
    auto *self = ReadThis(ctx, function->Scope(), field);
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
    auto *self = ReadThis(ctx, function->Scope(), function);
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (self == nullptr ||
        (function->Signature()->Owner()->SuperType() != nullptr &&
         ctx->GetChecker()->ImplicitSuperConstructor(function) == nullptr) ||
        !BuildConstructor(ctx, function, code)) {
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

// Convert only complete bodies before any lowering can rewrite their operands.
// A body with unsupported operations stays with the AST pipeline as a whole.
static std::optional<tir::Block> TryBuildBody(public_lib::Context *context, ir::ScriptFunction *function)
{
    auto *block = function->Body();
    if (block == nullptr || !block->IsBlockStatement() || function->IsStaticBlock() || function->IsArrow() ||
        function->IsDeclaredAsync() || function->Signature() == nullptr || !context->ShouldEmit(function)) {
        return std::nullopt;
    }
    auto *owner = function->Signature()->Owner()->GetDeclNode();
    if (!owner->IsClassDefinition() || owner->AsClassDefinition()->IsLocal()) {
        return std::nullopt;
    }
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(context->Allocator()->Adapter())};
    bool built = function->IsConstructor() ? BuildConstructor(context, function, code)
                                           : BuildStatement(context, function, code, block->AsBlockStatement());
    if (!built) {
        return std::nullopt;
    }
    auto *resultType = function->Signature()->ReturnType();
    if (!code.FallsThrough() || resultType->IsVoidType() || resultType->IsUndefinedType()) {
        return code;
    }
    return std::nullopt;
}

void BuildTypedBody(public_lib::Context *context, ir::ScriptFunction *function)
{
    if (auto code = TryBuildBody(context, function)) {
        tir::InstallBody(context, function, std::move(*code));
    }
}

static bool AddCallPrefix(public_lib::Context *ctx, CallPrefix const &prefix, tir::Value const *&value,
                          std::vector<varbinder::LocalVariable *> &slots)
{
    auto *call = std::get_if<tir::Call>(&value->operation);
    if (call == nullptr || call->site.kind != tir::CallSite::Kind::STATIC ||
        call->site.target != prefix.call->Signature() || prefix.inputs.empty()) {
        return false;
    }
    auto *target = call->site.target->Function();
    auto *program = target->Scope() == nullptr ? nullptr : target->Scope()->DeclaringProgram();
    if (program == nullptr || target->Body() != nullptr || ctx->IsCompilationInput(program) ||
        !program->GetImportInfo().ReferencesABC()) {
        return false;
    }

    auto *allocator = ctx->Allocator();
    bool first = slots.empty();
    if (!first && slots.size() != prefix.inputs.size()) {
        return false;
    }
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    auto *relation = ctx->GetChecker()->Relation();
    for (auto const &[type, input] : prefix.inputs) {
        if (input == nullptr || type == nullptr || type->IsVoidType() ||
            !relation->IsIdenticalTo(input->Type(), type)) {
            return false;
        }
        if (first) {
            auto *decl = allocator->New<varbinder::ParameterDecl>(util::StringView {});
            auto *slot = allocator->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
            slot->SetScope(target->Scope()->ParamScope());
            slot->SetTsType(type);
            slots.push_back(slot);
        } else if (!relation->IsIdenticalTo(type, slots[inputs.size()]->TsType())) {
            return false;
        }
        inputs.push_back(input);
    }
    inputs.insert(inputs.end(), call->inputs.begin(), call->inputs.end());
    auto site = call->site;
    site.target = tir::PrependParameters(site.target, {slots.data(), slots.size()});
    value = allocator->New<tir::Value>(tir::Value {value->origin, tir::Call {site, std::move(inputs)}});
    return true;
}

static tir::Value const **StatementOperand(tir::Statement &statement)
{
    if (auto *ret = std::get_if<tir::Return>(&statement)) {
        return &ret->value;
    }
    if (auto *eval = std::get_if<tir::Evaluate>(&statement)) {
        return &eval->value;
    }
    return nullptr;
}

using RequestedCalls = std::unordered_map<ir::AstNode const *, CallPrefix const *>;
using EntryParameters = decltype(public_lib::Context::externalParameters);

static bool CheckImportedCalls(public_lib::Context *context, EntryParameters const &entries,
                               RequestedCalls const &requested)
{
    // A plugin can change a slot even on a call with no supplied operands.
    // For example, an omitted callback can occupy Function2 in the binary
    // while the published declaration describes a Function0. Check every
    // imported target in the group against the provider before committing.
    auto *imports = context->parser->GetImportPathManager();
    std::unordered_set<ir::ScriptFunction const *> checked;
    auto supported = [&](ir::CallExpression const *call) {
        auto *signature = call->Signature();
        if (signature == nullptr || !signature->HasFunction()) {
            return false;
        }
        auto *target = signature->Function();
        auto it = entries.find(target);
        if ((it != entries.end()) != (requested.count(call) != 0)) {
            return false;
        }
        if (!checked.insert(target).second) {
            return true;
        }
        if (target->Scope() == nullptr || target->Signature() == nullptr) {
            return false;
        }
        auto *owner = target->Scope()->DeclaringProgram();
        if (owner == nullptr || !owner->GetImportInfo().ReferencesABC()) {
            return it == entries.end();
        }
        auto *file = imports->GetAbcFile(owner->GetImportInfo());
        // Use the declaration for the binary result, even if a generic
        // substitution makes the source call return a narrower type.
        auto *entry = target->Signature();
        if (it != entries.end()) {
            auto const &slots = it->second;
            entry = tir::PrependParameters(entry, {slots.data(), slots.size()});
        }
        return file != nullptr && HasStaticEntry(*file, entry);
    };
    return ProgramsToBeEmittedSelector::Apply(context, [&](parser::Program *program) {
        return !program->Ast()->IsAnyChild([&](ir::AstNode const *node) {
            // Only direct calls are covered here. Member accesses, closures
            // and class definitions can also consume changed callback slots
            // through fields, method references and override contracts.
            if (node->IsClassDefinition()) {
                return !node->AsClassDefinition()->IsGlobal();
            }
            if (node->IsIdentifier() && node->AsIdentifier()->IsReference()) {
                auto *type = node->AsIdentifier()->TsType();
                return type != nullptr && type->IsArrowType();
            }
            return node->IsMemberExpression() || node->IsNewClassInstanceExpression() ||
                   node->IsArrowFunctionExpression() || (node->IsCallExpression() && !supported(node->AsCallExpression()));
        });
    });
}

bool AdaptExternalCalls(public_lib::Context *context, Span<CallPrefix const> calls)
{
    if (context->state != ES2PANDA_STATE_CHECKED || calls.Empty() || !context->externalParameters.empty()) {
        return false;
    }
    // Stage complete bodies. A rejected batch must leave every source body
    // and every imported signature available for ordinary lowering.
    EntryParameters entries;
    std::unordered_map<ir::ScriptFunction *, tir::Block> bodies;
    RequestedCalls requested;
    for (auto const &prefix : calls) {
        if (prefix.caller == nullptr || prefix.call == nullptr || prefix.call->Signature() == nullptr ||
            !prefix.call->Signature()->HasFunction() || !requested.emplace(prefix.call, &prefix).second) {
            return false;
        }
        if (bodies.count(prefix.caller) == 0) {
            auto code = TryBuildBody(context, prefix.caller);
            if (!code) {
                return false;
            }
            bodies.emplace(prefix.caller, std::move(*code));
        }
    }

    size_t adapted = 0;
    for (auto &[function, code] : bodies) {
        for (auto &statement : code.statements) {
            auto **value = StatementOperand(statement);
            if (value == nullptr || *value == nullptr) {
                continue;
            }
            auto it = requested.find((*value)->origin);
            if (it == requested.end()) {
                continue;
            }
            auto const &prefix = *it->second;
            if (prefix.caller != function ||
                !AddCallPrefix(context, prefix, *value, entries[prefix.call->Signature()->Function()])) {
                return false;
            }
            ++adapted;
        }
    }
    if (adapted != calls.Size()) {
        return false;
    }

    if (!CheckImportedCalls(context, entries, requested)) {
        return false;
    }

    context->externalParameters = std::move(entries);
    for (auto &[function, code] : bodies) {
        auto *source = function->Body()->AsBlockStatement();
        context->bodies.emplace(function, context->Allocator()->New<tir::Body>(tir::Body {source, std::move(code)}));
    }
    return true;
}

bool BuildTypedBodies::Perform()
{
    auto *context = Context();
    for (auto *scope : context->parserProgram->Binder()->FunctionScopes()) {
        auto *function = scope->Node()->AsScriptFunction();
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
