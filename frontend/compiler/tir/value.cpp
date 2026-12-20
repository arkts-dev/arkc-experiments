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

#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/value.h"
#include "ir/base/scriptFunction.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "public/public.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_set>
#include <utility>

namespace ark::es2panda::tir {

checker::Type const *Value::Type() const
{
    if (auto *local = std::get_if<varbinder::LocalVariable const *>(&operation)) {
        return (*local)->TsType();
    }
    if (auto *cast = std::get_if<Cast>(&operation)) {
        return cast->type;
    }
    return std::get<Call>(operation).site.result;
}

// Verify physical operands after representation lowering. Source-level
// applicability and overload selection have already been decided.
static bool Fits(checker::TypeRelation *relation, checker::Type const *value, checker::Type const *slot)
{
    return value->IsNeverType() || (value->IsVoidType() == slot->IsVoidType() &&
                                    relation->IsRuntimeSubtypeOf(value, slot));
}

static bool VerifyCall(checker::TypeRelation *relation, Call const &call)
{
    auto const &site = call.site;
    auto *target = site.target;
    if (site.origin == nullptr || target == nullptr || !target->HasFunction() ||
        call.inputs.size() != site.ParameterCount() + static_cast<size_t>(site.HasReceiver())) {
        return false;
    }
    if (target->HasSignatureFlag(checker::SignatureFlags::STATIC) != (site.kind == CallSite::Kind::STATIC)) {
        return false;
    }
    if (site.kind == CallSite::Kind::CONSTRUCT) {
        if (!target->Function()->IsConstructor() || !Fits(relation, target->Owner(), site.result)) {
            return false;
        }
    } else if (site.result != target->ReturnType()) {
        return false;
    }
    size_t index = 0;
    if (site.HasReceiver() && !Fits(relation, call.inputs[index++]->Type(), target->Owner())) {
        return false;
    }
    for (size_t i = 0; i < site.ParameterCount(); ++i) {
        if (!Fits(relation, call.inputs[index++]->Type(), site.ParameterAt(i).storage)) {
            return false;
        }
    }
    return true;
}

static bool VerifyValue(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                        std::unordered_set<varbinder::Variable const *> const &locals, Value const &value)
{
    if (value.origin == nullptr) {
        return false;
    }
    if (auto *local = std::get_if<varbinder::LocalVariable const *>(&value.operation)) {
        auto const &params = function->Scope()->ParamScope()->Params();
        return std::find(params.begin(), params.end(), *local) != params.end() || locals.count(*local) != 0;
    }
    if (auto *cast = std::get_if<Cast>(&value.operation)) {
        return cast->type->IsReferenceType() && VerifyValue(relation, function, locals, *cast->operand) &&
               (cast->operand->Type()->IsReferenceType() || cast->operand->Type()->IsVoidType());
    }
    auto const &call = std::get<Call>(value.operation);
    for (auto *input : call.inputs) {
        if (!VerifyValue(relation, function, locals, *input)) {
            return false;
        }
    }
    return VerifyCall(relation, call);
}

void InstallBody(public_lib::Context *context, ir::ScriptFunction *function, ArenaVector<Statement> &&statements,
                 Value const *result)
{
    auto *source = function->Body()->AsBlockStatement();
    auto *body = context->Allocator()->New<Body>(Body {source, std::move(statements), result});
    [[maybe_unused]] auto const inserted = context->bodies.emplace(function, body);
    ES2PANDA_ASSERT(inserted.second);
    function->SetBody(nullptr);
}

bool VerifyBody(checker::TypeRelation *relation, ir::ScriptFunction const *function, Body const &body)
{
    std::unordered_set<varbinder::Variable const *> locals;
    for (auto const &statement : body.statements) {
        if (statement.value == nullptr || !VerifyValue(relation, function, locals, *statement.value)) {
            return false;
        }
        if (statement.destination != nullptr) {
            auto *slot = statement.destination->Id()->Variable();
            if (slot->GetScope() != function->Scope() || !locals.insert(slot).second ||
                !Fits(relation, statement.value->Type(), slot->TsType())) {
                return false;
            }
        }
    }
    auto *result = function->Signature()->ReturnType();
    if (body.result == nullptr) {
        return result->IsVoidType();
    }
    return VerifyValue(relation, function, locals, *body.result) &&
           (result->IsVoidType() || Fits(relation, body.result->Type(), result));
}

}  // namespace ark::es2panda::tir
