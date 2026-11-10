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

static void deleteMatrix(OH_Drawing_Matrix* matrix) {
    graphics_unregister_ptr(matrix);
    OH_Drawing_MatrixDestroy(matrix);
}

KNativePointer impl_Matrix_GetFinalizer() {
    return fnPtr<OH_Drawing_Matrix>(&deleteMatrix);
}
KOALA_INTEROP_DIRECT_0(Matrix_GetFinalizer, KNativePointer)

KNativePointer impl_Matrix_Make() {
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixSetMatrix(matrix, 1, 0, 0, 0, 1, 0, 0, 0, 1);
    return graphics_register_ptr(matrix);
}
KOALA_INTEROP_0(Matrix_Make, KNativePointer)

KNativePointer impl_Matrix_MakeTranslate(KFloat dx, KFloat dy) {
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixSetMatrix(matrix, 1, 0, dx, 0, 1, dy, 0, 0, 1);
    return graphics_register_ptr(matrix);
}
KOALA_INTEROP_2(Matrix_MakeTranslate, KNativePointer, KFloat, KFloat)

KNativePointer impl_Matrix_MakeScale(KFloat sx, KFloat sy) {
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixSetMatrix(matrix, sx, 0, 0, 0, sy, 0, 0, 0, 1);
    return graphics_register_ptr(matrix);
}
KOALA_INTEROP_2(Matrix_MakeScale, KNativePointer, KFloat, KFloat)

KNativePointer impl_Matrix_MakeRotate(KFloat degrees) {
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixRotate(matrix, degrees, 0, 0);
    return graphics_register_ptr(matrix);
}
KOALA_INTEROP_1(Matrix_MakeRotate, KNativePointer, KFloat)

void impl_Matrix_SetTranslate(KNativePointer matrixPtr, KFloat dx, KFloat dy) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    OH_Drawing_MatrixSetMatrix(matrix, 1, 0, dx, 0, 1, dy, 0, 0, 1);
}
KOALA_INTEROP_V3(Matrix_SetTranslate, KNativePointer, KFloat, KFloat)

KBoolean impl_Matrix_SetRectToRect(KNativePointer matrixPtr, KFloat src[4], KFloat dst[4], KInt scaleToFit) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    OH_Drawing_MatrixSetMatrix(matrix, 1, 0, 0, 0, 1, 0, 0, 0, 1);
    return true;
}
KOALA_INTEROP_4(Matrix_SetRectToRect, KBoolean, KNativePointer, KFloat*, KFloat*, KInt)

KBoolean impl_Matrix_Invert(KNativePointer matrixPtr, KNativePointer inversePtr) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    auto* inverse = graphics_ptr<OH_Drawing_Matrix>(inversePtr);
    return OH_Drawing_MatrixInvert(matrix, inverse);
}
KOALA_INTEROP_2(Matrix_Invert, KBoolean, KNativePointer, KNativePointer)

void impl_Matrix_PreConcat(KNativePointer matrixPtr, KNativePointer otherPtr) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    auto* other = graphics_ptr<OH_Drawing_Matrix>(otherPtr);
    OH_Drawing_MatrixConcat(matrix, other, matrix);
}
KOALA_INTEROP_V2(Matrix_PreConcat, KNativePointer, KNativePointer)

void impl_Matrix_PostConcat(KNativePointer matrixPtr, KNativePointer otherPtr) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    auto* other = graphics_ptr<OH_Drawing_Matrix>(otherPtr);
    OH_Drawing_MatrixConcat(matrix, matrix, other);
}
KOALA_INTEROP_V2(Matrix_PostConcat, KNativePointer, KNativePointer)

void impl_Matrix_GetValues(KNativePointer matrixPtr, KFloat values[9]) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    // Original: OH_Drawing_MatrixGetValue(matrix, i / 3, i % 3) — took (matrix, row, col)
    // Fix: OH_Drawing_MatrixGetValue takes (matrix, index) where index is 0-8 (flat)
    for (int i = 0; i < 9; i++) {
        values[i] = OH_Drawing_MatrixGetValue(matrix, i);
    }
}
KOALA_INTEROP_V2(Matrix_GetValues, KNativePointer, KFloat*)

void impl_Matrix_SetValues(KNativePointer matrixPtr, KFloat values[9]) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    OH_Drawing_MatrixSetMatrix(matrix, values[0], values[1], values[2],
        values[3], values[4], values[5], values[6], values[7], values[8]);
}
KOALA_INTEROP_V2(Matrix_SetValues, KNativePointer, KFloat*)

void impl_Matrix_MapPoints(KNativePointer matrixPtr, KFloat pts[], KInt count) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    for (int i = 0; i < count; i++) {
        OH_Drawing_Point2D pt = { pts[2*i], pts[2*i+1] };
        OH_Drawing_MatrixMapPoints(matrix, &pt, &pt, 1);
        pts[2*i] = pt.x;
        pts[2*i+1] = pt.y;
    }
}
KOALA_INTEROP_V3(Matrix_MapPoints, KNativePointer, KFloat*, KInt)

KBoolean impl_Matrix_IsIdentity(KNativePointer matrixPtr) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    return OH_Drawing_MatrixIsIdentity(matrix);
}
KOALA_INTEROP_1(Matrix_IsIdentity, KBoolean, KNativePointer)

void impl_Matrix_Reset(KNativePointer matrixPtr) {
    auto* matrix = graphics_ptr<OH_Drawing_Matrix>(matrixPtr);
    OH_Drawing_MatrixSetMatrix(matrix, 1, 0, 0, 0, 1, 0, 0, 0, 1);
}
KOALA_INTEROP_V1(Matrix_Reset, KNativePointer)
