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

#include "demo_lib.h"
#include "generated/ShowcaseApi.gen.h"
#include "generated/ShowcaseArrayApi.gen.h"
#include "generated/ShapeApi.gen.h"
#include "showcase_lib.h"
#include "shape_lib.h"

// ─────────────────────────────────────────────────────────────────────────────
// Array decode / encode helpers.
//
// The interop ABI represents DataClass sequences as a KArray<KLong>:
// a struct { const KLong* data; size_t length } where each element is a
// native pointer to a heap-allocated DataClass buffer.
// ─────────────────────────────────────────────────────────────────────────────

template<typename T>
static std::vector<T> decode_array(KArray<KLong> arr)
{
    std::vector<T> result;
    result.reserve(arr.length);
    for (size_t i = 0; i < arr.length; i++) {
        auto src = reinterpret_cast<const T*>(static_cast<intptr_t>(arr.data[i]));
        result.push_back(*src);
    }
    return result;
}

template<typename T>
static KReturnArray<KNativePointer> encode_array(const std::vector<T>& items)
{
    std::vector<KNativePointer> payload;
    payload.reserve(items.size());
    for (const auto& item : items) {
        auto buf = alloc_object(sizeof(T));
        std::memcpy(buf, &item, sizeof(T));
        payload.push_back(buf);
    }
    return make_pointer_return(payload);
}

// Escape-hatch example 1: custom nested DataClass behavior.
// This method operates on raw ABI buffers — it has no meaningful external-lib
// equivalent, so it remains a pure interop-level implementation.
void user_impl_ShowcaseApi_EchoNested(KNativePointer, KNativePointer b, KNativePointer returnBuffer)
{
    std::memcpy(returnBuffer, b, 24);
}

// Escape-hatch example 2: custom interpolation semantics.
// Decode the K-type ABI (KArray<KLong> DataClass pointer array) into a plain
// C++ vector, delegate the actual algorithm to the external library, then
// encode the result back into the interop return format.
KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_InterpolatePath(KNativePointer, KArray<KLong> path, KInt steps)
{
    // Decode: KArray<KLong> → vector<showcase::Vec3>
    std::vector<showcase::Vec3> vecs;
    vecs.reserve(path.length);
    for (size_t i = 0; i < path.length; i++) {
        auto src = reinterpret_cast<const showcase::Vec3*>(static_cast<intptr_t>(path.data[i]));
        vecs.push_back(*src);
    }

    // Delegate to external library
    auto result = showcase::interpolate_path(vecs, steps);

    // Encode: vector<showcase::Vec3> → KReturnArray<KNativePointer>
    std::vector<KNativePointer> payload;
    payload.reserve(result.size());
    for (const auto& v : result) {
        auto buf = alloc_object(12);
        write_f32(buf, 0, v.x);
        write_f32(buf, 4, v.y);
        write_f32(buf, 8, v.z);
        payload.push_back(buf);
    }
    return make_pointer_return(payload);
}

// ─────────────────────────────────────────────────────────────────────────────
// ShowcaseArrayApi — user_impl_* implementations.
//
// These methods use std::vector<T> parameters or returns, which cannot be
// expressed in the generated C ABI, so they are marked [NativeCustom] in the
// IDL.  The generated impl_* wrapper forwards the raw KArray<KLong> /
// KReturnArray<KNativePointer> arguments here.
// ─────────────────────────────────────────────────────────────────────────────

void user_impl_ShowcaseArrayApi_SumVec2s(KNativePointer, KArray<KLong> pts, KNativePointer returnBuffer)
{
    auto result = showcase::sum_vec2s(decode_array<showcase::Vec2>(pts));
    write_f32(returnBuffer, 0, result.x);
    write_f32(returnBuffer, 4, result.y);
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_MakeGrid(KNativePointer, KInt w, KInt h)
{
    return encode_array(showcase::make_grid(w, h));
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_TransformAll(KNativePointer, KNativePointer t, KArray<KLong> pts)
{
    return encode_array(showcase::transform_all(
        *reinterpret_cast<const showcase::Transform2D*>(t),
        decode_array<showcase::Vec2>(pts)));
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_PackColors(KNativePointer, KArray<KLong> cols)
{
    return encode_array(showcase::pack_colors(decode_array<showcase::Color4f>(cols)));
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_FilterRects(KNativePointer, KArray<KLong> rects, KNativePointer clip)
{
    return encode_array(showcase::filter_rects(
        decode_array<showcase::Rect>(rects),
        *reinterpret_cast<const showcase::Rect*>(clip)));
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_GetMesh(KNativePointer)
{
    return encode_array(showcase::get_mesh());
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_GetKeyframes(KNativePointer)
{
    return encode_array(showcase::get_keyframes());
}

KFloat user_impl_ShowcaseArrayApi_TotalVolume(KNativePointer, KArray<KLong> boxes)
{
    return showcase::total_volume(decode_array<showcase::BoundingBox>(boxes));
}

KReturnArray<KNativePointer> user_impl_ShowcaseArrayApi_MergeBoxes(KNativePointer, KArray<KLong> a, KArray<KLong> b)
{
    return encode_array(showcase::merge_boxes(decode_array<showcase::BoundingBox>(a),
                                               decode_array<showcase::BoundingBox>(b)));
}

// ─────────────────────────────────────────────────────────────────────────────
// ShapeApi — user_impl_* implementations.
//
// Tier 2 (array-based): centroid, pathLength, densify
//   These methods take sequence<Vec2> which cannot be expressed in the
//   generated pod-adapted C ABI, so they are marked [NativeCustom] in the IDL
//   and receive a raw KArray<KLong> of Vec2 pointers.
//
// Tier 3 (IDL-only): almostEqual, circumscribedRadius
//   These methods have no counterpart in the external C library — they are
//   pure IDL additions implemented entirely here without delegating to
//   shape_lib.
//
// ShapeVec2 and Vec2_Pod share the same field layout ({float x, float y}),
// so decode_array<ShapeVec2>() directly reinterprets Vec2 interop buffers.
// ─────────────────────────────────────────────────────────────────────────────

// Tier 2 — array input: compute the arithmetic centroid of a set of points.
void user_impl_ShapeApi_Centroid(KNativePointer, KArray<KLong> points, KNativePointer returnBuffer)
{
    auto pts = decode_array<ShapeVec2>(points);
    ShapeVec2 result = shape_centroid(pts.data(), static_cast<int>(pts.size()));
    write_f32(returnBuffer, 0, result.x);
    write_f32(returnBuffer, 4, result.y);
}

// Tier 2 — array input: sum of polyline segment lengths.
KFloat user_impl_ShapeApi_PathLength(KNativePointer, KArray<KLong> path)
{
    auto pts = decode_array<ShapeVec2>(path);
    return shape_path_length(pts.data(), static_cast<int>(pts.size()));
}

// Tier 2 — array input + array output: resample polyline so no segment
// exceeds maxSegLen; allocates via shape_densify then re-encodes.
KReturnArray<KNativePointer> user_impl_ShapeApi_Densify(KNativePointer, KArray<KLong> path, KFloat maxSegLen)
{
    auto pts = decode_array<ShapeVec2>(path);
    int out_count = 0;
    ShapeVec2* result = shape_densify(pts.data(), static_cast<int>(pts.size()), maxSegLen, &out_count);
    if (!result) return make_pointer_return({});
    std::vector<ShapeVec2> output(result, result + out_count);
    shape_densify_free(result);
    return encode_array(output);
}

// Tier 3 — IDL-only: not in shape_lib; reuses shape_distance with a threshold.
KBoolean user_impl_ShapeApi_AlmostEqual(KNativePointer, KNativePointer a, KNativePointer b, KFloat tolerance)
{
    const Vec2_Pod va = unpack_Vec2(a);
    const Vec2_Pod vb = unpack_Vec2(b);
    const ShapeVec2 sa = { va.x, va.y };
    const ShapeVec2 sb = { vb.x, vb.y };
    return shape_distance(sa, sb) <= tolerance ? 1 : 0;
}

// Tier 3 — IDL-only: not in shape_lib; half the diagonal of the bounding box.
KFloat user_impl_ShapeApi_CircumscribedRadius(KNativePointer, KNativePointer r)
{
    const Rect_Pod rect = unpack_Rect(r);
    const float w = rect.right - rect.left;
    const float h = rect.bottom - rect.top;
    return std::sqrt(w * w + h * h) * 0.5f;
}
