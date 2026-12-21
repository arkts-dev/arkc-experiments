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
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"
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

#include <cmath>
#include <limits>
#include <unordered_map>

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

using Callers = std::unordered_map<void const *, ir::ScriptFunction *>;

static bool ReadCall(napi_env env, public_lib::Context *ctx, Callers const &owners, napi_value recipe,
                     std::vector<compiler::CallPrefix> &calls)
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
    auto make = [&](auto operation) { return ctx->Allocator()->New<tir::Value>(tir::Value {call, operation}); };
    auto *id = make(tir::LocalRead {key});
    auto *offset = make(tir::Constant {intType, static_cast<int64_t>(position)});
    auto *sum = make(tir::Arithmetic {lexer::TokenType::PUNCTUATOR_PLUS, id, offset, intType});
    calls.push_back({function, call, {{context->TsType(), make(tir::LocalRead {context})}, {intType, sum}}});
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
    std::vector<compiler::CallPrefix> calls;
    for (uint32_t i = 0; i < count; ++i) {
        napi_value recipe;
        if (napi_get_element(env, args[1], i, &recipe) != napi_ok || !ReadCall(env, ctx, owners, recipe, calls)) {
            break;
        }
    }
    napi_value result;
    napi_get_boolean(env, calls.size() == count && compiler::AdaptExternalCalls(ctx, calls), &result);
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
