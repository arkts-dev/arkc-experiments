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
 * showcase_lib.cc — pure C++ external library implementation.
 *
 * Implements the showcase domain logic using only plain C++ types.
 * No interop headers, no K-types, no generated code included here.
 */

#include "showcase_lib.h"

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace showcase {

// ─────────────────────────────────────────────────────────────────────────────
// ShowcaseApi
// ─────────────────────────────────────────────────────────────────────────────

Vec2 echo_vec2(Vec2 v)
{
    return v;
}

Vec2 add_vec2(Vec2 a, Vec2 b)
{
    return { a.x + b.x, a.y + b.y };
}

Vec2 transform_point(Transform2D t, Vec2 p)
{
    return {
        t.a * p.x + t.c * p.y + t.e,
        t.b * p.x + t.d * p.y + t.f,
    };
}

void unpack_rect(Rect r, float* left, float* top, float* right, float* bottom)
{
    *left   = r.left;
    *top    = r.top;
    *right  = r.right;
    *bottom = r.bottom;
}

Timestamp get_timestamp()
{
    return { static_cast<int64_t>(1700000000), 123456789 };
}

Color4f color_to_vec4(Color c)
{
    const auto argb = static_cast<uint32_t>(c.argb);
    const float inv = 1.0f / 255.0f;
    return {
        static_cast<float>((argb >> 16) & 0xFF) * inv,
        static_cast<float>((argb >> 8)  & 0xFF) * inv,
        static_cast<float>( argb        & 0xFF) * inv,
        static_cast<float>((argb >> 24) & 0xFF) * inv,
    };
}

Vec2 lerp_vec2(Vec2 a, Vec2 b, float t)
{
    return {
        a.x + (b.x - a.x) * t,
        a.y + (b.y - a.y) * t,
    };
}

GpuHandle get_gpu_handle()
{
    return { static_cast<int64_t>(0x1234), 1 };
}

Rect clamp_rect(Rect r, Rect bounds)
{
    return {
        std::clamp(r.left,   bounds.left,  bounds.right),
        std::clamp(r.top,    bounds.top,   bounds.bottom),
        std::clamp(r.right,  bounds.left,  bounds.right),
        std::clamp(r.bottom, bounds.top,   bounds.bottom),
    };
}

bool rect_contains(Rect outer, Rect inner)
{
    return outer.left  <= inner.left   &&
           outer.top   <= inner.top    &&
           outer.right >= inner.right  &&
           outer.bottom >= inner.bottom;
}

IRect make_irect(int32_t l, int32_t t, int32_t r, int32_t b)
{
    return { l, t, r, b };
}

Rect irect_to_rect(IRect ir)
{
    return {
        static_cast<float>(ir.left),
        static_cast<float>(ir.top),
        static_cast<float>(ir.right),
        static_cast<float>(ir.bottom),
    };
}

LogEvent get_log_event()
{
    return { static_cast<int64_t>(123456789), 2, 1001, false };
}

void submit_log_event(LogEvent /*ev*/)
{
    // Showcase: side-effects intentionally kept local to caller tests.
}

AnimKeyframe get_keyframe(int32_t idx)
{
    const double time  = static_cast<double>(idx) * 0.1;
    const float  value = static_cast<float>(idx);
    const int32_t easing = std::abs(idx) % 6;
    return { time, value, easing };
}

Optional<Color4f> optional_color(bool present)
{
    if (!present) return { false, {} };
    return { true, { 0.25f, 0.5f, 0.75f, 1.0f } };
}

Optional<int32_t> optional_count(bool present, int32_t base)
{
    if (!present) return { false, 0 };
    return { true, base + 7 };
}

Optional<Color4f> echo_optional_color(const Color4f* color)
{
    if (color == nullptr) return { false, {} };
    return { true, *color };
}

Vec4 vec3_to_homogeneous(Vec3 v, float w)
{
    return { v.x, v.y, v.z, w };
}

Vec3 vec4_to_vec3(Vec4 v)
{
    return { v.x, v.y, v.z };
}

// ─────────────────────────────────────────────────────────────────────────────
// ShowcaseArrayApi
// ─────────────────────────────────────────────────────────────────────────────

Vec2 sum_vec2s(const std::vector<Vec2>& pts)
{
    Vec2 sum{};
    for (const auto& v : pts) {
        sum.x += v.x;
        sum.y += v.y;
    }
    return sum;
}

std::vector<Vec2> make_grid(int32_t w, int32_t h)
{
    const int32_t ww = std::max(0, w);
    const int32_t hh = std::max(0, h);
    std::vector<Vec2> result;
    result.reserve(static_cast<size_t>(ww * hh));
    for (int32_t y = 0; y < hh; y++) {
        for (int32_t x = 0; x < ww; x++) {
            result.push_back({ static_cast<float>(x), static_cast<float>(y) });
        }
    }
    return result;
}

std::vector<Vec2> transform_all(Transform2D t, const std::vector<Vec2>& pts)
{
    std::vector<Vec2> result;
    result.reserve(pts.size());
    for (const auto& p : pts) {
        result.push_back({
            t.a * p.x + t.c * p.y + t.e,
            t.b * p.x + t.d * p.y + t.f,
        });
    }
    return result;
}

std::vector<Color4f> pack_colors(const std::vector<Color4f>& cols)
{
    return cols;
}

std::vector<Rect> filter_rects(const std::vector<Rect>& rects, Rect clip)
{
    std::vector<Rect> result;
    for (const auto& r : rects) {
        const bool overlaps = !(r.right  < clip.left  ||
                                r.left   > clip.right ||
                                r.bottom < clip.top   ||
                                r.top    > clip.bottom);
        if (overlaps) result.push_back(r);
    }
    return result;
}

std::vector<MeshVertex> get_mesh()
{
    return {
        { {0.f, 0.f, 0.f}, {0.f, 0.f, 1.f}, 0.f, 0.f },
        { {1.f, 0.f, 0.f}, {0.f, 0.f, 1.f}, 1.f, 0.f },
        { {0.f, 1.f, 0.f}, {0.f, 0.f, 1.f}, 0.f, 1.f },
    };
}

std::vector<AnimKeyframe> get_keyframes()
{
    return { { 0.0, 0.f, 0 }, { 1.0, 1.f, 3 } };
}

float total_volume(const std::vector<BoundingBox>& boxes)
{
    float total = 0.f;
    for (const auto& b : boxes) {
        total += std::max(0.f, b.max.x - b.min.x)
               * std::max(0.f, b.max.y - b.min.y)
               * std::max(0.f, b.max.z - b.min.z);
    }
    return total;
}

std::vector<BoundingBox> merge_boxes(const std::vector<BoundingBox>& a,
                                      const std::vector<BoundingBox>& b)
{
    const int32_t count = std::min(static_cast<int32_t>(a.size()),
                                    static_cast<int32_t>(b.size()));
    std::vector<BoundingBox> result(static_cast<size_t>(count));
    for (int32_t i = 0; i < count; i++) {
        result[i].min = {
            std::min(a[i].min.x, b[i].min.x),
            std::min(a[i].min.y, b[i].min.y),
            std::min(a[i].min.z, b[i].min.z),
        };
        result[i].max = {
            std::max(a[i].max.x, b[i].max.x),
            std::max(a[i].max.y, b[i].max.y),
            std::max(a[i].max.z, b[i].max.z),
        };
    }
    return result;
}

std::vector<Vec3> interpolate_path(const std::vector<Vec3>& path, int32_t steps)
{
    const auto count = static_cast<int32_t>(path.size());
    if (count <= 1 || steps <= 0) return path;

    std::vector<Vec3> result;
    for (int32_t i = 0; i < count - 1; i++) {
        const Vec3& p0 = path[static_cast<size_t>(i)];
        const Vec3& p1 = path[static_cast<size_t>(i + 1)];
        for (int32_t s = 0; s < steps; s++) {
            const float t = static_cast<float>(s) / static_cast<float>(steps);
            result.push_back({
                p0.x + (p1.x - p0.x) * t,
                p0.y + (p1.y - p0.y) * t,
                p0.z + (p1.z - p0.z) * t,
            });
        }
    }
    result.push_back(path.back());
    return result;
}

} // namespace showcase
