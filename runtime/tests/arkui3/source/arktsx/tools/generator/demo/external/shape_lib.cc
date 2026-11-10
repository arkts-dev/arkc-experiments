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

#include "shape_lib.h"

#include <cmath>
#include <cstdlib>
#include <cstring>
#include <vector>

float shape_distance(ShapeVec2 a, ShapeVec2 b)
{
    float dx = b.x - a.x, dy = b.y - a.y;
    return std::sqrt(dx * dx + dy * dy);
}

ShapeVec2 shape_midpoint(ShapeVec2 a, ShapeVec2 b)
{
    return { (a.x + b.x) * 0.5f, (a.y + b.y) * 0.5f };
}

ShapeVec2 shape_lerp(ShapeVec2 a, ShapeVec2 b, float t)
{
    return { a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t };
}

float shape_vec_length(ShapeVec2 v)
{
    return std::sqrt(v.x * v.x + v.y * v.y);
}

ShapeVec2 shape_normalize(ShapeVec2 v)
{
    float len = shape_vec_length(v);
    if (len < 1e-12f) return { 0.f, 0.f };
    return { v.x / len, v.y / len };
}

float shape_dot(ShapeVec2 a, ShapeVec2 b)
{
    return a.x * b.x + a.y * b.y;
}

ShapeRect shape_make_bounds(ShapeVec2 a, ShapeVec2 b)
{
    float l = a.x < b.x ? a.x : b.x;
    float t = a.y < b.y ? a.y : b.y;
    float r = a.x > b.x ? a.x : b.x;
    float bt = a.y > b.y ? a.y : b.y;
    return { l, t, r, bt };
}

int shape_bounds_overlap(ShapeRect a, ShapeRect b)
{
    if (a.right < b.left || b.right < a.left) return 0;
    if (a.bottom < b.top || b.bottom < a.top) return 0;
    return 1;
}

float shape_bounds_area(ShapeRect r)
{
    float w = r.right - r.left;
    float h = r.bottom - r.top;
    if (w <= 0.f || h <= 0.f) return 0.f;
    return w * h;
}

ShapeVec2 shape_clamp_point(ShapeVec2 p, ShapeRect b)
{
    float x = p.x < b.left ? b.left : (p.x > b.right  ? b.right  : p.x);
    float y = p.y < b.top  ? b.top  : (p.y > b.bottom ? b.bottom : p.y);
    return { x, y };
}

ShapeVec2 shape_centroid(const ShapeVec2* points, int count)
{
    if (count <= 0) return { 0.f, 0.f };
    float sx = 0.f, sy = 0.f;
    for (int i = 0; i < count; i++) { sx += points[i].x; sy += points[i].y; }
    float n = static_cast<float>(count);
    return { sx / n, sy / n };
}

float shape_path_length(const ShapeVec2* points, int count)
{
    float total = 0.f;
    for (int i = 1; i < count; i++)
        total += shape_distance(points[i - 1], points[i]);
    return total;
}

ShapeVec2* shape_densify(const ShapeVec2* path, int count,
                          float max_seg_len, int* out_count)
{
    if (count < 2 || max_seg_len <= 0.f) { *out_count = 0; return nullptr; }

    std::vector<ShapeVec2> result;
    result.push_back(path[0]);

    for (int i = 1; i < count; i++) {
        ShapeVec2 from = path[i - 1], to = path[i];
        float len = shape_distance(from, to);
        int segs = static_cast<int>(std::ceil(len / max_seg_len));
        if (segs < 1) segs = 1;
        for (int s = 1; s <= segs; s++) {
            float frac = static_cast<float>(s) / static_cast<float>(segs);
            result.push_back(shape_lerp(from, to, frac));
        }
    }

    *out_count = static_cast<int>(result.size());
    auto* out = static_cast<ShapeVec2*>(std::malloc(*out_count * sizeof(ShapeVec2)));
    std::memcpy(out, result.data(), *out_count * sizeof(ShapeVec2));
    return out;
}

void shape_densify_free(ShapeVec2* ptr)
{
    std::free(ptr);
}
