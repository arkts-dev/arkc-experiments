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
 * shape_lib.h — a minimal 2D geometry library with a plain C API.
 *
 * This header has NO dependency on K-types, interop headers, or any generated
 * code.  It represents the kind of header a C library author ships.
 *
 * The demo IDL (ShapeApi.idl) was written to mirror this API surface, and
 * shape_c_api.cc provides the thin C ABI adapter that bridges the generated
 * Pod types to this library's own struct types.
 *
 * Because both ShapeVec2/ShapeRect and the generated Vec2_Pod/Rect_Pod share
 * the same field layout (all float32, same order), the conversions in the
 * adapter are trivial reinterpretations that compile away in release mode.
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

/** 2D point / vector. */
typedef struct { float x; float y; } ShapeVec2;

/** Axis-aligned bounding box stored as left/top/right/bottom edges. */
typedef struct { float left; float top; float right; float bottom; } ShapeRect;

/* ─── Scalar operations ──────────────────────────────────────────────────── */

float     shape_distance(ShapeVec2 a, ShapeVec2 b);
ShapeVec2 shape_midpoint(ShapeVec2 a, ShapeVec2 b);
ShapeVec2 shape_lerp(ShapeVec2 a, ShapeVec2 b, float t);
float     shape_vec_length(ShapeVec2 v);
ShapeVec2 shape_normalize(ShapeVec2 v);
float     shape_dot(ShapeVec2 a, ShapeVec2 b);

/* ─── Rectangle operations ───────────────────────────────────────────────── */

/**
 * Build the smallest normalised bounding box that contains both corner points.
 * The result is always left ≤ right and top ≤ bottom even when the inputs are
 * supplied in the wrong order.
 */
ShapeRect shape_make_bounds(ShapeVec2 a, ShapeVec2 b);

/** Non-zero if the two rectangles intersect or share an edge. */
int       shape_bounds_overlap(ShapeRect a, ShapeRect b);

/** Width × height.  Returns 0 for degenerate or negative rectangles. */
float     shape_bounds_area(ShapeRect r);

/** Clamp point p to lie inside or on the boundary of the rectangle. */
ShapeVec2 shape_clamp_point(ShapeVec2 p, ShapeRect bounds);

/* ─── Array / path operations ────────────────────────────────────────────── */

/** Arithmetic mean of count points.  Returns {0, 0} when count == 0. */
ShapeVec2 shape_centroid(const ShapeVec2* points, int count);

/** Sum of segment lengths.  Returns 0 when count < 2. */
float shape_path_length(const ShapeVec2* points, int count);

/**
 * Resample the polyline so that no single segment exceeds max_seg_len.
 *
 * Allocates and returns a new array whose ownership is transferred to the
 * caller — release it with shape_densify_free().  Sets *out_count to the
 * number of output points.  Returns NULL (and sets *out_count = 0) when
 * count < 2 or max_seg_len <= 0.
 */
ShapeVec2* shape_densify(const ShapeVec2* path, int count,
                          float max_seg_len, int* out_count);

/** Release memory returned by shape_densify(). */
void shape_densify_free(ShapeVec2* ptr);

#ifdef __cplusplus
}
#endif
