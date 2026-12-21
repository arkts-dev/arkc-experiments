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
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/tir/transform.h"
#include "ir/base/classDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/blockStatement.h"
#include "parser/parser.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <unordered_set>

namespace ark::es2panda::compiler {

bool ClosureBody::ReturnIf(tir::Value const *condition, tir::Value const *value) const
{
    if (condition == nullptr || value == nullptr ||
        !ctx->GetChecker()->MaybeUnboxType(condition->Type())->IsBooleanType() ||
        !ctx->GetChecker()->Relation()->IsSubtypeOf(value->Type(), result)) {
        return false;
    }
    auto *allocator = ctx->Allocator();
    tir::Condition test {condition->origin, tir::Condition::Predicate {tir::Condition::Kind::BOOLEAN, condition}};
    tir::Block yes {prologue_.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    yes.statements.emplace_back(tir::Return {value->origin, value});
    tir::Block no {prologue_.scope, ArenaVector<tir::Statement>(allocator->Adapter())};
    prologue_.statements.emplace_back(allocator->New<tir::If>(tir::If {test, std::move(yes), std::move(no)}));
    return true;
}

bool ClosureBody::MapReturns(std::function<tir::Value const *(tir::Value const *)> const &map) const
{
    auto visit = [&](auto &self, tir::Block &block) -> bool {
        for (auto &statement : block.statements) {
            if (auto *ret = std::get_if<tir::Return>(&statement)) {
                auto *replacement = ret->value == nullptr ? nullptr : map(ret->value);
                if (replacement == nullptr ||
                    !ctx->GetChecker()->Relation()->IsSubtypeOf(replacement->Type(), result)) {
                    return false;
                }
                ret->value = replacement;
            } else if (auto *nested = std::get_if<tir::Block *>(&statement)) {
                if (!self(self, **nested)) {
                    return false;
                }
            } else if (auto *loop = std::get_if<tir::Loop *>(&statement)) {
                if (!self(self, (*loop)->body)) {
                    return false;
                }
            } else if (auto *branch = std::get_if<tir::If *>(&statement)) {
                if (!self(self, (*branch)->consequent) || !self(self, (*branch)->alternate)) {
                    return false;
                }
            }
        }
        return true;
    };
    return visit(visit, code_);
}

struct DeferredClosure {
    PreparedClosure closure;
    tir::Block code;
    tir::Call *call;
    size_t index;
};

static bool PrepareCallback(public_lib::Context *ctx, CallbackArgument const &arg, ir::Expression *expr,
                            tir::Call &call, tir::EntryLayout &layout, bool first,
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
    if (first) {
        layout.callbacks.emplace_back(arg.index, slot);
    } else if (std::none_of(layout.callbacks.begin(), layout.callbacks.end(), [&](auto const &entry) {
                   return entry.first == arg.index && ctx->GetChecker()->Relation()->IsIdenticalTo(entry.second, slot);
               })) {
        return false;
    }

    auto *scope = prepared->implementation->Scope();
    auto make = [&]() { return tir::Block {scope, ArenaVector<tir::Statement>(ctx->Allocator()->Adapter())}; };
    auto prologue = make();
    auto code = make();
    if (!BuildClosureCode(ctx, lambda->Function(), code) ||
        !arg.transform({ctx, lambda, prepared->leading, invoke->ReturnType(), prologue, code})) {
        return false;
    }
    prologue.statements.insert(prologue.statements.end(), code.statements.begin(), code.statements.end());
    pending.push_back({*prepared, std::move(prologue), &call, layout.leading.size() + arg.index});
    return true;
}

using EntryParameters = decltype(public_lib::Context::externalEntries);
using RequestedCalls = std::unordered_set<ir::CallExpression const *>;

static tir::Value *PrepareCall(public_lib::Context *ctx, CallAdaptation const &edit, EntryParameters &entries,
                               std::vector<DeferredClosure> &pending)
{
    auto *expr = edit.call;
    auto *signature = expr->Signature();
    if (signature == nullptr || !signature->HasFunction() || (edit.inputs.empty() && edit.callbacks.empty())) {
        return nullptr;
    }
    auto *target = signature->Function();
    auto *program = target->Scope() == nullptr ? nullptr : target->Scope()->DeclaringProgram();
    if (program == nullptr || target->Signature() == nullptr || target->Body() != nullptr ||
        ctx->IsCompilationInput(program) || !program->GetImportInfo().ReferencesABC()) {
        return nullptr;
    }
    auto *value = BuildExternalCall(ctx, edit);
    if (value == nullptr) {
        return nullptr;
    }
    auto &call = std::get<tir::Call>(value->operation);
    auto *allocator = ctx->Allocator();
    auto *&layout = entries[target];
    bool first = layout == nullptr;
    if (first) {
        layout = allocator->New<tir::EntryLayout>(
            tir::EntryLayout {ArenaVector<varbinder::LocalVariable *>(allocator->Adapter()),
                              ArenaVector<std::pair<size_t, checker::Type *>>(allocator->Adapter())});
    } else if (layout->leading.size() != edit.inputs.size() || layout->callbacks.size() != edit.callbacks.size()) {
        return nullptr;
    }
    auto *relation = ctx->GetChecker()->Relation();
    call.inputs.insert(call.inputs.begin(), edit.inputs.size(), nullptr);
    size_t index = 0;
    for (auto const &[type, input] : edit.inputs) {
        if (input == nullptr || type == nullptr || type->IsVoidType() ||
            !relation->IsIdenticalTo(input->Type(), type)) {
            return nullptr;
        }
        if (first) {
            auto *decl = allocator->New<varbinder::ParameterDecl>(util::StringView {});
            auto *slot = allocator->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
            slot->SetScope(target->Scope()->ParamScope());
            slot->SetTsType(type);
            layout->leading.push_back(slot);
        } else if (!relation->IsIdenticalTo(type, layout->leading[index]->TsType())) {
            return nullptr;
        }
        call.inputs[index++] = input;
    }

    std::unordered_set<size_t> seen;
    for (auto const &arg : edit.callbacks) {
        if (arg.index >= expr->Arguments().size() || arg.index >= signature->ArgCount() ||
            arg.index >= target->Signature()->ArgCount() || !seen.insert(arg.index).second ||
            !target->Signature()->Params()[arg.index]->TsType()->IsArrowType() ||
            !PrepareCallback(ctx, arg, expr->Arguments()[arg.index], call, *layout, first, pending)) {
            return nullptr;
        }
    }
    call.site.target = layout->Apply(signature);
    return value;
}

static bool CheckImportedCalls(public_lib::Context *context, EntryParameters const &entries,
                               RequestedCalls const &requested, std::vector<DeferredClosure> const &pending)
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
            entry = it->second->Apply(entry);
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
                   (node->IsArrowFunctionExpression() && callbacks.count(node) == 0) ||
                   (node->IsCallExpression() && !supported(node->AsCallExpression()));
        });
    });
}

bool AdaptExternalCalls(public_lib::Context *context, Span<CallAdaptation const> calls)
{
    if (context->state != ES2PANDA_STATE_CHECKED || calls.Empty() || !context->externalEntries.empty()) {
        return false;
    }

    EntryParameters entries;
    RequestedCalls requested;
    std::vector<DeferredClosure> pending;
    std::unordered_map<ir::ScriptFunction *, CallReplacements> replacements;
    for (auto const &edit : calls) {
        if (edit.caller == nullptr || context->bodies.count(edit.caller) != 0 || edit.call == nullptr ||
            !requested.emplace(edit.call).second) {
            return false;
        }
        auto *value = PrepareCall(context, edit, entries, pending);
        if (value == nullptr) {
            return false;
        }
        replacements[edit.caller].emplace(edit.call, value);
    }
    std::unordered_map<ir::ScriptFunction *, tir::Block> bodies;
    for (auto &[function, edits] : replacements) {
        auto body = TryBuildBody(context, function, &edits);
        if (!body || !edits.empty()) {
            return false;
        }
        bodies.emplace(function, std::move(*body));
    }
    if (!CheckImportedCalls(context, entries, requested, pending)) {
        return false;
    }

    // Only now can generated declarations become visible. A rejected plan
    // consumes neither closure names nor slots in an imported entry.
    for (auto &item : pending) {
        auto *operand = CommitClosure(context, item.closure, std::move(item.code));
        if (operand == nullptr) {
            if (!context->GetChecker()->IsAnyError()) {
                context->GetChecker()->LogError(diagnostic::POSTCOND_FAILED, {"typed closure"},
                                                item.closure.source->Start());
            }
            return false;
        }
        item.call->inputs[item.index] = operand;
    }
    context->externalEntries = std::move(entries);
    for (auto &[function, code] : bodies) {
        auto *source = function->Body()->AsBlockStatement();
        context->bodies.emplace(function, context->Allocator()->New<tir::Body>(tir::Body {source, std::move(code)}));
    }
    return true;
}

}  // namespace ark::es2panda::compiler
