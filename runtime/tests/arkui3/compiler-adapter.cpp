/*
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
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/build.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/statements/blockStatement.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <node_api.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <unordered_map>
#include <vector>

using namespace ark::es2panda;
using checker::RuntimeType;
using checker::RuntimeTypeQuery;
using checker::Type;
using checker::TypePrinter;

static void *ReadPeer(napi_env env, napi_value value)
{
    napi_valuetype kind;
    if (napi_typeof(env, value, &kind) == napi_ok) {
        if (kind == napi_external) {
            void *pointer = nullptr;
            if (napi_get_value_external(env, value, &pointer) == napi_ok) {
                return pointer;
            }
        } else if (kind == napi_bigint) {
            uint64_t pointer = 0;
            bool lossless = false;
            if (napi_get_value_bigint_uint64(env, value, &pointer, &lossless) == napi_ok && lossless) {
                return reinterpret_cast<void *>(pointer);
            }
        }
    }
    return nullptr;
}

static Type const *ReadType(napi_env env, napi_value value)
{
    auto *type = static_cast<Type const *>(ReadPeer(env, value));
    if (type == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected a live compiler type pointer");
    }
    return type;
}

static varbinder::LocalVariable *Parameter(ir::ScriptFunction *function, void *peer)
{
    for (auto *parameter : function->Params()) {
        if (parameter == peer && parameter->IsParameterExpression()) {
            auto *binding = parameter->AsParameterExpression()->Variable();
            return binding != nullptr && binding->IsLocalVariable() ? binding->AsLocalVariable() : nullptr;
        }
    }
    return nullptr;
}

static checker::Signature const *InstanceMethod(checker::Checker *checker, Type *owner, util::StringView name,
                                                bool getter = false)
{
    if (!owner->IsObjectType()) {
        return nullptr;
    }
    auto *member = owner->AsObjectType()->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, name);
    if (member == nullptr) {
        return nullptr;
    }
    // A property read returns the getter's result. The generated call needs
    // the applied getter signature itself.
    if (member->TsType() == nullptr) {
        checker->GetTypeOfVariable(member);
    }
    auto *type = member->TsType();
    if (type == nullptr || !type->IsMethodType()) {
        return nullptr;
    }
    auto const &methods = type->AsMethodType()->CallSignatures();
    if (methods.size() != 1 || methods.front()->HasSignatureFlag(checker::SignatureFlags::GETTER) != getter) {
        return nullptr;
    }
    return methods.front();
}

static tir::Value const *AddPosition(tir::ValueBuilder const &values, varbinder::LocalVariable *key, int32_t position,
                                     Type *intType)
{
    return values.Binary(lexer::TokenType::PUNCTUATOR_PLUS, values.Read(key), values.Int32(position), intType);
}

// A memo callback owns a scope even when it has no tracked parameters.
// Read the cache on an unchanged frame and record the result on each normal exit.
static checker::Signature const *ApplyMethod(checker::Checker *checker, Type *owner, util::StringView name, Type *type)
{
    auto *method = InstanceMethod(checker, owner, name);
    if (method == nullptr || method->TypeParams().size() != 1 || type->IsVoidType() || type->IsNeverType()) {
        return nullptr;
    }
    auto *parameter = method->TypeParams().front()->AsTypeParameter();
    if (!checker->Relation()->IsSubtypeOf(type, parameter->GetConstraintType())) {
        return nullptr;
    }
    checker::Substitution substitution {{parameter, type}};
    return method->ApplyTypeArguments(checker->Relation(), &substitution);
}

static bool Memoize(compiler::ClosureBody const &body, int32_t position)
{
    auto *checker = body.ctx->GetChecker();
    auto *context = body.leading[0];
    auto *scope = ApplyMethod(checker, context->TsType(), "scope", checker->MaybeBoxType(body.result));
    if (scope == nullptr) {
        return false;
    }
    auto *owner = scope->ReturnType();
    auto *unchanged = InstanceMethod(checker, owner, "unchanged", true);
    auto *cached = InstanceMethod(checker, owner, "cached", true);
    auto *recache = InstanceMethod(checker, owner, "recache");
    if (unchanged == nullptr || cached == nullptr || recache == nullptr) {
        return false;
    }
    auto const &values = body.values;
    auto *id = AddPosition(values, body.leading[1], position, checker->GlobalIntType());
    std::array args {id, values.Int32(static_cast<int32_t>(body.parameters.Size())), values.Int32(0)};
    auto *open = values.VirtualCall(scope, values.Read(context), {args.data(), args.size()});
    if (open == nullptr) {
        return false;
    }
    auto *frame = body.Bind(owner, open);
    std::vector<tir::Value const *> reads;
    for (auto *slot : body.parameters) {
        auto *method = ApplyMethod(checker, owner, "param", slot->TsType());
        if (method == nullptr) {
            return false;
        }
        auto *getter = InstanceMethod(checker, method->ReturnType(), "value", true);
        std::array inputs {values.Int32(static_cast<int32_t>(reads.size())), values.Read(slot)};
        auto *state = values.VirtualCall(method, frame, {inputs.data(), inputs.size()});
        if (getter == nullptr || state == nullptr) {
            return false;
        }
        auto *local = body.Bind(method->ReturnType(), state);
        reads.push_back(values.VirtualCall(getter, local));
    }
    return body.ReturnIf(values.VirtualCall(unchanged, frame), values.VirtualCall(cached, frame)) &&
           body.EmitSource({reads.data(), reads.size()}, [&](auto *value) {
               return value == nullptr ? values.VirtualCall(recache, frame)
                                       : values.VirtualCall(recache, frame, {&value, 1});
           });
}

using Callers = std::unordered_map<void const *, ir::ScriptFunction *>;

static bool ReadCall(napi_env env, public_lib::Context *ctx, Callers const &owners, napi_value recipe,
                     std::vector<compiler::CallAdaptation> &calls)
{
    auto peer = [&](char const *key) -> void * {
        napi_value value;
        return napi_get_named_property(env, recipe, key, &value) == napi_ok ? ReadPeer(env, value) : nullptr;
    };
    auto it = owners.find(peer("caller"));
    if (it == owners.end()) {
        return false;
    }
    auto *function = it->second;
    if (function->Scope()->DeclaringProgram() != peer("program") || function->Body() == nullptr ||
        !function->Signature()->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        return false;
    }
    auto *callPeer = peer("call");
    auto *node = function->Body()->FindChild([callPeer](auto *child) { return child == callPeer; });
    auto *context = Parameter(function, peer("contextParameter"));
    auto *key = Parameter(function, peer("idParameter"));
    auto *intType = ctx->GetChecker()->GlobalIntType();
    if (node == nullptr || !node->IsCallExpression() || context == nullptr || key == nullptr || context == key ||
        context->TsType() == nullptr || !context->TsType()->IsReferenceType() || key->TsType() == nullptr ||
        ctx->GetChecker()->MaybeUnboxType(key->TsType()) != intType) {
        return false;
    }
    napi_value number;
    double position;
    if (napi_get_named_property(env, recipe, "position", &number) != napi_ok ||
        napi_get_value_double(env, number, &position) != napi_ok || !std::isfinite(position) ||
        std::trunc(position) != position || position < std::numeric_limits<int32_t>::min() ||
        position > std::numeric_limits<int32_t>::max()) {
        return false;
    }
    auto *call = node->AsCallExpression();
    auto offset = static_cast<int32_t>(position);
    if (auto *callback = peer("callback"); callback != nullptr) {
        auto const &args = call->Arguments();
        auto it = std::find(args.begin(), args.end(), callback);
        if (it == args.end() || !(*it)->IsArrowFunctionExpression()) {
            return false;
        }
        // The callback receives the provider's context. A more specific
        // context visible to the caller cannot narrow that input contract.
        auto *target = call->Signature();
        if (target == nullptr || !target->HasFunction() || target->Function()->Signature() == nullptr) {
            return false;
        }
        auto const &params = target->Function()->Signature()->Params();
        if (params.size() < 2 || params[0]->Name() != "__memo_context" || params[1]->Name() != "__memo_id" ||
            ctx->GetChecker()->MaybeUnboxType(params[1]->TsType()) != intType) {
            return false;
        }
        compiler::CallbackArgument adaptation {static_cast<size_t>(it - args.begin()),
                                               {params[0]->TsType(), intType},
                                               [offset](auto const &body) { return Memoize(body, offset); }};
        calls.push_back({function, call, {}, {std::move(adaptation)}});
    } else {
        tir::ValueBuilder builder(ctx, call);
        auto *sum = AddPosition(builder, key, offset, intType);
        calls.push_back({function, call, {{context->TsType(), builder.Read(context)}, {intType, sum}}, {}});
    }
    return true;
}

static napi_value ApplyMemoEntryCalls(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2];
    uint32_t count;
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 2 ||
        napi_get_array_length(env, args[1], &count) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected compiler context and call list");
        return nullptr;
    }
    auto *ctx = static_cast<public_lib::Context *>(ReadPeer(env, args[0]));
    if (ctx == nullptr || ctx->state != ES2PANDA_STATE_CHECKED || ctx->allocator == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected a checked compiler context");
        return nullptr;
    }

    // Treat node handles as identities. Only follow nodes reached through the
    // current compilation and its checked parameter and call bindings.
    Callers owners;
    for (auto *scope : ctx->parserProgram->Binder()->FunctionScopes()) {
        auto *function = scope->Node()->AsScriptFunction();
        if (function->Signature() != nullptr && ctx->ShouldEmit(function)) {
            owners.emplace(function, function);
        }
    }
    std::vector<compiler::CallAdaptation> calls;
    for (uint32_t i = 0; i < count; ++i) {
        napi_value recipe;
        if (napi_get_element(env, args[1], i, &recipe) != napi_ok || !ReadCall(env, ctx, owners, recipe, calls)) {
            break;
        }
    }
    bool installed = calls.size() == count && compiler::AdaptExternalCalls(ctx, {calls.data(), calls.size()});
    if (ctx->GetChecker()->IsAnyError()) {
        napi_throw_error(env, nullptr, "Failed to generate a checked callback implementation");
        return nullptr;
    }
    napi_value result;
    napi_get_boolean(env, installed, &result);
    return result;
}

static napi_value Render(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc != 2) {
        napi_throw_type_error(env, nullptr, "Expected type and rendering mode");
        return nullptr;
    }
    auto *type = ReadType(env, args[0]);
    if (type == nullptr)
        return nullptr;
    uint32_t mode = 0;
    if (napi_get_value_uint32(env, args[1], &mode) != napi_ok)
        return nullptr;
    try {
        std::string text;
        if (mode < 2) {
            text = TypePrinter::ToString(type);
        } else {
            auto const &view = RuntimeTypeQuery(type->Domain()).Get(type);
            auto const &base = view.kind == RuntimeType::Kind::ARRAY ? *view.members[0] : view;
            text = (mode == 3 ? base.name : view.name).Utf8();
        }
        napi_value result;
        napi_create_string_utf8(env, text.data(), text.size(), &result);
        return result;
    } catch (std::exception const &error) {
        napi_throw_error(env, nullptr, error.what());
        return nullptr;
    }
}

static napi_value Rank(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value arg;
    napi_get_cb_info(env, info, &argc, &arg, nullptr, nullptr);
    if (argc != 1) {
        napi_throw_type_error(env, nullptr, "Expected type");
        return nullptr;
    }
    auto *type = ReadType(env, arg);
    if (type == nullptr)
        return nullptr;
    napi_value result;
    napi_create_uint32(env, RuntimeTypeQuery(type->Domain()).Get(type).rank, &result);
    return result;
}

static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor properties[] = {
        {"applyMemoEntryCalls", nullptr, ApplyMemoEntryCalls, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"render", nullptr, Render, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"rank", nullptr, Rank, nullptr, nullptr, nullptr, napi_default, nullptr}};
    napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties);
    return exports;
}
NAPI_MODULE(NODE_GYP_MODULE_NAME, Init)
