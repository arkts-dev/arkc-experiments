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

#include "graphics-interop.h"
#include "SkMatrix.h"

static void deleteMatrix(SkMatrix* matrix) {
    graphics_unregister_ptr(matrix);
    delete matrix;
}

KNativePointer impl_Matrix_GetFinalizer() {
    return fnPtr<SkMatrix>(&deleteMatrix);
}
KOALA_INTEROP_DIRECT_0(Matrix_GetFinalizer, KNativePointer)

KNativePointer impl_Matrix_Make() {
    return graphics_register_ptr(new SkMatrix(SkMatrix::I()));
}
KOALA_INTEROP_0(Matrix_Make, KNativePointer)

KNativePointer impl_Matrix_MakeTranslate(KFloat dx, KFloat dy) {
    auto* m = new SkMatrix();
    m->setTranslate(dx, dy);
    return graphics_register_ptr(m);
}
KOALA_INTEROP_2(Matrix_MakeTranslate, KNativePointer, KFloat, KFloat)

KNativePointer impl_Matrix_MakeScale(KFloat sx, KFloat sy) {
    auto* m = new SkMatrix();
    m->setScale(sx, sy);
    return graphics_register_ptr(m);
}
KOALA_INTEROP_2(Matrix_MakeScale, KNativePointer, KFloat, KFloat)

KNativePointer impl_Matrix_MakeRotate(KFloat degrees) {
    auto* m = new SkMatrix();
    m->setRotate(degrees);
    return graphics_register_ptr(m);
}
KOALA_INTEROP_1(Matrix_MakeRotate, KNativePointer, KFloat)

void impl_Matrix_SetTranslate(KNativePointer matrixPtr, KFloat dx, KFloat dy) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    m->setTranslate(dx, dy);
}
KOALA_INTEROP_V3(Matrix_SetTranslate, KNativePointer, KFloat, KFloat)

KBoolean impl_Matrix_SetRectToRect(KNativePointer matrixPtr, KFloat src[4], KFloat dst[4], KInt scaleToFit) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    SkRect s = SkRect::MakeLTRB(src[0], src[1], src[2], src[3]);
    SkRect d = SkRect::MakeLTRB(dst[0], dst[1], dst[2], dst[3]);
    return m->setRectToRect(s, d, static_cast<SkMatrix::ScaleToFit>(scaleToFit));
}
KOALA_INTEROP_4(Matrix_SetRectToRect, KBoolean, KNativePointer, KFloat*, KFloat*, KInt)

KBoolean impl_Matrix_Invert(KNativePointer matrixPtr, KNativePointer inversePtr) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    auto* inv = graphics_ptr<SkMatrix>(inversePtr);
    return m->invert(inv);
}
KOALA_INTEROP_2(Matrix_Invert, KBoolean, KNativePointer, KNativePointer)

void impl_Matrix_PreConcat(KNativePointer matrixPtr, KNativePointer otherPtr) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    auto* o = graphics_ptr<SkMatrix>(otherPtr);
    m->preConcat(*o);
}
KOALA_INTEROP_V2(Matrix_PreConcat, KNativePointer, KNativePointer)

void impl_Matrix_PostConcat(KNativePointer matrixPtr, KNativePointer otherPtr) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    auto* o = graphics_ptr<SkMatrix>(otherPtr);
    m->postConcat(*o);
}
KOALA_INTEROP_V2(Matrix_PostConcat, KNativePointer, KNativePointer)

void impl_Matrix_GetValues(KNativePointer matrixPtr, KFloat values[9]) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    for (int i = 0; i < 9; i++) values[i] = m->get(i);
}
KOALA_INTEROP_V2(Matrix_GetValues, KNativePointer, KFloat*)

void impl_Matrix_SetValues(KNativePointer matrixPtr, KFloat values[9]) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    m->setAll(values[0], values[1], values[2],
              values[3], values[4], values[5],
              values[6], values[7], values[8]);
}
KOALA_INTEROP_V2(Matrix_SetValues, KNativePointer, KFloat*)

void impl_Matrix_MapPoints(KNativePointer matrixPtr, KFloat pts[], KInt count) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    m->mapPoints(SkSpan<SkPoint>{reinterpret_cast<SkPoint*>(pts), static_cast<size_t>(count)});
}
KOALA_INTEROP_V3(Matrix_MapPoints, KNativePointer, KFloat*, KInt)

KBoolean impl_Matrix_IsIdentity(KNativePointer matrixPtr) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    return m->isIdentity();
}
KOALA_INTEROP_1(Matrix_IsIdentity, KBoolean, KNativePointer)

void impl_Matrix_Reset(KNativePointer matrixPtr) {
    auto* m = graphics_ptr<SkMatrix>(matrixPtr);
    m->reset();
}
KOALA_INTEROP_V1(Matrix_Reset, KNativePointer)
