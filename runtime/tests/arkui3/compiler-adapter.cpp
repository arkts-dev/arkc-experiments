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

#include <node_api.h>

#include <exception>
#include <string>

namespace api = ark::es2panda::plugin;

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

static es2panda_Type const *ReadType(napi_env env, napi_value value)
{
    auto *type = static_cast<es2panda_Type const *>(ReadPeer(env, value));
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
    auto *ctx = static_cast<es2panda_Context *>(ReadPeer(env, args[0]));
    if (ctx == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected a live compiler context");
        return nullptr;
    }
    size_t length = 0;
    bool trackContent = false;
    if (napi_get_value_string_utf8(env, args[1], nullptr, 0, &length) == napi_ok) {
        std::string module(length, '\0');
        if (napi_get_value_string_utf8(env, args[1], module.data(), length + 1U, &length) != napi_ok ||
            !memo::Parse(ctx, module)) {
            napi_throw_error(env, nullptr, "Failed to register memo callables");
            return nullptr;
        }
    } else if (napi_get_value_bool(env, args[1], &trackContent) == napi_ok) {
        if (!memo::Lower(ctx, trackContent)) {
            napi_throw_error(env, nullptr, "Failed to lower memo callables");
            return nullptr;
        }
    } else {
        napi_throw_type_error(env, nullptr, "Expected memo import path or tracking option");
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
        auto format = api::TypeFormat::SOURCE;
        if (mode >= 2U) {
            format = mode == 3U ? api::TypeFormat::ARRAY_BASE : api::TypeFormat::RUNTIME;
        }
        auto text = api::FormatType(type, format);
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
    napi_create_uint32(env, api::ArrayRank(type), &result);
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
