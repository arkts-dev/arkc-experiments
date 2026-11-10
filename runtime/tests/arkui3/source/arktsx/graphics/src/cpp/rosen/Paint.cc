/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

#include "rosen-interop.h"
#include <cstdlib>

// Rosen splits SkPaint into Pen (stroke) + Brush (fill).
// RosenPaint holds both internally and tracks the active style.

RosenPaint::RosenPaint(OH_Drawing_Pen* _pen, OH_Drawing_Brush* _brush)
    : pen(_pen), brush(_brush), style(2)
{}

RosenPaint::RosenPaint() {
    pen = OH_Drawing_PenCreate();
    brush = OH_Drawing_BrushCreate();
    style = 0; // fill by default
}

RosenPaint::~RosenPaint() {
    if (pen) OH_Drawing_PenDestroy(pen);
    if (brush) OH_Drawing_BrushDestroy(brush);
}

RosenPaint* toRosenPaint(KNativePointer ptr) {
    return reinterpret_cast<RosenPaint*>(ptr);
}

static void deleteRosenPaint(RosenPaint* paint) {
    graphics_unregister_ptr(paint);
    delete paint;
}

KNativePointer impl_Paint_GetFinalizer() {
    return fnPtr<RosenPaint>(&deleteRosenPaint);
}
KOALA_INTEROP_DIRECT_0(Paint_GetFinalizer, KNativePointer)

KNativePointer impl_Paint_Make() {
    RosenPaint* paint = new RosenPaint();
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_0(Paint_Make, KNativePointer)

KNativePointer impl_Paint_Clone(KNativePointer paintPtr) {
    RosenPaint* source = toRosenPaint(paintPtr);
    RosenPaint* paint = new RosenPaint();
    // Copy pen properties
    OH_Drawing_PenSetColor(paint->pen, OH_Drawing_PenGetColor(source->pen));
    OH_Drawing_PenSetAlpha(paint->pen, OH_Drawing_PenGetAlpha(source->pen));
    OH_Drawing_PenSetAntiAlias(paint->pen, OH_Drawing_PenIsAntiAlias(source->pen));
    OH_Drawing_PenSetWidth(paint->pen, OH_Drawing_PenGetWidth(source->pen));
    OH_Drawing_PenSetCap(paint->pen, OH_Drawing_PenGetCap(source->pen));
    OH_Drawing_PenSetJoin(paint->pen, OH_Drawing_PenGetJoin(source->pen));
    OH_Drawing_PenSetMiterLimit(paint->pen, OH_Drawing_PenGetMiterLimit(source->pen));
    // Copy brush properties
    OH_Drawing_BrushSetColor(paint->brush, OH_Drawing_BrushGetColor(source->brush));
    OH_Drawing_BrushSetAlpha(paint->brush, OH_Drawing_BrushGetAlpha(source->brush));
    OH_Drawing_BrushSetAntiAlias(paint->brush, OH_Drawing_BrushIsAntiAlias(source->brush));
    paint->style = source->style;
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_1(Paint_Clone, KNativePointer, KNativePointer)

KBoolean impl_Paint_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    RosenPaint* a = toRosenPaint(aPtr);
    RosenPaint* b = toRosenPaint(bPtr);
    return (a == b) ||
        (OH_Drawing_PenGetColor(a->pen) == OH_Drawing_PenGetColor(b->pen) &&
         OH_Drawing_PenGetWidth(a->pen) == OH_Drawing_PenGetWidth(b->pen) &&
         OH_Drawing_BrushGetColor(a->brush) == OH_Drawing_BrushGetColor(b->brush) &&
         a->style == b->style);
}
KOALA_INTEROP_DIRECT_2(Paint_Equals, KBoolean, KNativePointer, KNativePointer)

void impl_Paint_Reset(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    // Recreate pen and brush to defaults
    OH_Drawing_PenDestroy(paint->pen);
    OH_Drawing_BrushDestroy(paint->brush);
    paint->pen = OH_Drawing_PenCreate();
    paint->brush = OH_Drawing_BrushCreate();
    paint->style = 0;
}
KOALA_INTEROP_DIRECT_V1(Paint_Reset, KNativePointer)

KBoolean impl_Paint_GetIsAntiAlias(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return OH_Drawing_BrushIsAntiAlias(paint->brush);
}
KOALA_INTEROP_DIRECT_1(Paint_GetIsAntiAlias, KBoolean, KNativePointer)

void impl_Paint_SetIsAntiAlias(KNativePointer paintPtr, KBoolean value) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetAntiAlias(paint->pen, value);
    OH_Drawing_BrushSetAntiAlias(paint->brush, value);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetIsAntiAlias, KNativePointer, KBoolean)

KBoolean impl_Paint_GetIsDither(KNativePointer paintPtr) {
    // Rosen NDK does not expose dither query directly; return false
    return false;
}
KOALA_INTEROP_DIRECT_1(Paint_GetIsDither, KBoolean, KNativePointer)

void impl_Paint_SetIsDither(KNativePointer paintPtr, KBoolean value) {
    // Rosen NDK does not expose dither control; no-op
}
KOALA_INTEROP_DIRECT_V2(Paint_SetIsDither, KNativePointer, KBoolean)

KInt impl_Paint_GetColor(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return static_cast<KInt>(OH_Drawing_BrushGetColor(paint->brush));
}
KOALA_INTEROP_DIRECT_1(Paint_GetColor, KInt, KNativePointer)

void impl_Paint_SetColor(KNativePointer paintPtr, KInt color) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetColor(paint->pen, static_cast<uint32_t>(color));
    OH_Drawing_BrushSetColor(paint->brush, static_cast<uint32_t>(color));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetColor, KNativePointer, KInt)

void impl_Paint_GetColor4f(KNativePointer paintPtr, KFloat resultPtr[4]) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    uint32_t color = OH_Drawing_BrushGetColor(paint->brush);
    resultPtr[0] = ((color >> 16) & 0xFF) / 255.0f; // R
    resultPtr[1] = ((color >>  8) & 0xFF) / 255.0f; // G
    resultPtr[2] = ((color >>  0) & 0xFF) / 255.0f; // B
    resultPtr[3] = ((color >> 24) & 0xFF) / 255.0f; // A
}
KOALA_INTEROP_V2(Paint_GetColor4f, KNativePointer, KFloat*)

void impl_Paint_SetColor4f(KNativePointer paintPtr, KFloat color4f[4]) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    uint8_t r = static_cast<uint8_t>(color4f[0] * 255.0f);
    uint8_t g = static_cast<uint8_t>(color4f[1] * 255.0f);
    uint8_t b = static_cast<uint8_t>(color4f[2] * 255.0f);
    uint8_t a = static_cast<uint8_t>(color4f[3] * 255.0f);
    uint32_t color = (a << 24) | (r << 16) | (g << 8) | b;
    OH_Drawing_PenSetColor(paint->pen, color);
    OH_Drawing_BrushSetColor(paint->brush, color);
}
KOALA_INTEROP_V2(Paint_SetColor4f, KNativePointer, KFloat*)

KFloat impl_Paint_GetAlpha(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return OH_Drawing_PenGetAlpha(paint->pen) / 255.0f;
}
KOALA_INTEROP_DIRECT_1(Paint_GetAlpha, KFloat, KNativePointer)

void impl_Paint_SetAlpha(KNativePointer paintPtr, KFloat alpha) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    uint8_t alphaByte = static_cast<uint8_t>(alpha * 255.0f);
    OH_Drawing_PenSetAlpha(paint->pen, alphaByte);
    OH_Drawing_BrushSetAlpha(paint->brush, alphaByte);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetAlpha, KNativePointer, KFloat)

KInt impl_Paint_GetMode(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return paint->style;
}
KOALA_INTEROP_DIRECT_1(Paint_GetMode, KInt, KNativePointer)

void impl_Paint_SetMode(KNativePointer paintPtr, KInt mode) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    paint->style = mode;
}
KOALA_INTEROP_DIRECT_V2(Paint_SetMode, KNativePointer, KInt)

KFloat impl_Paint_GetStrokeWidth(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return OH_Drawing_PenGetWidth(paint->pen);
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeWidth, KFloat, KNativePointer)

void impl_Paint_SetStrokeWidth(KNativePointer paintPtr, KFloat width) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetWidth(paint->pen, width);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeWidth, KNativePointer, KFloat)

KFloat impl_Paint_GetStrokeMiter(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return OH_Drawing_PenGetMiterLimit(paint->pen);
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeMiter, KFloat, KNativePointer)

void impl_Paint_SetStrokeMiter(KNativePointer paintPtr, KFloat miter) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetMiterLimit(paint->pen, miter);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeMiter, KNativePointer, KFloat)

KInt impl_Paint_GetStrokeCap(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return static_cast<KInt>(OH_Drawing_PenGetCap(paint->pen));
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeCap, KInt, KNativePointer)

void impl_Paint_SetStrokeCap(KNativePointer paintPtr, KInt cap) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetCap(paint->pen, static_cast<OH_Drawing_PenLineCapStyle>(cap));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeCap, KNativePointer, KInt)

KInt impl_Paint_GetStrokeJoin(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    return static_cast<KInt>(OH_Drawing_PenGetJoin(paint->pen));
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeJoin, KInt, KNativePointer)

void impl_Paint_SetStrokeJoin(KNativePointer paintPtr, KInt join) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetJoin(paint->pen, static_cast<OH_Drawing_PenLineJoinStyle>(join));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeJoin, KNativePointer, KInt)

KNativePointer impl_Paint_GetFillPath(KNativePointer paintPtr, KNativePointer srcPtr, KFloat resScale) {
    // Rosen NDK does not have a direct FillPathWithPaint equivalent.
    // Return a copy of the source path for now.
    auto* src = graphics_ptr<OH_Drawing_Path>(srcPtr);
    auto* dst = OH_Drawing_PathCopy(src);
    return graphics_register_ptr(dst);
}
KOALA_INTEROP_DIRECT_3(Paint_GetFillPath, KNativePointer, KNativePointer, KNativePointer, KFloat)

KNativePointer impl_Paint_GetFillPathCull(KNativePointer paintPtr, KNativePointer srcPtr,
                                                    KFloat rect[4], KFloat resScale) {
    // Rosen NDK does not have a direct FillPathWithPaint equivalent.
    // Return a copy of the source path for now.
    auto* src = graphics_ptr<OH_Drawing_Path>(srcPtr);
    auto* dst = OH_Drawing_PathCopy(src);
    return graphics_register_ptr(dst);
}
KOALA_INTEROP_4(Paint_GetFillPathCull, KNativePointer, KNativePointer, KNativePointer, KFloat*, KFloat)

KNativePointer impl_Paint_GetMaskFilter(KNativePointer paintPtr) {
    // Rosen Paint does not store filter sub-objects in the same way.
    // Return nullptr for now.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Paint_GetMaskFilter, KNativePointer, KNativePointer)

void impl_Paint_SetMaskFilter(KNativePointer paintPtr, KNativePointer filterPtr) {
    // Create an OH_Drawing_Filter from the mask filter and apply to pen/brush
    if (filterPtr == nullptr) return;
    RosenPaint* paint = toRosenPaint(paintPtr);
    auto* maskFilter = graphics_ptr<OH_Drawing_MaskFilter>(filterPtr);
    OH_Drawing_Filter* filter = OH_Drawing_FilterCreate();
    OH_Drawing_FilterSetMaskFilter(filter, maskFilter);
    OH_Drawing_PenSetFilter(paint->pen, filter);
    OH_Drawing_BrushSetFilter(paint->brush, filter);
    OH_Drawing_FilterDestroy(filter);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetMaskFilter, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetImageFilter(KNativePointer paintPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Paint_GetImageFilter, KNativePointer, KNativePointer)

void impl_Paint_SetImageFilter(KNativePointer paintPtr, KNativePointer filterPtr) {
    if (filterPtr == nullptr) return;
    RosenPaint* paint = toRosenPaint(paintPtr);
    auto* imageFilter = graphics_ptr<OH_Drawing_ImageFilter>(filterPtr);
    OH_Drawing_Filter* filter = OH_Drawing_FilterCreate();
    OH_Drawing_FilterSetImageFilter(filter, imageFilter);
    OH_Drawing_PenSetFilter(paint->pen, filter);
    OH_Drawing_BrushSetFilter(paint->brush, filter);
    OH_Drawing_FilterDestroy(filter);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetImageFilter, KNativePointer, KNativePointer)

KInt impl_Paint_GetBlendMode(KNativePointer paintPtr) {
    // Rosen NDK does not have a direct getBlendMode query on pen/brush.
    // Return SrcOver (3) as default.
    return 3; // SkBlendMode::kSrcOver
}
KOALA_INTEROP_DIRECT_1(Paint_GetBlendMode, KInt, KNativePointer)

void impl_Paint_SetBlendMode(KNativePointer paintPtr, KInt mode) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    OH_Drawing_PenSetBlendMode(paint->pen, static_cast<OH_Drawing_BlendMode>(mode));
    OH_Drawing_BrushSetBlendMode(paint->brush, static_cast<OH_Drawing_BlendMode>(mode));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetBlendMode, KNativePointer, KInt)

KNativePointer impl_Paint_GetBlender(KNativePointer paintPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Paint_GetBlender, KNativePointer, KNativePointer)

void impl_Paint_SetBlender(KNativePointer paintPtr, KNativePointer blenderPtr) {
    // Rosen NDK does not have a direct blender API.
    // BlendMode is set via SetBlendMode instead.
}
KOALA_INTEROP_DIRECT_V2(Paint_SetBlender, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetPathEffect(KNativePointer paintPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Paint_GetPathEffect, KNativePointer, KNativePointer)

void impl_Paint_SetPathEffect(KNativePointer paintPtr, KNativePointer pathEffectPtr) {
    if (pathEffectPtr == nullptr) return;
    RosenPaint* paint = toRosenPaint(paintPtr);
    auto* pathEffect = graphics_ptr<OH_Drawing_PathEffect>(pathEffectPtr);
    OH_Drawing_PenSetPathEffect(paint->pen, pathEffect);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetPathEffect, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetShader(KNativePointer paintPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Paint_GetShader, KNativePointer, KNativePointer)

void impl_Paint_SetShader(KNativePointer paintPtr, KNativePointer shaderPtr) {
    if (shaderPtr == nullptr) return;
    RosenPaint* paint = toRosenPaint(paintPtr);
    auto* shaderEffect = graphics_ptr<OH_Drawing_ShaderEffect>(shaderPtr);
    OH_Drawing_PenSetShaderEffect(paint->pen, shaderEffect);
    OH_Drawing_BrushSetShaderEffect(paint->brush, shaderEffect);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetShader, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetColorFilter(KNativePointer paintPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Paint_GetColorFilter, KNativePointer, KNativePointer)

void impl_Paint_SetColorFilter(KNativePointer paintPtr, KNativePointer colorFilterPtr) {
    if (colorFilterPtr == nullptr) return;
    RosenPaint* paint = toRosenPaint(paintPtr);
    auto* colorFilter = graphics_ptr<OH_Drawing_ColorFilter>(colorFilterPtr);
    OH_Drawing_Filter* filter = OH_Drawing_FilterCreate();
    OH_Drawing_FilterSetColorFilter(filter, colorFilter);
    OH_Drawing_PenSetFilter(paint->pen, filter);
    OH_Drawing_BrushSetFilter(paint->brush, filter);
    OH_Drawing_FilterDestroy(filter);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetColorFilter, KNativePointer, KNativePointer)

KBoolean impl_Paint_HasNothingToDraw(KNativePointer paintPtr) {
    RosenPaint* paint = toRosenPaint(paintPtr);
    uint32_t brushColor = OH_Drawing_BrushGetColor(paint->brush);
    uint32_t penColor = OH_Drawing_PenGetColor(paint->pen);
    // Nothing to draw if fully transparent in all modes
    uint8_t brushAlpha = OH_Drawing_BrushGetAlpha(paint->brush);
    uint8_t penAlpha = OH_Drawing_PenGetAlpha(paint->pen);
    if (paint->style == 0) return brushAlpha == 0;
    if (paint->style == 1) return penAlpha == 0;
    return brushAlpha == 0 && penAlpha == 0;
}
KOALA_INTEROP_DIRECT_1(Paint_HasNothingToDraw, KBoolean, KNativePointer)
