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
#include "compiler/lowering/ets/defaultParametersLowering.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/tir/transform.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "parser/parser.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <unordered_set>
#include <variant>

namespace ark::es2panda::compiler {

FunctionBody::FunctionBody(public_lib::Context *context, ir::ScriptFunction *source, tir::Block &code,
                           PlannedCalls &calls, Span<varbinder::LocalVariable *const> prefix,
                           Span<varbinder::LocalVariable *const> params)
    : ctx(context),
      values(context, source),
      leading(prefix),
      parameters(params),
      result(source->Signature()->ReturnType()),
      source_(source),
      code_(code),
      calls_(calls)
{
}

FunctionBody::FunctionBody(public_lib::Context *context, PreparedClosure const &closure, tir::Block &code,
                           PlannedCalls &calls)
    : FunctionBody(context, closure.source->AsArrowFunctionExpression()->Function(), code, calls, closure.leading,
                   closure.parameters)
{
    closure_ = &closure;
}

bool FunctionBody::ReturnIf(tir::Value const *condition, tir::Value const *value) const
{
    if (condition == nullptr || value == nullptr ||
        !ctx->GetChecker()->MaybeUnboxType(condition->Type())->IsBooleanType() ||
        !ctx->GetChecker()->Relation()->IsSubtypeOf(value->Type(), ctx->GetChecker()->MaybeBoxType(result))) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    tir::Condition test {condition->origin, tir::Condition::Predicate {tir::Condition::Kind::BOOLEAN, condition}};
    tir::Block yes {code_.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    yes.statements.emplace_back(tir::Return {value->origin, value});
    tir::Block no {code_.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    code_.statements.emplace_back(allocator->New<tir::If>(tir::If {test, std::move(yes), std::move(no)}));
    return true;
}

struct DeferredClosure {
    PreparedClosure closure;
    tir::Block code;
    using Caller = std::variant<tir::Call *, ir::CallExpression *>;
    Caller call;
    size_t index;
    CallbackArgument const *argument;

    bool Install(public_lib::Context *ctx)
    {
        if (auto *source = std::get_if<ir::CallExpression *>(&call)) {
            return InstallCallback(ctx, closure, std::move(code), (*source)->Arguments()[index]);
        }
        tir::ValueBuilder values(ctx, closure.source);
        std::vector<tir::Value const *> captures;
        for (auto const &entry : closure.captures) {
            captures.push_back(values.Read(entry.binding.slot));
        }
        auto *operand = CommitClosure(ctx, closure, std::move(code), {captures.data(), captures.size()});
        if (operand != nullptr && argument->wrap) {
            operand = argument->wrap(operand, closure.physical);
        }
        if (operand == nullptr) {
            return false;
        }
        std::get<tir::Call *>(call)->inputs[index] = operand;
        return true;
    }
};

static bool BindCallback(checker::TypeRelation *relation, tir::EntryLayout &layout, size_t index, checker::Type *type)
{
    for (auto [argument, slot] : layout.callbacks) {
        if (index == argument) {
            return relation->IsIdenticalTo(type, slot);
        }
    }
    layout.callbacks.emplace_back(index, type);
    return true;
}

static checker::Type *ProjectCallbackSlot(checker::Checker *checker, checker::Type *type, size_t leading)
{
    auto *undefined = checker->GlobalUndefinedType();
    bool const optional = checker->Relation()->IsSubtypeOf(undefined, type);
    auto *arrow = checker->GetNormalizedType(optional ? checker->RemoveUndefinedType(type) : type);
    if (!arrow->IsArrowType()) {
        return nullptr;
    }
    auto *signature = arrow->AsArrowType()->ArrowSignature();
    auto const arity = signature->InvocationArity() + leading;
    if (signature->IsExtensionFunction() || signature->HasRestParameter() || !signature->TypeParams().empty() ||
        arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY) {
        return nullptr;
    }
    auto *slot = tir::InvocationInterface(checker, arity);
    return optional ? checker::CreateUnionType(checker, {slot, undefined}) : slot;
}

static bool QueueClosure(public_lib::Context *ctx, PreparedClosure &&prepared, CallbackArgument const &arg,
                         PlannedCalls &calls, std::vector<DeferredClosure> &pending, DeferredClosure::Caller call,
                         size_t index)
{
    tir::Block code {prepared.implementation->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (arg.thunk != nullptr) {
        if (!BuildThunkBody(ctx, prepared, code)) {
            return false;
        }
    } else {
        FunctionBody body {ctx, prepared, code, calls};
        if (!(arg.transform ? arg.transform(body) : body.EmitSource())) {
            return false;
        }
    }
    if (code.FallsThrough()) {
        return false;
    }
    pending.push_back({std::move(prepared), std::move(code), call, index, &arg});
    return true;
}

static bool PrepareCallback(public_lib::Context *ctx, CallbackArgument const &arg, ir::Expression *expr,
                            PlannedCall const &plan, size_t inputIndex, checker::Type const *slot, PlannedCalls &calls,
                            std::vector<DeferredClosure> &pending)
{
    auto bindings = calls.bindings.find(plan.edit->caller);
    auto *outer = bindings == calls.bindings.end() ? nullptr : &bindings->second;
    if (arg.leading.empty() ? !arg.wrap : !arg.transform) {
        return false;
    }
    std::optional<PreparedClosure> prepared;
    if (arg.thunk != nullptr && outer != nullptr) {
        prepared = PrepareThunk(ctx, expr, arg.thunk, *outer);
    } else if (arg.thunk == nullptr && expr->IsArrowFunctionExpression()) {
        prepared =
            PrepareClosure(ctx, expr->AsArrowFunctionExpression(), {arg.leading.data(), arg.leading.size()}, outer);
    }
    if (!prepared ||
        (slot != nullptr && !ctx->GetChecker()->Relation()->IsRuntimeSubtypeOf(prepared->physical, slot))) {
        return false;
    }

    return QueueClosure(ctx, std::move(*prepared), arg, calls, pending, plan.call, inputIndex);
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

static bool BindLeading(public_lib::Context *ctx, tir::EntryLayout &layout, ir::ScriptFunction const *target,
                        Span<checker::Type *const> types)
{
    if (!layout.leading.empty() && layout.leading.size() != types.Size()) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    for (size_t i = 0; i < types.Size(); ++i) {
        auto *type = types[i];
        if (type == nullptr || type->IsVoidType()) {
            return false;
        }
        if (i < layout.leading.size()) {
            if (!ctx->GetChecker()->Relation()->IsIdenticalTo(type, layout.leading[i]->TsType())) {
                return false;
            }
            continue;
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
           !signature->HasRestParameter() && !function->IsDeclaredAsync() &&
           function->ReturnTypeAnnotation() != nullptr;
}

static bool IsExternalStatic(public_lib::Context *ctx, ir::ScriptFunction const *function)
{
    auto *owner = function->Scope() == nullptr ? nullptr : function->Scope()->DeclaringProgram();
    return owner != nullptr && !ctx->IsCompilationInput(owner) && IsStaticEntry(function) &&
           function->Signature()->TypeParams().empty();
}

using Bodies = std::unordered_map<ir::ScriptFunction *, tir::Block>;

static bool PrepareFunction(public_lib::Context *ctx, FunctionAdaptation const &edit, EntryParameters &entries,
                            Bodies &bodies, PlannedCalls &calls)
{
    auto *function = edit.function;
    if (function == nullptr || !edit.transform || edit.leading.empty() || !IsStaticEntry(function) ||
        !function->Signature()->TypeParams().empty() || function->Body() == nullptr ||
        !function->Body()->IsBlockStatement() || function->IsArrow() || function->IsConstructor() ||
        function->IsOverload() || ctx->bodies.count(function) != 0 || entries.count(function) != 0) {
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
        HasDefaultParameters(function) || !ctx->ShouldEmit(function)) {
        return false;
    }
    auto &layout = LayoutFor(ctx, entries, function);
    if (!BindLeading(ctx, layout, function, {edit.leading.data(), edit.leading.size()})) {
        return false;
    }
    std::vector<varbinder::LocalVariable *> params;
    for (auto *formal : signature->Params()) {
        params.push_back(checker::GetParameterBinding(formal));
    }
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (!edit.transform({ctx,
                         function,
                         code,
                         calls,
                         {layout.leading.data(), layout.leading.size()},
                         {params.data(), params.size()}}) ||
        code.FallsThrough()) {
        return false;
    }
    bodies.emplace(function, std::move(code));
    return true;
}

static bool PrepareReference(public_lib::Context *ctx, EntryParameters &entries, ReferenceArgument const &site,
                             PlannedCalls &calls, std::vector<DeferredClosure> &pending)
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
        auto closure = PrepareClosure(ctx, argument->AsArrowFunctionExpression(), types);
        return closure && bind(closure->physical, closure->leading) &&
               QueueClosure(ctx, std::move(*closure), arg, calls, pending, call, arg.index);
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

static bool PrepareCall(public_lib::Context *ctx, PlannedCall const &plan, EntryParameters &entries,
                        PlannedCalls &calls, std::vector<DeferredClosure> &pending)
{
    auto const &edit = *plan.edit;
    auto &call = *plan.call;
    auto inputs = edit.inputs ? edit.inputs(plan.leading) : CallAdaptation::Inputs {};
    auto *expr = edit.call;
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
    if (ctx->IsCompilationInput(program)) {
        if (first) {
            return false;
        }
    } else if (program->GetImportInfo().ReferencesABC() ? target->Body() != nullptr : !IsStaticEntry(target)) {
        return false;
    }
    auto &layout = LayoutFor(ctx, entries, target);
    size_t projected = std::count_if(edit.callbacks.begin(), edit.callbacks.end(),
                                     [](auto const &arg) { return !arg.leading.empty(); });
    if (!first && (layout.leading.size() != inputs.size() || layout.callbacks.size() != projected)) {
        return false;
    }
    std::vector<checker::Type *> leading;
    call.inputs.insert(call.inputs.begin(), inputs.size(), nullptr);
    for (auto const &[type, input] : inputs) {
        if (input == nullptr || type == nullptr || !ctx->GetChecker()->Relation()->IsIdenticalTo(input->Type(), type)) {
            return false;
        }
        call.inputs[leading.size()] = input;
        leading.push_back(type);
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
        auto *declaration = target->Signature()->Params()[arg.index]->TsType();
        checker::Type *slot = nullptr;
        if (!arg.leading.empty()) {
            slot = ProjectCallbackSlot(checker, declaration, arg.leading.size());
            if (slot == nullptr || !BindCallback(relation, layout, arg.index, slot)) {
                return false;
            }
        } else if (arg.thunk == nullptr && !declaration->IsArrowType()) {
            return false;
        }
        if (!arg.transform && !arg.wrap) {
            // No closure is needed for undefined. An explicit expression must
            // still be evaluated, while an omitted slot uses normal call padding.
            auto *input = arg.index < expr->Arguments().size() ? expr->Arguments()[arg.index]->TsType()
                                                               : checker->GlobalUndefinedType();
            if (slot == nullptr || arg.thunk != nullptr || !input->IsUndefinedType() ||
                !relation->IsSubtypeOf(input, slot)) {
                return false;
            }
            continue;
        }
        if (arg.index >= expr->Arguments().size() ||
            !PrepareCallback(ctx, arg, expr->Arguments()[arg.index], plan, layout.leading.size() + arg.index, slot,
                             calls, pending)) {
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
    std::vector<DeferredClosure> pending;
    Bodies bodies;
    for (auto const &edit : calls) {
        if (edit.caller == nullptr || context->bodies.count(edit.caller) != 0 || edit.call == nullptr ||
            !requested.sites.emplace(edit.call, PlannedCall {&edit}).second) {
            return false;
        }
    }
    for (auto const &edit : functions) {
        if (!PrepareFunction(context, edit, entries, bodies, requested)) {
            return false;
        }
    }
    for (auto const &site : references) {
        if (site.call == nullptr || !PrepareReference(context, entries, site, requested, pending)) {
            return false;
        }
    }
    // Locate the actual operands during ordinary body construction. Nested
    // calls must work independently of the order in which the plugin lists them.
    for (auto const &edit : calls) {
        if (!edit.caller->IsArrow() && bodies.count(edit.caller) == 0) {
            auto body = TryBuildBody(context, edit.caller, &requested);
            if (!body) {
                return false;
            }
            bodies.emplace(edit.caller, std::move(*body));
        }
    }
    // Preparing a callback builds its body and can expose more calls.
    // Every requested source site must produce exactly one typed instruction.
    for (size_t i = 0; i < requested.ready.size(); ++i) {
        if (!PrepareCall(context, *requested.ready[i], entries, requested, pending)) {
            return false;
        }
    }
    if (requested.ready.size() != calls.Size() || !ValidateEntries(context, entries, requested, references)) {
        return false;
    }

    // Only now can generated declarations become visible. A rejected plan
    // consumes neither closure names nor slots in an imported entry.
    for (auto &item : pending) {
        if (!item.Install(context)) {
            if (!context->GetChecker()->IsAnyError()) {
                context->GetChecker()->LogError(diagnostic::POSTCOND_FAILED, {"typed closure"},
                                                item.closure.source->Start());
            }
            return false;
        }
    }
    context->entryLayouts = std::move(entries);
    for (auto &[function, code] : bodies) {
        auto *source = function->Body()->AsBlockStatement();
        context->bodies.emplace(function, context->Allocator()->New<tir::Body>(tir::Body {source, std::move(code)}));
    }
    return true;
}

}  // namespace ark::es2panda::compiler
