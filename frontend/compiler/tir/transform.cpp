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
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/tir/transform.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "parser/parser.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_set>
#include <variant>

namespace ark::es2panda::compiler {

bool FunctionBody::ReturnIf(tir::Value const *condition, tir::Value const *value) const
{
    if (condition == nullptr || value == nullptr ||
        !ctx->GetChecker()->MaybeUnboxType(condition->Type())->IsBooleanType() ||
        !ctx->GetChecker()->Relation()->IsSubtypeOf(value->Type(), ctx->GetChecker()->MaybeBoxType(result))) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    tir::Condition test {condition->origin, tir::Condition::Predicate {tir::Condition::Kind::TRUTHY, condition}};
    tir::Block yes {code_.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    yes.statements.emplace_back(tir::Return {value->origin, value});
    tir::Block no {code_.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    code_.statements.emplace_back(allocator->New<tir::If>(tir::If {test, std::move(yes), std::move(no)}));
    return true;
}

bool DeferredClosure::Install(public_lib::Context *ctx)
{
    auto *argument = std::get_if<Argument>(&destination);
    if (argument != nullptr && std::holds_alternative<ir::CallExpression *>(argument->call)) {
        auto *source = std::get<ir::CallExpression *>(argument->call);
        return InstallCallback(ctx, closure, std::move(code), source->Arguments()[argument->index]);
    }
    tir::ValueBuilder values(ctx, closure.source);
    std::vector<tir::Value const *> captures;
    for (auto const &entry : closure.captures) {
        captures.push_back(entry.binding.ReadStorage(values));
    }
    auto *operand = CommitClosure(ctx, closure, std::move(code), {captures.data(), captures.size()});
    if (operand == nullptr) {
        return false;
    }
    if (argument == nullptr) {
        auto *value = std::get<tir::Value *>(destination);
        ES2PANDA_ASSERT(std::holds_alternative<tir::ClosureAllocation>(value->operation));
        value->operation = operand->operation;
        return true;
    }
    if (argument->edit.wrap) {
        operand = argument->edit.wrap(operand, closure.physical);
        if (operand == nullptr) {
            return false;
        }
    }
    std::get<tir::Call *>(argument->call)->inputs[argument->index] = operand;
    return true;
}

static bool BindCallback(checker::TypeRelation *relation, tir::EntryLayout &layout, size_t index, checker::Type *type)
{
    if (auto *slot = layout.CallbackSlot(index)) {
        return relation->IsIdenticalTo(type, slot);
    }
    layout.callbacks.emplace_back(index, type);
    return true;
}

static bool CanProjectCallback(checker::Signature const *signature, size_t leading)
{
    return !signature->IsExtensionFunction() && !signature->HasRestParameter() && signature->TypeParams().empty() &&
           signature->InvocationArity() + leading < checker::GlobalTypesHolder::FUNCTION_N_ARITY;
}

static checker::Type *ProjectCallbackSlot(checker::Checker *checker, checker::Type *type, size_t leading,
                                          tir::EntryLayout const *implementation = nullptr)
{
    auto *arrow = PresentCallbackArrow(checker, type);
    if (arrow == nullptr || !CanProjectCallback(arrow->ArrowSignature(), leading)) {
        return nullptr;
    }
    auto *signature = arrow->ArrowSignature();
    // An owned body needs the exact physical arrow for invocation. Imported
    // generic declarations have one erased slot shared by all applied calls.
    checker::Type *slot;
    if (implementation == nullptr) {
        slot = tir::InvocationInterface(checker, signature->InvocationArity() + leading);
    } else {
        slot = checker->CreateArrowType(
            tir::PrependParameters(signature, {implementation->leading.data(), implementation->leading.size()}));
    }
    auto *undefined = checker->GlobalUndefinedType();
    return checker->Relation()->IsSubtypeOf(undefined, type) ? checker::CreateUnionType(checker, {slot, undefined})
                                                             : slot;
}

static bool QueueClosure(public_lib::Context *ctx, PreparedClosure &&prepared, PlannedCalls &calls,
                         DeferredClosure::Destination destination)
{
    auto *argument = std::get_if<DeferredClosure::Argument>(&destination);
    tir::Block code {prepared.implementation->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (argument != nullptr && argument->edit.thunk != nullptr) {
        if (!BuildThunkBody(ctx, prepared, code, calls)) {
            return false;
        }
    } else {
        auto *source = prepared.source->AsArrowFunctionExpression()->Function();
        FunctionBody::Transform const identity;
        auto const &transform = argument != nullptr ? argument->edit.transform : identity;
        if (!BuildAdaptedBody(ctx, source, code, calls, prepared.bodyInputs, transform, &prepared)) {
            return false;
        }
    }
    if (code.FallsThrough()) {
        return false;
    }
    calls.closures.emplace_back(DeferredClosure {std::move(prepared), std::move(code), destination});
    return true;
}

static std::optional<PreparedClosure> PrepareNestedClosure(
    public_lib::Context *ctx, PlannedCalls const &calls, ir::ArrowFunctionExpression const *source,
    Span<checker::Type *const> leadingTypes, LocalBindings const *outer, Span<varbinder::LocalVariable *const> inputs,
    ir::ScriptFunction const *enclosing = nullptr, varbinder::LocalVariable *receiver = nullptr)
{
    if (calls.capturesInputs.count(source->Function()) == 0) {
        inputs = {};
    } else if (inputs.Empty()) {
        return std::nullopt;
    }
    return PrepareClosure(ctx, source, leadingTypes, outer, inputs, enclosing, receiver);
}

tir::Value const *PlannedCalls::BuildClosure(public_lib::Context *ctx, ir::ArrowFunctionExpression const *source,
                                             LocalBindings const *outer, Span<varbinder::LocalVariable *const> inputs,
                                             ir::ScriptFunction const *enclosing, varbinder::LocalVariable *receiver)
{
    auto prepared = PrepareNestedClosure(ctx, *this, source, {}, outer, inputs, enclosing, receiver);
    if (!prepared || !ctx->GetChecker()->Relation()->IsSubtypeOf(prepared->physical, source->TsType())) {
        return nullptr;
    }
    auto *value = ctx->Allocator()->New<tir::Value>(tir::Value {source, tir::ClosureAllocation {source->TsType()}});
    return QueueClosure(ctx, std::move(*prepared), *this, value) ? value : nullptr;
}

bool PlannedCalls::InstallClosures(public_lib::Context *context, EntryParameters const &entries)
{
    for (auto &item : closures) {
        ir::AstNode const *origin;
        if (auto *closure = std::get_if<DeferredClosure>(&item)) {
            if (closure->Install(context)) {
                continue;
            }
            origin = closure->closure.source;
        } else {
            auto &reference = std::get<DeferredMethodReference>(item);
            origin = reference.value->origin;
            auto layout = entries.find(reference.target->Function());
            auto *allocation =
                BuildMethodReference(context, reference.program, origin->AsExpression(), reference.target,
                                     reference.receiver, layout == entries.end() ? nullptr : layout->second);
            if (allocation != nullptr) {
                reference.value->operation = allocation->operation;
                continue;
            }
        }
        if (!context->GetChecker()->IsAnyError()) {
            context->GetChecker()->LogError(diagnostic::POSTCOND_FAILED, {"typed closure"}, origin->Start());
        }
        return false;
    }
    return true;
}

static bool PrepareCallback(public_lib::Context *ctx, CallbackArgument const &arg, ir::Expression *expr,
                            PlannedCall const &plan, size_t inputIndex, checker::Type *slot, PlannedCalls &calls)
{
    auto bindings = calls.bindings.find(plan.caller);
    auto *outer = bindings == calls.bindings.end() ? nullptr : &bindings->second;
    if (arg.leading.empty() ? !arg.wrap : !arg.transform) {
        return false;
    }
    std::optional<PreparedClosure> prepared;
    if (arg.thunk != nullptr && outer != nullptr) {
        prepared = PrepareThunk(ctx, expr, arg.thunk, *outer);
    } else if (arg.thunk == nullptr && expr->IsArrowFunctionExpression()) {
        auto *source = expr->AsArrowFunctionExpression();
        prepared =
            PrepareNestedClosure(ctx, calls, source, {arg.leading.data(), arg.leading.size()}, outer, plan.leading);
    }
    if (!prepared) {
        return false;
    }
    if (arg.thunk == nullptr) {
        auto *relation = ctx->GetChecker()->Relation();
        auto *physical = prepared->physical;
        if (arg.leading.empty() && !relation->IsIdenticalTo(physical, expr->TsType())) {
            return false;
        }
        if (!relation->IsRuntimeSubtypeOf(physical, slot) ||
            ((arg.leading.empty() || PresentCallbackArrow(ctx->GetChecker(), slot) != nullptr) &&
             !relation->IsSubtypeOf(physical, slot))) {
            return false;
        }
    }

    return QueueClosure(ctx, std::move(*prepared), calls, DeferredClosure::Argument {plan.call, inputIndex, arg});
}

using EntryParameters = decltype(public_lib::Context::entryLayouts);

static tir::EntryLayout &LayoutFor(public_lib::Context *ctx, EntryParameters &entries, ir::ScriptFunction const *target)
{
    auto *&layout = entries[target];
    if (layout == nullptr) {
        auto *allocator = ctx->Allocator();
        layout = allocator->New<tir::EntryLayout>(
            tir::EntryLayout {ArenaVector<varbinder::LocalVariable *>(allocator->Adapter()),
                              ArenaVector<std::pair<size_t, checker::Type *>>(allocator->Adapter())});
    }
    return *layout;
}

template <class Parameters>
static bool MatchesPrefix(checker::TypeRelation *relation, Parameters const &parameters,
                          Span<checker::Type *const> types)
{
    return types.Size() <= parameters.size() &&
           std::equal(types.begin(), types.end(), parameters.begin(), [relation](auto *type, auto *param) {
               return type != nullptr && relation->IsIdenticalTo(type, param->TsType());
           });
}

static bool BindLeading(public_lib::Context *ctx, tir::EntryLayout &layout, ir::ScriptFunction const *target,
                        Span<checker::Type *const> types)
{
    if (!layout.leading.empty()) {
        return layout.leading.size() == types.Size() &&
               MatchesPrefix(ctx->GetChecker()->Relation(), layout.leading, types);
    }
    auto *allocator = ctx->Allocator();
    for (auto *type : types) {
        if (type == nullptr || type->IsVoidType()) {
            return false;
        }
        auto *decl = allocator->New<varbinder::ParameterDecl>(util::StringView {});
        auto *slot = allocator->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
        slot->SetScope(target->Scope()->ParamScope());
        slot->SetTsType(type);
        layout.leading.push_back(slot);
    }
    return true;
}

static bool IsStaticEntry(ir::ScriptFunction const *function)
{
    auto *signature = function->Signature();
    return signature != nullptr && signature->HasSignatureFlag(checker::SignatureFlags::STATIC) &&
           !signature->HasRestParameter() && !function->IsDeclaredAsync() && signature->ReturnType() != nullptr;
}

static bool IsDeclaredStaticEntry(ir::ScriptFunction const *function)
{
    // A provider can still need its body to infer the published result.
    return function->ReturnTypeAnnotation() != nullptr && IsStaticEntry(function);
}

static bool IsExternalStatic(public_lib::Context *ctx, ir::ScriptFunction const *function)
{
    auto *owner = function->Scope() == nullptr ? nullptr : function->Scope()->DeclaringProgram();
    return owner != nullptr && !ctx->IsCompilationInput(owner) && IsDeclaredStaticEntry(function) &&
           function->Signature()->TypeParams().empty();
}

using Bodies = std::unordered_map<ir::ScriptFunction *, tir::Block>;

static bool PrepareFunction(public_lib::Context *ctx, FunctionAdaptation const &edit, EntryParameters &entries,
                            Bodies &bodies, PlannedCalls &calls)
{
    auto *function = edit.function;
    if (function == nullptr || !edit.transform || edit.leading.empty() || !IsStaticEntry(function) ||
        function->Body() == nullptr || !function->Body()->IsBlockStatement() || function->IsArrow() ||
        function->IsConstructor() || function->IsOverload() || ctx->bodies.count(function) != 0 ||
        entries.count(function) != 0) {
        return false;
    }
    auto *signature = function->Signature();
    auto *owner = signature->Owner();
    auto *binding = signature->OwnerVar();
    // Changing a virtual or overloaded declaration requires checking the
    // projections of every related entry for collisions first.
    if (owner == nullptr || owner->GetDeclNode() == nullptr || !owner->GetDeclNode()->IsClassDefinition() ||
        !owner->GetDeclNode()->AsClassDefinition()->IsGlobal() || binding == nullptr || binding->TsType() == nullptr ||
        !binding->TsType()->IsMethodType() || binding->TsType()->AsMethodType()->CallSignatures().size() != 1U ||
        !ctx->ShouldEmit(function)) {
        return false;
    }
    auto &layout = LayoutFor(ctx, entries, function);
    if (!BindLeading(ctx, layout, function, {edit.leading.data(), edit.leading.size()})) {
        return false;
    }
    auto *checker = ctx->GetChecker();
    for (auto index : edit.callbackSlots) {
        if (index >= signature->ArgCount() || index >= function->Params().size() ||
            layout.CallbackSlot(index) != nullptr) {
            return false;
        }
        auto *slot = ProjectCallbackSlot(checker, signature->Params()[index]->TsType(), layout.leading.size(), &layout);
        if (slot == nullptr) {
            return false;
        }
        layout.callbacks.emplace_back(index, slot);
    }
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (!BuildAdaptedBody(ctx, function, code, calls, {layout.leading.data(), layout.leading.size()}, edit.transform,
                          nullptr, &layout) ||
        code.FallsThrough()) {
        return false;
    }
    bodies.emplace(function, std::move(code));
    return true;
}

static bool PrepareReference(public_lib::Context *ctx, EntryParameters &entries, ReferenceArgument const &site,
                             PlannedCalls &calls)
{
    auto *call = site.call;
    auto const &arg = site.callback;
    auto *signature = call->Signature();
    if (signature == nullptr || !signature->HasFunction() || !IsExternalStatic(ctx, signature->Function()) ||
        arg.wrap || arg.leading.empty() || arg.index >= signature->ArgCount() ||
        arg.index >= call->Arguments().size()) {
        return false;
    }
    auto *formal = signature->Params()[arg.index]->TsType();
    auto *argument = call->Arguments()[arg.index];
    auto *actual = argument == nullptr ? nullptr : argument->TsType();
    auto *checker = ctx->GetChecker();
    if (actual == nullptr || !actual->IsArrowType() || !formal->IsArrowType() ||
        !checker->Relation()->IsSubtypeOf(actual, formal)) {
        return false;
    }

    auto *selected = actual->AsArrowType()->ArrowSignature();
    auto *expected = formal->AsArrowType()->ArrowSignature();
    auto &consumer = LayoutFor(ctx, entries, signature->Function());
    if (!consumer.leading.empty() || selected->InvocationArity() != expected->InvocationArity() ||
        expected->InvocationArity() + arg.leading.size() >= checker::GlobalTypesHolder::FUNCTION_N_ARITY) {
        return false;
    }
    // Project the consumer's declared slot. A wider parameter accepted by a
    // particular argument must never specialize the public entry.
    auto bind = [&](auto *physical, auto leading) {
        auto *slot = checker->CreateArrowType(tir::PrependParameters(expected, leading));
        return checker->Relation()->IsSubtypeOf(physical, slot) &&
               BindCallback(checker->Relation(), consumer, arg.index, slot);
    };
    Span<checker::Type *const> types {arg.leading.data(), arg.leading.size()};
    if (arg.transform) {
        if (!argument->IsArrowFunctionExpression()) {
            return false;
        }
        auto closure = PrepareNestedClosure(ctx, calls, argument->AsArrowFunctionExpression(), types, nullptr, {});
        return closure && bind(closure->physical, closure->bodyInputs) &&
               QueueClosure(ctx, std::move(*closure), calls, DeferredClosure::Argument {call, arg.index, arg});
    }
    auto *binding = selected->OwnerVar();
    if (binding == nullptr || binding->Declaration() == nullptr ||
        !binding->Declaration()->Node()->IsMethodDefinition()) {
        return false;
    }
    auto *target = binding->Declaration()->Node()->AsMethodDefinition()->Function();
    // A reference to an owned function must reuse the layout of its
    // implementation. Only a dependency can be projected from a declaration.
    if (target == signature->Function() || (entries.count(target) == 0 && !IsExternalStatic(ctx, target))) {
        return false;
    }
    auto &ref = LayoutFor(ctx, entries, target);
    return ref.callbacks.empty() && BindLeading(ctx, ref, target, types) &&
           bind(checker->CreateArrowType(ref.Apply(selected)),
                Span<varbinder::LocalVariable *const> {ref.leading.data(), ref.leading.size()});
}

static checker::Type *ResolveCallbackSlot(checker::Checker *checker, tir::EntryLayout &layout,
                                          checker::Signature const *signature, CallbackArgument const &arg, bool owned)
{
    if (arg.leading.empty()) {
        // Caching preserves the checked arrow. The applied parameter may also
        // accept other values, as in (() => T) | T.
        return signature->Params()[arg.index]->TsType();
    }
    auto *declaration = signature->Function()->Signature()->Params()[arg.index]->TsType();
    auto *relation = checker->Relation();
    if (!owned) {
        auto *slot = ProjectCallbackSlot(checker, declaration, arg.leading.size());
        return slot != nullptr && BindCallback(relation, layout, arg.index, slot) ? slot : nullptr;
    }
    // A caller cannot change the callback prefix chosen by the implementation.
    auto *slot = layout.CallbackSlot(arg.index);
    if (PresentCallbackArrow(checker, slot) == nullptr || arg.leading.size() != layout.leading.size() ||
        !relation->IsIdenticalTo(declaration, signature->Params()[arg.index]->TsType()) ||
        !MatchesPrefix(relation, layout.leading, Span<checker::Type *const>(arg.leading))) {
        return nullptr;
    }
    return slot;
}

static bool PrepareCall(public_lib::Context *ctx, PlannedCall const &plan, EntryParameters &entries,
                        PlannedCalls &calls)
{
    auto const &edit = *plan.edit;
    auto &call = *plan.call;
    auto inputs = edit.inputs ? edit.inputs(plan.leading) : CallAdaptation::Inputs {};
    auto *expr = edit.call;
    // A closure receives the same leading arguments as a static entry,
    // immediately after its receiver. Convert visible arguments against
    // the source signature, then validate the added ones against the entry.
    auto *arrow = expr->ArrowView();
    auto offset = arrow == nullptr ? 0U : 1U;
    std::vector<checker::Type *> leading;
    call.inputs.insert(call.inputs.begin() + offset, inputs.size(), nullptr);
    for (auto const &[type, input] : inputs) {
        if (input == nullptr || type == nullptr || !ctx->GetChecker()->Relation()->IsIdenticalTo(input->Type(), type)) {
            return false;
        }
        call.inputs[offset + leading.size()] = input;
        leading.push_back(type);
    }
    if (arrow != nullptr) {
        auto *receiver = call.inputs.front()->Type();
        if (inputs.empty() || !receiver->IsArrowType()) {
            return false;
        }
        auto *physical = receiver->AsArrowType()->ArrowSignature();
        return physical->InvocationArity() == arrow->ArrowSignature()->InvocationArity() + leading.size() &&
               MatchesPrefix(ctx->GetChecker()->Relation(), physical->Params(), Span<checker::Type *const>(leading));
    }
    auto *signature = expr->Signature();
    if (signature == nullptr || !signature->HasFunction() || (inputs.empty() && edit.callbacks.empty())) {
        return false;
    }
    auto *target = signature->Function();
    auto *program = target->Scope() == nullptr ? nullptr : target->Scope()->DeclaringProgram();
    if (program == nullptr || target->Signature() == nullptr) {
        return false;
    }
    // Owned implementations must be in this batch. Source imports are
    // projected from declarations. Binary imports are checked against the ABC.
    bool first = entries.count(target) == 0;
    bool const owned = ctx->IsCompilationInput(program);
    if (owned) {
        if (first) {
            return false;
        }
    } else if (program->GetImportInfo().ReferencesABC() ? target->Body() != nullptr : !IsDeclaredStaticEntry(target)) {
        return false;
    }
    auto &layout = LayoutFor(ctx, entries, target);
    size_t projected = std::count_if(edit.callbacks.begin(), edit.callbacks.end(),
                                     [](auto const &arg) { return !arg.leading.empty(); });
    if (!first && (layout.leading.size() != inputs.size() || layout.callbacks.size() != projected)) {
        return false;
    }
    if (!BindLeading(ctx, layout, target, {leading.data(), leading.size()})) {
        return false;
    }

    std::unordered_set<size_t> seen;
    auto *checker = ctx->GetChecker();
    auto *relation = checker->Relation();
    for (auto const &arg : edit.callbacks) {
        if (arg.index >= signature->ArgCount() || arg.index >= target->Signature()->ArgCount() ||
            !seen.insert(arg.index).second) {
            return false;
        }
        auto *slot = ResolveCallbackSlot(checker, layout, signature, arg, owned);
        if (slot == nullptr || (arg.thunk != nullptr && !arg.leading.empty())) {
            return false;
        }
        if (!arg.transform && !arg.wrap) {
            // No closure is needed for undefined. An explicit expression must
            // still be evaluated, while an omitted slot uses normal call padding.
            auto *input = arg.index < expr->Arguments().size() ? expr->Arguments()[arg.index]->TsType()
                                                               : checker->GlobalUndefinedType();
            if (arg.thunk != nullptr || !input->IsUndefinedType() || !relation->IsSubtypeOf(input, slot)) {
                return false;
            }
            continue;
        }
        if (arg.index >= expr->Arguments().size() || !PrepareCallback(ctx, arg, expr->Arguments()[arg.index], plan,
                                                                      layout.leading.size() + arg.index, slot, calls)) {
            return false;
        }
    }
    if (layout.callbacks.size() != projected) {
        return false;
    }
    call.site.target = layout.Apply(signature);
    return true;
}

static bool ValidateEntries(public_lib::Context *context, EntryParameters const &entries, PlannedCalls const &requested,
                            Span<ReferenceArgument const> references)
{
    auto *imports = context->parser->GetImportPathManager();
    std::unordered_set<ir::CallExpression const *> consumers;
    for (auto const &arg : references) {
        consumers.insert(arg.call);
    }
    // Validate the declaration, even when a substitution at a particular
    // use gives the applied signature a more specific result type.
    auto matches = [&](ir::ScriptFunction const *fn, tir::EntryLayout const *layout) {
        auto *owner = fn->Scope() == nullptr ? nullptr : fn->Scope()->DeclaringProgram();
        if (owner == nullptr || fn->Signature() == nullptr) {
            return false;
        }
        if (!owner->GetImportInfo().ReferencesABC()) {
            return true;
        }
        auto *file = imports->GetAbcFile(owner->GetImportInfo());
        return file != nullptr &&
               HasMethodEntry(*file, layout == nullptr ? fn->Signature() : layout->Apply(fn->Signature()));
    };
    for (auto const &[target, layout] : entries) {
        if (!matches(target, layout)) {
            return false;
        }
    }

    // An omitted argument still occupies a slot in the provider's entry.
    // Also check unedited binary calls, including a getter or setter that
    // consumes a callback. Check each declaration at most once.
    std::unordered_set<ir::ScriptFunction const *> checked;
    auto supported = [&](checker::Signature const *signature, bool adapted) {
        if (signature == nullptr || !signature->HasFunction()) {
            return !adapted;
        }
        auto *target = signature->Function();
        if (entries.count(target) != 0) {
            return adapted;
        }
        return !adapted && (!checked.insert(target).second || matches(target, nullptr));
    };
    return ProgramsToBeEmittedSelector::Apply(context, [&](parser::Program *program) {
        return !program->Ast()->IsAnyChild([&](ir::AstNode const *node) {
            if (node->IsMemberExpression()) {
                auto *access = node->AsMemberExpression()->Accessors();
                return access != nullptr && ((access->Getter() != nullptr && !supported(access->Getter(), false)) ||
                                             (access->Setter() != nullptr && !supported(access->Setter(), false)));
            }
            if (node->IsCallExpression()) {
                auto *call = node->AsCallExpression();
                if (auto it = requested.sites.find(call); call->ArrowView() != nullptr && it != requested.sites.end()) {
                    return it->second.call == nullptr;
                }
                return !supported(call->Signature(), requested.sites.count(call) || consumers.count(call));
            }
            return false;
        });
    });
}

bool AdaptEntries(public_lib::Context *context, Span<CallAdaptation const> calls,
                  Span<FunctionAdaptation const> functions, Span<ReferenceArgument const> references)
{
    if (context->state != ES2PANDA_STATE_CHECKED || (calls.Empty() && functions.Empty() && references.Empty()) ||
        !context->entryLayouts.empty()) {
        return false;
    }

    EntryParameters entries;
    PlannedCalls requested;
    Bodies bodies;
    for (auto const &edit : calls) {
        if (edit.inputOwner == nullptr || context->bodies.count(edit.inputOwner) != 0 || edit.call == nullptr) {
            return false;
        }
        auto *caller = util::Helpers::GetContainingFunction(edit.call);
        if (!requested.sites.emplace(edit.call, PlannedCall {&edit, caller}).second) {
            return false;
        }
        // Every intervening arrow must forward the inputs, even if only
        // its child uses them. Never capture through a named declaration.
        for (auto *fn = caller; fn != edit.inputOwner; fn = util::Helpers::GetContainingFunction(fn)) {
            if (fn == nullptr || !fn->IsArrow() || !edit.inputs) {
                return false;
            }
            requested.capturesInputs.insert(fn);
        }
    }
    for (auto const &edit : functions) {
        if (!PrepareFunction(context, edit, entries, bodies, requested)) {
            return false;
        }
    }
    for (auto const &site : references) {
        if (site.call == nullptr || !PrepareReference(context, entries, site, requested)) {
            return false;
        }
    }
    // Locate the actual operands during ordinary body construction. Nested
    // calls must work independently of the order in which the plugin lists them.
    for (auto const &edit : calls) {
        if (!edit.inputOwner->IsArrow() && bodies.count(edit.inputOwner) == 0) {
            auto body = TryBuildBody(context, edit.inputOwner, &requested);
            if (!body) {
                return false;
            }
            bodies.emplace(edit.inputOwner, std::move(*body));
        }
    }
    // Preparing a callback builds its body and can expose more calls.
    // Every requested source site must produce exactly one typed instruction.
    for (size_t i = 0; i < requested.ready.size(); ++i) {
        if (!PrepareCall(context, *requested.ready[i], entries, requested)) {
            return false;
        }
    }
    if (requested.ready.size() != calls.Size() || !ValidateEntries(context, entries, requested, references)) {
        return false;
    }

    // Only now can generated declarations become visible. A rejected plan
    // consumes neither closure names nor slots in an imported entry.
    if (!requested.InstallClosures(context, entries)) {
        return false;
    }
    context->entryLayouts = std::move(entries);
    for (auto &[function, code] : bodies) {
        auto *source = function->Body()->AsBlockStatement();
        context->bodies.emplace(function, context->Allocator()->New<tir::Body>(tir::Body {source, std::move(code)}));
    }
    return true;
}

}  // namespace ark::es2panda::compiler
