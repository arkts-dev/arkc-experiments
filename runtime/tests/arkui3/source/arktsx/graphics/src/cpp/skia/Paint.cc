/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include "SkColorFilter.h"
#include "SkImageFilter.h"
#include "SkMaskFilter.h"
#include "SkPaint.h"
#include "SkPathEffect.h"
#include "SkShader.h"
#include "SkBlender.h"
#include "include/core/SkPathBuilder.h"
#include "include/core/SkPathUtils.h"
#include "include/core/SkPathBuilder.h"

#include "common-interop.h"
#include "graphics-interop-utils.h"
#include <stdio.h>
#include <cstdlib>

SkPaint* toSkPaint(KNativePointer ptr) {
    return graphics_ptr<SkPaint>(ptr);
}

SkPaint& toSkPaintRef(KNativePointer ptr) {
    return graphics_ref<SkPaint>(ptr);
}

static void deletePaint(SkPaint* paint) {
    graphics_unregister_ptr(paint);
    delete paint;
}

KNativePointer impl_Paint_GetFinalizer(){
    return fnPtr<SkPaint>(&deletePaint);
}
KOALA_INTEROP_DIRECT_0(Paint_GetFinalizer, KNativePointer)

KNativePointer impl_Paint_Make() {
    SkPaint* paint = new SkPaint();
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_0(Paint_Make, KNativePointer)

KNativePointer impl_Paint_Clone(KNativePointer paintPtr) {
    SkPaint* source = graphics_ptr<SkPaint>(paintPtr);
    SkPaint* paint = new SkPaint(*source);
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_1(Paint_Clone, KNativePointer, KNativePointer)

KBoolean impl_Paint_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    return graphics_ref<SkPaint>(aPtr) == graphics_ref<SkPaint>(bPtr);
}
KOALA_INTEROP_DIRECT_2(Paint_Equals, KBoolean, KNativePointer, KNativePointer)

void impl_Paint_Reset(KNativePointer paintPtr) {
    graphics_ptr<SkPaint>(paintPtr)->reset();
}
KOALA_INTEROP_DIRECT_V1(Paint_Reset, KNativePointer)

KBoolean impl_Paint_GetIsAntiAlias(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->isAntiAlias();
}
KOALA_INTEROP_DIRECT_1(Paint_GetIsAntiAlias, KBoolean, KNativePointer)

void impl_Paint_SetIsAntiAlias(KNativePointer paintPtr, KBoolean value) {
    graphics_ptr<SkPaint>(paintPtr)->setAntiAlias(value);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetIsAntiAlias, KNativePointer, KBoolean)

KBoolean impl_Paint_GetIsDither(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->isDither();
}
KOALA_INTEROP_DIRECT_1(Paint_GetIsDither, KBoolean, KNativePointer)

void impl_Paint_SetIsDither(KNativePointer paintPtr, KBoolean value) {
    graphics_ptr<SkPaint>(paintPtr)->setDither(value);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetIsDither, KNativePointer, KBoolean)

KInt impl_Paint_GetColor(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->getColor();
}
KOALA_INTEROP_DIRECT_1(Paint_GetColor, KInt, KNativePointer)

void impl_Paint_SetColor(KNativePointer paintPtr, KInt color) {
    graphics_ptr<SkPaint>(paintPtr)->setColor(color);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetColor, KNativePointer, KInt)

void impl_Paint_GetColor4f(KNativePointer paintPtr, KFloat resultPtr[4]) {
    auto result = ptr<float>(resultPtr);
    SkColor4f color = graphics_ptr<SkPaint>(paintPtr)->getColor4f();

    result[0] = color.fR;
    result[1] = color.fG;
    result[2] = color.fB;
    result[3] = color.fA;
}
KOALA_INTEROP_V2(Paint_GetColor4f, KNativePointer, KFloat*)

void impl_Paint_SetColor4f(KNativePointer paintPtr, KFloat color4f[4]) {
    graphics_ptr<SkPaint>(paintPtr)->setColor4f({color4f[0], color4f[1], color4f[2], color4f[3]}, nullptr);
}
KOALA_INTEROP_V2(Paint_SetColor4f, KNativePointer, KFloat*)

KFloat impl_Paint_GetAlpha(KNativePointer paintPtr) {
  return graphics_ptr<SkPaint>(paintPtr)->getAlphaf();
}
KOALA_INTEROP_DIRECT_1(Paint_GetAlpha, KFloat, KNativePointer)

void impl_Paint_SetAlpha(KNativePointer paintPtr, KFloat alpha) {
  graphics_ptr<SkPaint>(paintPtr)->setAlphaf(alpha);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetAlpha, KNativePointer, KFloat);

KInt impl_Paint_GetMode(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->getStyle();
}
KOALA_INTEROP_DIRECT_1(Paint_GetMode, KInt, KNativePointer)

void impl_Paint_SetMode(KNativePointer paintPtr, KInt mode) {
    graphics_ptr<SkPaint>(paintPtr)->setStyle(static_cast<SkPaint::Style>(mode));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetMode, KNativePointer, KInt)

KFloat impl_Paint_GetStrokeWidth(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->getStrokeWidth();
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeWidth, KFloat, KNativePointer)

void impl_Paint_SetStrokeWidth(KNativePointer paintPtr, KFloat width) {
    graphics_ptr<SkPaint>(paintPtr)->setStrokeWidth(width);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeWidth, KNativePointer, KFloat)

KFloat impl_Paint_GetStrokeMiter(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->getStrokeMiter();
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeMiter, KFloat, KNativePointer)

void impl_Paint_SetStrokeMiter(KNativePointer paintPtr, KFloat miter) {
    graphics_ptr<SkPaint>(paintPtr)->setStrokeMiter(miter);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeMiter, KNativePointer, KFloat)

KInt impl_Paint_GetStrokeCap(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->getStrokeCap();
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeCap, KInt, KNativePointer)

void impl_Paint_SetStrokeCap(KNativePointer paintPtr, KInt cap) {
    graphics_ptr<SkPaint>(paintPtr)->setStrokeCap(static_cast<SkPaint::Cap>(cap));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeCap, KNativePointer, KInt)

KInt impl_Paint_GetStrokeJoin(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->getStrokeJoin();
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeJoin, KInt, KNativePointer)

void impl_Paint_SetStrokeJoin(KNativePointer paintPtr, KInt join) {
    graphics_ptr<SkPaint>(paintPtr)->setStrokeJoin(static_cast<SkPaint::Join>(join));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeJoin, KNativePointer, KInt)

KNativePointer impl_Paint_GetFillPath(KNativePointer paintPtr, KNativePointer srcPtr, KFloat resScale) {
    SkPathBuilder builder;
    skpathutils::FillPathWithPaint(graphics_ref<SkPath>(srcPtr), graphics_ref<SkPaint>(paintPtr), &builder, nullptr, SkMatrix::Scale(resScale, resScale));
    return graphics_register_ptr(new SkPath(builder.detach()));
}
KOALA_INTEROP_DIRECT_3(Paint_GetFillPath, KNativePointer, KNativePointer, KNativePointer, KFloat)

KNativePointer impl_Paint_GetFillPathCull(KNativePointer paintPtr, KNativePointer srcPtr,
                                                    KFloat rect[4], KFloat resScale) {
    SkPathBuilder builder;
    SkRect cull {rect[0], rect[1], rect[2], rect[3]};
    skpathutils::FillPathWithPaint(graphics_ref<SkPath>(srcPtr), graphics_ref<SkPaint>(paintPtr), &builder, &cull, SkMatrix::Scale(resScale, resScale));
    return graphics_register_ptr(new SkPath(builder.detach()));
}
KOALA_INTEROP_4(Paint_GetFillPathCull, KNativePointer, KNativePointer, KNativePointer, KFloat*, KFloat)

KNativePointer impl_Paint_GetMaskFilter(KNativePointer paintPtr) {
    return graphics_register_refptr(graphics_ptr<SkPaint>(paintPtr)->refMaskFilter().release());
}
KOALA_INTEROP_DIRECT_1(Paint_GetMaskFilter, KNativePointer, KNativePointer)

void impl_Paint_SetMaskFilter(KNativePointer paintPtr, KNativePointer filterPtr) {
    graphics_ptr<SkPaint>(paintPtr)->setMaskFilter(sk_ref_sp<SkMaskFilter>(graphics_ptr<SkMaskFilter>(filterPtr)));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetMaskFilter, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetImageFilter(KNativePointer paintPtr) {
    return graphics_register_refptr(graphics_ptr<SkPaint>(paintPtr)->refImageFilter().release());
}
KOALA_INTEROP_DIRECT_1(Paint_GetImageFilter, KNativePointer, KNativePointer)

void impl_Paint_SetImageFilter(KNativePointer paintPtr, KNativePointer filterPtr) {
    graphics_ptr<SkPaint>(paintPtr)->setImageFilter(sk_ref_sp<SkImageFilter>(graphics_ptr<SkImageFilter>(filterPtr)));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetImageFilter, KNativePointer, KNativePointer)

KInt impl_Paint_GetBlendMode(KNativePointer paintPtr) {
    return static_cast<KInt>(graphics_ptr<SkPaint>(paintPtr)->getBlendMode_or(SkBlendMode::kSrcOver));
}
KOALA_INTEROP_DIRECT_1(Paint_GetBlendMode, KInt, KNativePointer)

void impl_Paint_SetBlendMode(KNativePointer paintPtr, KInt mode) {
    graphics_ptr<SkPaint>(paintPtr)->setBlendMode(static_cast<SkBlendMode>(mode));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetBlendMode, KNativePointer, KInt)

KNativePointer impl_Paint_GetBlender(KNativePointer paintPtr) {
    return graphics_register_refptr(graphics_ptr<SkPaint>(paintPtr)->refBlender().release());
}
KOALA_INTEROP_DIRECT_1(Paint_GetBlender, KNativePointer, KNativePointer)

void impl_Paint_SetBlender(KNativePointer paintPtr, KNativePointer blenderPtr) {
    graphics_ptr<SkPaint>(paintPtr)->setBlender(sk_ref_sp(graphics_ptr<SkBlender>(blenderPtr)));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetBlender, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetPathEffect(KNativePointer paintPtr) {
    return graphics_register_refptr(graphics_ptr<SkPaint>(paintPtr)->refPathEffect().release());
}
KOALA_INTEROP_DIRECT_1(Paint_GetPathEffect, KNativePointer, KNativePointer)

void impl_Paint_SetPathEffect(KNativePointer paintPtr, KNativePointer pathEffectPtr) {
    graphics_ptr<SkPaint>(paintPtr)->setPathEffect(sk_ref_sp(graphics_ptr<SkPathEffect>(pathEffectPtr)));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetPathEffect, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetShader(KNativePointer paintPtr) {
    return graphics_register_refptr(graphics_ptr<SkPaint>(paintPtr)->refShader().release());
}
KOALA_INTEROP_DIRECT_1(Paint_GetShader, KNativePointer, KNativePointer)

void impl_Paint_SetShader(KNativePointer paintPtr, KNativePointer shaderPtr) {
    graphics_ptr<SkPaint>(paintPtr)->setShader(sk_ref_sp<SkShader>(graphics_ptr<SkShader>(shaderPtr)));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetShader, KNativePointer, KNativePointer)

KNativePointer impl_Paint_GetColorFilter(KNativePointer paintPtr) {
    return graphics_register_refptr(graphics_ptr<SkPaint>(paintPtr)->refColorFilter().release());
}
KOALA_INTEROP_DIRECT_1(Paint_GetColorFilter, KNativePointer, KNativePointer)

void impl_Paint_SetColorFilter(KNativePointer paintPtr, KNativePointer colorFilterPtr) {
    graphics_ptr<SkPaint>(paintPtr)->setColorFilter(sk_ref_sp<SkColorFilter>(graphics_ptr<SkColorFilter>(colorFilterPtr)));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetColorFilter, KNativePointer, KNativePointer)

KBoolean impl_Paint_HasNothingToDraw(KNativePointer paintPtr) {
    return graphics_ptr<SkPaint>(paintPtr)->nothingToDraw();
}
KOALA_INTEROP_DIRECT_1(Paint_HasNothingToDraw, KBoolean, KNativePointer)