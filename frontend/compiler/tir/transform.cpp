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
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/tir/transform.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
#include "parser/parser.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_set>
#include <variant>

namespace ark::es2panda::compiler {

bool FunctionBody::Evaluate(tir::Value const *effect) const
{
    if (effect == nullptr || !code_.FallsThrough()) {
        return false;
    }
    code_.statements.emplace_back(tir::Evaluate {effect});
    return true;
}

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
    tir::ValueBuilder values(ctx, closure.source);
    std::vector<tir::Value const *> captures;
    for (auto const &entry : closure.captures) {
        captures.push_back(entry.binding.ReadStorage(values));
    }
    auto *operand = CommitClosure(ctx, closure, std::move(code), {captures.data(), captures.size()});
    if (operand == nullptr) {
        return false;
    }
    ES2PANDA_ASSERT(std::holds_alternative<tir::ClosureAllocation>(destination->operation));
    destination->operation = operand->operation;
    return true;
}

bool BodyTransforms::IsThunk(ir::AstNode const *node) const
{
    if (arguments.empty() || !node->IsExpression()) {
        return false;
    }
    auto it = arguments.find(node->AsExpression());
    return it != arguments.end() && it->second.thunk != nullptr;
}

Span<checker::Type *const> BodyTransforms::Prefix(checker::Signature const *signature) const
{
    auto entry = prefixes.find(signature->Kind());
    return entry == prefixes.end() ? Span<checker::Type *const> {}
                                   : Span<checker::Type *const> {entry->second.data(), entry->second.size()};
}

tir::Value const *PlannedCalls::BuildClosure(public_lib::Context *ctx, ir::ArrowFunctionExpression const *source,
                                             LocalBindings const *outer, Span<varbinder::LocalVariable *const> inputs,
                                             ir::ScriptFunction const *enclosing, varbinder::LocalVariable *receiver)
{
    auto *function = source->Function();
    auto *transforms = ctx->bodyTransforms.get();
    Span<checker::Type *const> prefix {};
    FunctionBody::Transform transform;
    if (transforms != nullptr) {
        prefix = transforms->Prefix(function->Signature());
        if (auto entry = transforms->bodies.find(function); entry != transforms->bodies.end()) {
            transform = entry->second;
        }
    }
    if (transforms == nullptr || transforms->capturesInputs.count(function) == 0) {
        inputs = {};
    } else if (inputs.Empty()) {
        return nullptr;
    }
    auto prepared = PrepareClosure(ctx, source, prefix, {enclosing, locals, outer, receiver, inputs});
    auto *relation = ctx->GetChecker()->Relation();
    if (!prepared || (prefix.Empty() ? !relation->IsSubtypeOf(prepared->physical, source->TsType())
                                     : !relation->IsRuntimeSubtypeOf(prepared->physical, source->TsType()))) {
        return nullptr;
    }
    auto *allocator = ctx->Allocator();
    tir::Block code {prepared->implementation->Scope(), ArenaVector<tir::Statement>(allocator->Adapter())};
    auto lifted = LiftedInputs::FromClosure(*prepared);
    if (!BuildAdaptedBody(ctx, function, code, *this, prepared->bodyInputs, transform, &lifted) ||
        code.FallsThrough()) {
        return nullptr;
    }
    auto *value = allocator->New<tir::Value>(tir::Value {source, tir::ClosureAllocation {source->TsType()}});
    closures.emplace_back(DeferredClosure {std::move(*prepared), std::move(code), value});
    return value;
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

static bool UsesCallableKind(checker::Signature const *signature)
{
    auto containsKind = [](checker::Type const *type) {
        bool found = false;
        type->IterateRecursively([&](auto *part) {
            found |= part->IsArrowType() && part->AsArrowType()->ArrowSignature()->Kind() != nullptr;
        });
        return found;
    };
    if (signature->Kind() != nullptr || containsKind(signature->ReturnType())) {
        return true;
    }
    for (auto *param : signature->Params()) {
        if (containsKind(param->TsType())) {
            return true;
        }
    }
    return signature->HasRestParameter() && containsKind(signature->RestVar()->TsType());
}

tir::EntryLayout *CreateEntryLayout(public_lib::Context *context, ir::ScriptFunction const *function,
                                    BodyTransforms const &transforms)
{
    auto *signature = function->Signature();
    auto types = transforms.Prefix(signature);
    if (types.Size() != signature->Kind()->implicitArguments) {
        return nullptr;
    }
    auto *allocator = context->Allocator();
    auto *layout = allocator->New<tir::EntryLayout>(
        tir::EntryLayout {ArenaVector<varbinder::LocalVariable *>(allocator->Adapter())});
    for (auto *type : types) {
        auto *decl = allocator->New<varbinder::ParameterDecl>(util::StringView {});
        auto *slot = allocator->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
        slot->SetScope(function->Scope()->ParamScope());
        slot->SetTsType(type);
        layout->leading.push_back(slot);
    }
    return layout;
}

// Source overload checks cannot see the types of implicit parameters
// until the plugin has registered its invocation convention.
static bool CheckEntryOverloads(checker::Checker *checker, BodyTransforms const &transforms,
                                ir::MethodDefinition const *method)
{
    if (method->Overloads().empty() || method->TsType() == nullptr || !method->TsType()->IsMethodType()) {
        return true;
    }
    auto const &group = method->TsType()->AsMethodType()->CallSignatures();
    if (std::none_of(group.begin(), group.end(), [](auto *entry) { return entry->Kind() != nullptr; })) {
        return true;
    }
    for (size_t i = 1; i < group.size(); ++i) {
        auto *current = group[i];
        for (size_t j = 0; j < i; ++j) {
            auto *other = group[j];
            if (current->Kind() == other->Kind()) {
                continue;
            }
            checker::RuntimeSignature a(current, transforms.Prefix(current));
            checker::RuntimeSignature b(other, transforms.Prefix(other));
            if (checker::RuntimeSignatureParametersIdentical(a, b)) {
                checker->LogError(diagnostic::FUNCTION_REDECL_BY_ASM_SIG, {method->Id()->Name().Utf8()},
                                  current->Function()->Start());
                return false;
            }
        }
    }
    return true;
}

// A declaration has one physical entry, even when it is only referenced as a
// value. Substituted calls reuse its implicit slots and keep their applied types.
bool RegisterTransforms(public_lib::Context *context, std::shared_ptr<BodyTransforms> transforms)
{
    if (context->bodyTransforms != nullptr || !transforms) {
        return false;
    }
    for (auto const &[kind, types] : transforms->prefixes) {
        if (kind == nullptr || types.size() != kind->implicitArguments ||
            std::any_of(types.begin(), types.end(), [&](auto *type) {
                return type == nullptr || type->IsVoidType() || type->IsTypeError() ||
                       &type->Domain() != &context->GetChecker()->Types();
            })) {
            return false;
        }
    }
    EntryParameters entries;
    std::unordered_set<ir::ScriptFunction const *> seen;
    auto prepare = [&](checker::Signature const *selected) {
        if (selected == nullptr || !selected->HasFunction()) {
            return true;
        }
        auto *function = selected->Function();
        if (function->IsArrow() || !seen.insert(function).second) {
            return true;
        }
        auto *signature = function->Signature();
        if (signature == nullptr || function->Scope() == nullptr) {
            return selected->Kind() == nullptr;
        }
        if (signature->Kind() != nullptr) {
            auto *layout = CreateEntryLayout(context, function, *transforms);
            if (layout == nullptr) {
                return false;
            }
            entries.emplace(function, layout);
            signature = layout->Apply(signature);
        }
        auto *owner = function->Scope()->DeclaringProgram();
        if (owner == nullptr || !owner->GetImportInfo().ReferencesABC() ||
            !UsesCallableKind(function->Signature())) {
            return true;
        }
        auto *file = context->parser->GetImportPathManager()->GetAbcFile(owner->GetImportInfo());
        if (file != nullptr && HasMethodEntry(*file, signature)) {
            return true;
        }
        context->GetChecker()->LogTypeError("Imported method has no matching physical entry", function->Start());
        return false;
    };
    bool valid = ProgramsToBeEmittedSelector::Apply(context, [&](parser::Program *program) {
        return !program->Ast()->IsAnyChild([&](ir::AstNode const *node) {
            if (node->IsMethodDefinition()) {
                return !CheckEntryOverloads(context->GetChecker(), *transforms, node->AsMethodDefinition());
            }
            if (node->IsScriptFunction()) {
                return !prepare(node->AsScriptFunction()->Signature());
            }
            if (node->IsCallExpression()) {
                return !prepare(node->AsCallExpression()->Signature());
            }
            if (node->IsNewClassInstanceExpression()) {
                return !prepare(node->AsNewClassInstanceExpression()->Signature());
            }
            if (node->IsMemberExpression()) {
                auto *member = node->AsMemberExpression();
                for (auto const &binding : member->GetComponentTypeMemberAccessors()) {
                    auto *method = std::get_if<checker::SignatureMatch const *>(&binding.second);
                    if (method != nullptr && !prepare((*method)->applied)) {
                        return true;
                    }
                }
                auto *access = member->Accessors();
                if (access != nullptr && (!prepare(access->Getter()) || !prepare(access->Setter()))) {
                    return true;
                }
            }
            if (node->IsExpression() && node->AsExpression()->TsType() != nullptr &&
                node->AsExpression()->TsType()->IsArrowType()) {
                auto *method = ReferencedMethod(node->AsExpression());
                return method != nullptr && !prepare(method->Function()->Signature());
            }
            return false;
        });
    });
    if (valid) {
        context->entryLayouts = std::move(entries);
        context->bodyTransforms = std::move(transforms);
    }
    return valid;
}

}  // namespace ark::es2panda::compiler
