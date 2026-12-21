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
    : FunctionBody(context, closure.source->Function(), code, calls, closure.leading, closure.parameters)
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
    tir::Call *call;
    size_t index;
    std::vector<tir::Value const *> captures;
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

static bool PrepareCallback(public_lib::Context *ctx, CallbackArgument const &arg, ir::Expression *expr,
                            PlannedCall const &plan, tir::EntryLayout &layout, PlannedCalls &calls,
                            std::vector<DeferredClosure> &pending)
{
    if (!arg.transform || !expr->IsArrowFunctionExpression() || arg.leading.empty()) {
        return false;
    }
    auto *lambda = expr->AsArrowFunctionExpression();
    auto prepared = PrepareClosure(ctx, lambda, {arg.leading.data(), arg.leading.size()});
    if (!prepared) {
        return false;
    }
    auto *invoke = prepared->physical->ArrowSignature();
    auto *slot = tir::InvocationInterface(ctx->GetChecker(), invoke->InvocationArity());
    if (!BindCallback(ctx->GetChecker()->Relation(), layout, arg.index, slot)) {
        return false;
    }

    std::vector<tir::Value const *> captures;
    auto &call = *plan.call;
    // A transformed caller can read a parameter through the state manager.
    // Only an ordinary caller still uses the original slots for captures.
    if (!plan.leading.Empty() && !prepared->captures.empty()) {
        return false;
    }
    for (auto *source : prepared->captures) {
        captures.push_back(tir::ValueBuilder(ctx, lambda).Read(source->AsLocalVariable()));
    }
    tir::Block code {prepared->implementation->Scope(), ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())};
    if (!arg.transform({ctx, *prepared, code, calls}) || code.FallsThrough()) {
        return false;
    }
    pending.push_back(
        {std::move(*prepared), std::move(code), &call, layout.leading.size() + arg.index, std::move(captures)});
    return true;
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

static bool IsFixedStatic(ir::ScriptFunction const *function)
{
    auto *signature = function->Signature();
    return signature != nullptr && signature->HasSignatureFlag(checker::SignatureFlags::STATIC) &&
           !signature->HasRestParameter() && signature->TypeParams().empty() && !function->IsDeclaredAsync() &&
           function->ReturnTypeAnnotation() != nullptr;
}

static bool IsExternalStatic(public_lib::Context *ctx, ir::ScriptFunction const *function)
{
    auto *owner = function->Scope() == nullptr ? nullptr : function->Scope()->DeclaringProgram();
    return owner != nullptr && !ctx->IsCompilationInput(owner) && !owner->GetImportInfo().ReferencesABC() &&
           IsFixedStatic(function);
}

using Bodies = std::unordered_map<ir::ScriptFunction *, tir::Block>;

static bool PrepareFunction(public_lib::Context *ctx, FunctionAdaptation const &edit, EntryParameters &entries,
                            Bodies &bodies, PlannedCalls &calls)
{
    auto *function = edit.function;
    if (function == nullptr || !edit.transform || edit.leading.empty() || !IsFixedStatic(function) ||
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

static bool PrepareReference(public_lib::Context *ctx, EntryParameters &entries, ReferenceArgument const &arg)
{
    auto *call = arg.call;
    auto *signature = call->Signature();
    if (signature == nullptr || !signature->HasFunction() || !IsExternalStatic(ctx, signature->Function()) ||
        arg.leading.empty() || arg.index >= signature->ArgCount() || arg.index >= call->Arguments().size()) {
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
    auto *binding = selected->OwnerVar();
    if (binding == nullptr || binding->Declaration() == nullptr ||
        !binding->Declaration()->Node()->IsMethodDefinition() ||
        selected->InvocationArity() != expected->InvocationArity() ||
        expected->InvocationArity() + arg.leading.size() >= checker::GlobalTypesHolder::FUNCTION_N_ARITY) {
        return false;
    }
    auto *target = binding->Declaration()->Node()->AsMethodDefinition()->Function();
    if (!IsExternalStatic(ctx, target) || target == signature->Function()) {
        return false;
    }
    auto &ref = LayoutFor(ctx, entries, target);
    if (!ref.callbacks.empty() || !BindLeading(ctx, ref, target, {arg.leading.data(), arg.leading.size()})) {
        return false;
    }

    // The consumer keeps its own parameter types. Copying the actual
    // reference's arrow would specialize the public entry to its first caller.
    auto &consumer = LayoutFor(ctx, entries, signature->Function());
    if (!consumer.leading.empty()) {
        return false;
    }
    auto *physical = checker->CreateArrowType(ref.Apply(expected));
    return checker->Relation()->IsSubtypeOf(checker->CreateArrowType(ref.Apply(selected)), physical) &&
           BindCallback(checker->Relation(), consumer, arg.index, physical);
}

bool AdaptExternalReferences(public_lib::Context *context, Span<ReferenceArgument const> references)
{
    if (context->state != ES2PANDA_STATE_CHECKED || references.Empty() || !context->entryLayouts.empty()) {
        return false;
    }
    EntryParameters entries;
    for (auto const &arg : references) {
        if (arg.call == nullptr || !PrepareReference(context, entries, arg)) {
            return false;
        }
    }
    context->entryLayouts = std::move(entries);
    return true;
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
    // Only a binary provider can already implement the projected signature.
    // For owned code the same batch must also supply the implementation.
    bool first = entries.count(target) == 0;
    if (ctx->IsCompilationInput(program)) {
        if (first) {
            return false;
        }
    } else if (target->Body() != nullptr || !program->GetImportInfo().ReferencesABC()) {
        return false;
    }
    auto &layout = LayoutFor(ctx, entries, target);
    if (!first && (layout.leading.size() != inputs.size() || layout.callbacks.size() != edit.callbacks.size())) {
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
    for (auto const &arg : edit.callbacks) {
        if (arg.index >= expr->Arguments().size() || arg.index >= signature->ArgCount() ||
            arg.index >= target->Signature()->ArgCount() || !seen.insert(arg.index).second ||
            !target->Signature()->Params()[arg.index]->TsType()->IsArrowType() ||
            !PrepareCallback(ctx, arg, expr->Arguments()[arg.index], plan, layout, calls, pending)) {
            return false;
        }
    }
    if (layout.callbacks.size() != edit.callbacks.size()) {
        return false;
    }
    call.site.target = layout.Apply(signature);
    return true;
}

static bool CheckImportedCalls(public_lib::Context *context, EntryParameters const &entries,
                               PlannedCalls const &requested, std::vector<DeferredClosure> const &pending)
{
    // A plugin can change a slot even on a call with no supplied operands.
    // For example, an omitted callback can occupy Function2 in the binary
    // while the published declaration describes a Function0. Check every
    // imported target in the group against the provider before committing.
    std::unordered_set<ir::AstNode const *> callbacks;
    for (auto const &item : pending) {
        callbacks.insert(item.closure.source);
    }
    auto *imports = context->parser->GetImportPathManager();
    std::unordered_set<ir::ScriptFunction const *> checked;
    auto supported = [&](checker::Signature const *signature, bool adapted) {
        if (signature == nullptr || !signature->HasFunction()) {
            return false;
        }
        auto *target = signature->Function();
        auto it = entries.find(target);
        if ((it != entries.end()) != adapted) {
            return false;
        }
        if (!checked.insert(target).second) {
            return true;
        }
        if (target->Scope() == nullptr || target->Signature() == nullptr) {
            return false;
        }
        auto *owner = target->Scope()->DeclaringProgram();
        if (owner == nullptr) {
            return false;
        }
        if (!owner->GetImportInfo().ReferencesABC()) {
            return it == entries.end() || context->IsCompilationInput(owner);
        }
        auto *file = imports->GetAbcFile(owner->GetImportInfo());
        // Use the declaration for the binary result, even if a generic
        // substitution makes the source call return a narrower type.
        auto *entry = target->Signature();
        if (it != entries.end()) {
            entry = it->second->Apply(entry);
        }
        return file != nullptr && HasMethodEntry(*file, entry);
    };
    return ProgramsToBeEmittedSelector::Apply(context, [&](parser::Program *program) {
        return !program->Ast()->IsAnyChild([&](ir::AstNode const *node) {
            // Fields, method references and overrides can consume modified
            // entries without a direct call. Require an explicit selection.
            if (node->IsClassDefinition()) {
                return !node->AsClassDefinition()->IsGlobal();
            }
            if (node->IsIdentifier() && node->AsIdentifier()->IsReference()) {
                auto *type = node->AsIdentifier()->TsType();
                return type != nullptr && type->IsArrowType();
            }
            if (node->IsMemberExpression()) {
                auto *member = node->AsMemberExpression();
                auto *access = member->Accessors();
                return access == nullptr || member->IsComputed() ||
                       (access->Getter() != nullptr && !supported(access->Getter(), false)) ||
                       (access->Setter() != nullptr && !supported(access->Setter(), false));
            }
            if (node->IsCallExpression()) {
                auto *call = node->AsCallExpression();
                return !supported(call->Signature(), requested.sites.count(call) != 0);
            }
            return node->IsNewClassInstanceExpression() ||
                   (node->IsArrowFunctionExpression() && callbacks.count(node) == 0);
        });
    });
}

bool AdaptEntries(public_lib::Context *context, Span<CallAdaptation const> calls,
                  Span<FunctionAdaptation const> functions)
{
    if (context->state != ES2PANDA_STATE_CHECKED || (calls.Empty() && functions.Empty()) ||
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
    if (requested.ready.size() != calls.Size() || !CheckImportedCalls(context, entries, requested, pending)) {
        return false;
    }

    // Only now can generated declarations become visible. A rejected plan
    // consumes neither closure names nor slots in an imported entry.
    for (auto &item : pending) {
        auto *operand =
            CommitClosure(context, item.closure, std::move(item.code), {item.captures.data(), item.captures.size()});
        if (operand == nullptr) {
            if (!context->GetChecker()->IsAnyError()) {
                context->GetChecker()->LogError(diagnostic::POSTCOND_FAILED, {"typed closure"},
                                                item.closure.source->Start());
            }
            return false;
        }
        item.call->inputs[item.index] = operand;
    }
    context->entryLayouts = std::move(entries);
    for (auto &[function, code] : bodies) {
        auto *source = function->Body()->AsBlockStatement();
        context->bodies.emplace(function, context->Allocator()->New<tir::Body>(tir::Body {source, std::move(code)}));
    }
    return true;
}

}  // namespace ark::es2panda::compiler
