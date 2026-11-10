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

/**
 * showcase_lib.h — pure C++ external library header.
 *
 * This header has NO dependency on K-types, interop headers, or any generated
 * code.  It represents the kind of header an external library author ships.
 * The demo IDL was written to describe this library's API surface, and the
 * generator produced the interop glue that connects managed ArkTS code to it.
 *
 * To add bindings for a real external library:
 *   1. Write an IDL that mirrors the external API.
 *   2. Run the generator → get managed bindings + extern "C" declarations.
 *   3. Write a <lib>_c_api.cc (like showcase_c_api.cc here) that exposes the
 *      library's C API: extern "C" functions using the generated symbol names
 *      and Pod-compatible types.  Use pod_cast to convert between the Pod types
 *      and the library's C++ types.  The generator calls these directly in
 *      direct binding mode — no intermediate capi_* adapter is needed.
 *   4. Methods that use C++ idioms incompatible with the generated ABI
 *      (std::vector<T>, custom ownership, etc.) should be marked [NativeCustom]
 *      in the IDL and implemented as user_impl_* functions.
 */

#pragma once

#include <cstdint>
#include <vector>

namespace showcase {

// ─────────────────────────────────────────────────────────────────────────────
// Value types  (plain C++)
// ─────────────────────────────────────────────────────────────────────────────

struct Vec2        { float x = 0.f, y = 0.f; };
struct Vec3        { float x = 0.f, y = 0.f, z = 0.f; };
struct Vec4        { float x = 0.f, y = 0.f, z = 0.f, w = 0.f; };
struct Rect        { float left = 0.f, top = 0.f, right = 0.f, bottom = 0.f; };
struct IRect       { int32_t left = 0, top = 0, right = 0, bottom = 0; };
struct Color       { int32_t argb = 0; };
struct Color4f     { float r = 0.f, g = 0.f, b = 0.f, a = 0.f; };
struct Transform2D { float a = 1.f, b = 0.f, c = 0.f, d = 1.f, e = 0.f, f = 0.f; };
struct GpuHandle   { int64_t handle = 0; int32_t generation = 0; };
struct Timestamp   { int64_t sec = 0; int32_t nsec = 0; };
struct LogEvent    { int64_t ts = 0; int32_t level = 0; int32_t code = 0; bool fatal = false; };
struct AnimKeyframe{ double time = 0.0; float value = 0.f; int32_t easing = 0; };
struct MeshVertex  { Vec3 position; Vec3 normal; float u = 0.f, v = 0.f; };
struct BoundingBox { Vec3 min; Vec3 max; };

/** Helper for functions that may or may not return a value. */
template<typename T>
struct Optional { bool present = false; T value{}; };

// ─────────────────────────────────────────────────────────────────────────────
// ShowcaseApi
// ─────────────────────────────────────────────────────────────────────────────

Vec2                    echo_vec2(Vec2 v);
Vec2                    add_vec2(Vec2 a, Vec2 b);
Vec2                    transform_point(Transform2D t, Vec2 p);
void                    unpack_rect(Rect r, float* left, float* top, float* right, float* bottom);
Timestamp               get_timestamp();
Color4f                 color_to_vec4(Color c);
Vec2                    lerp_vec2(Vec2 a, Vec2 b, float t);
GpuHandle               get_gpu_handle();
Rect                    clamp_rect(Rect r, Rect bounds);
bool                    rect_contains(Rect outer, Rect inner);
IRect                   make_irect(int32_t l, int32_t t, int32_t r, int32_t b);
Rect                    irect_to_rect(IRect ir);
LogEvent                get_log_event();
void                    submit_log_event(LogEvent ev);
AnimKeyframe            get_keyframe(int32_t idx);
Optional<Color4f>       optional_color(bool present);
Optional<int32_t>       optional_count(bool present, int32_t base);
Optional<Color4f>       echo_optional_color(const Color4f* color);
Vec4                    vec3_to_homogeneous(Vec3 v, float w);
Vec3                    vec4_to_vec3(Vec4 v);

// ─────────────────────────────────────────────────────────────────────────────
// ShowcaseArrayApi
// ─────────────────────────────────────────────────────────────────────────────

Vec2                         sum_vec2s(const std::vector<Vec2>& pts);
std::vector<Vec2>            make_grid(int32_t w, int32_t h);
std::vector<Vec2>            transform_all(Transform2D t, const std::vector<Vec2>& pts);
std::vector<Color4f>         pack_colors(const std::vector<Color4f>& cols);
std::vector<Rect>            filter_rects(const std::vector<Rect>& rects, Rect clip);
std::vector<MeshVertex>      get_mesh();
std::vector<AnimKeyframe>    get_keyframes();
float                        total_volume(const std::vector<BoundingBox>& boxes);
std::vector<BoundingBox>     merge_boxes(const std::vector<BoundingBox>& a, const std::vector<BoundingBox>& b);
std::vector<Vec3>            interpolate_path(const std::vector<Vec3>& path, int32_t steps);

} // namespace showcase
