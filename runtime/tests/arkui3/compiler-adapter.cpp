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

#include "memo-plugin/memo.h"
#include "checker/checker.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/types/type.h"
#include "public/public.h"

#include <node_api.h>

#include <string>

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

static napi_value MemoHook(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2];
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 2) {
        napi_throw_type_error(env, nullptr, "Expected compiler context and hook options");
        return nullptr;
    }
    auto *ctx = static_cast<public_lib::Context *>(ReadPeer(env, args[0]));
    if (ctx == nullptr || ctx->allocator == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected a live compiler context");
        return nullptr;
    }
    size_t length = 0;
    bool trackContent = false;
    if (ctx->state == ES2PANDA_STATE_PARSED &&
        napi_get_value_string_utf8(env, args[1], nullptr, 0, &length) == napi_ok) {
        std::string module(length, '\0');
        napi_get_value_string_utf8(env, args[1], module.data(), length + 1U, &length);
        memo::Parse(ctx, module);
    } else if (ctx->state == ES2PANDA_STATE_CHECKED &&
               napi_get_value_bool(env, args[1], &trackContent) == napi_ok) {
        if (!memo::Lower(ctx, trackContent) || ctx->GetChecker()->IsAnyError()) {
            napi_throw_error(env, nullptr, "Failed to lower memo callables");
            return nullptr;
        }
    } else {
        napi_throw_type_error(env, nullptr, "Invalid compiler state or memo hook options");
        return nullptr;
    }
    napi_value result;
    napi_get_undefined(env, &result);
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
        {"memoHook", nullptr, MemoHook, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"render", nullptr, Render, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"rank", nullptr, Rank, nullptr, nullptr, nullptr, napi_default, nullptr}};
    napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties);
    return exports;
}
NAPI_MODULE(NODE_GYP_MODULE_NAME, Init)
