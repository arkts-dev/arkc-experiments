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
 * shape_c_api.cc — the thin C ABI adapter for the external shape library.
 *
 * Tier 1 of the ShapeApi IDL demo: auto-generated binding.
 *
 * The generated impl_* wrappers in ShapeApi.gen.cc call into these
 * extern "C" functions directly (direct binding mode).  Each function
 * receives and returns pod-typed values (Vec2_Pod, Rect_Pod) from
 * dataclass-layout.gen.h, which are layout-compatible with the external
 * library's ShapeVec2 / ShapeRect C structs, so the conversions are trivial
 * reinterpretations that compile away in release mode.
 *
 * [NativeCustom] methods (centroid, pathLength, densify, almostEqual,
 * circumscribedRadius) are absent here — those live in
 * demo_native_overrides.cc because they require manual handling (C arrays,
 * pointer arithmetic, IDL-only computations) that must be written by hand.
 */

#include "demo_lib.h"
#include "generated/ShapeApi.gen.h"
#include "shape_lib.h"

// ─────────────────────────────────────────────────────────────────────────────
// Layout-compatible type conversion.
//
// Vec2_Pod / Rect_Pod (from the generated headers) and ShapeVec2 / ShapeRect
// (from the external C library) are structurally identical: same member order,
// same primitive widths.
// ─────────────────────────────────────────────────────────────────────────────

#include <type_traits>

#ifdef __cpp_lib_bit_cast
#include <bit>

template<typename To, typename From>
static inline To pod_cast(const From& from) noexcept {
    static_assert(sizeof(To) == sizeof(From), "pod_cast: size mismatch");
    static_assert(std::is_trivially_copyable_v<To> &&
                  std::is_trivially_copyable_v<From>,
                  "pod_cast: types must be trivially copyable");
    return std::bit_cast<To>(from);
}
#else
#include <cstring>

template<typename To, typename From>
static inline To pod_cast(const From& from) noexcept {
    static_assert(sizeof(To) == sizeof(From), "pod_cast: size mismatch");
    static_assert(std::is_trivially_copyable_v<To> &&
                  std::is_trivially_copyable_v<From>,
                  "pod_cast: types must be trivially copyable");
    To to;
    std::memcpy(&to, &from, sizeof(To));
    return to;
}
#endif

// ─────────────────────────────────────────────────────────────────────────────
// Finalizer
// ─────────────────────────────────────────────────────────────────────────────

extern "C" KNativePointer ShapeApi_GetFinalizer()
{
    return fnPtr(noop_finalizer);
}

// ─────────────────────────────────────────────────────────────────────────────
// ShapeApi — Tier 1: auto-generated bindings (scalar operations)
// ─────────────────────────────────────────────────────────────────────────────

extern "C" KFloat ShapeApi_Distance(KNativePointer, Vec2_Pod a, Vec2_Pod b)
{
    return shape_distance(pod_cast<ShapeVec2>(a), pod_cast<ShapeVec2>(b));
}

extern "C" Vec2_Pod ShapeApi_Midpoint(KNativePointer, Vec2_Pod a, Vec2_Pod b)
{
    return pod_cast<Vec2_Pod>(shape_midpoint(pod_cast<ShapeVec2>(a), pod_cast<ShapeVec2>(b)));
}

extern "C" Vec2_Pod ShapeApi_Lerp(KNativePointer, Vec2_Pod a, Vec2_Pod b, KFloat t)
{
    return pod_cast<Vec2_Pod>(shape_lerp(pod_cast<ShapeVec2>(a), pod_cast<ShapeVec2>(b), t));
}

extern "C" KFloat ShapeApi_VecLength(KNativePointer, Vec2_Pod v)
{
    return shape_vec_length(pod_cast<ShapeVec2>(v));
}

extern "C" Vec2_Pod ShapeApi_Normalize(KNativePointer, Vec2_Pod v)
{
    return pod_cast<Vec2_Pod>(shape_normalize(pod_cast<ShapeVec2>(v)));
}

extern "C" KFloat ShapeApi_Dot(KNativePointer, Vec2_Pod a, Vec2_Pod b)
{
    return shape_dot(pod_cast<ShapeVec2>(a), pod_cast<ShapeVec2>(b));
}

// ─────────────────────────────────────────────────────────────────────────────
// Rectangle operations
// ─────────────────────────────────────────────────────────────────────────────

extern "C" Rect_Pod ShapeApi_MakeBounds(KNativePointer, Vec2_Pod topLeft, Vec2_Pod bottomRight)
{
    return pod_cast<Rect_Pod>(shape_make_bounds(pod_cast<ShapeVec2>(topLeft), pod_cast<ShapeVec2>(bottomRight)));
}

extern "C" KBoolean ShapeApi_BoundsOverlap(KNativePointer, Rect_Pod a, Rect_Pod b)
{
    return shape_bounds_overlap(pod_cast<ShapeRect>(a), pod_cast<ShapeRect>(b)) ? 1 : 0;
}

extern "C" KFloat ShapeApi_BoundsArea(KNativePointer, Rect_Pod r)
{
    return shape_bounds_area(pod_cast<ShapeRect>(r));
}

extern "C" Vec2_Pod ShapeApi_ClampPoint(KNativePointer, Vec2_Pod p, Rect_Pod bounds)
{
    return pod_cast<Vec2_Pod>(shape_clamp_point(pod_cast<ShapeVec2>(p), pod_cast<ShapeRect>(bounds)));
}
