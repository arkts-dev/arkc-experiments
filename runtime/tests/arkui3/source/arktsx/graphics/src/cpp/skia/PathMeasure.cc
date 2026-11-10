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

#include "SkPathMeasure.h"
#include "include/core/SkPathBuilder.h"
#include "common-interop.h"
#include "graphics-interop.h"

static void deletePathMeasure(SkPathMeasure* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_PathMeasure_GetFinalizer() {
    return fnPtr<SkPathMeasure>(&deletePathMeasure);
}
KOALA_INTEROP_DIRECT_0(PathMeasure_GetFinalizer, KNativePointer)

KNativePointer impl_PathMeasure_Make() {
    return graphics_register_ptr(new SkPathMeasure());
}
KOALA_INTEROP_DIRECT_0(PathMeasure_Make, KNativePointer)

KNativePointer impl_PathMeasure_MakePath(KNativePointer pathPtr, KBoolean forceClosed, KFloat resScale) {
    return graphics_register_ptr(new SkPathMeasure(graphics_ref<SkPath>(pathPtr), forceClosed, resScale));
}
KOALA_INTEROP_DIRECT_3(PathMeasure_MakePath, KNativePointer, KNativePointer, KBoolean, KFloat)

void impl_PathMeasure_SetPath(KNativePointer pmPtr, KNativePointer pathPtr, KBoolean forceClosed) {
    graphics_ptr<SkPathMeasure>(pmPtr)->setPath(graphics_ptr<SkPath>(pathPtr), forceClosed);
}
KOALA_INTEROP_DIRECT_V3(PathMeasure_SetPath, KNativePointer, KNativePointer, KBoolean)

KFloat impl_PathMeasure_GetLength(KNativePointer pmPtr) {
    return graphics_ptr<SkPathMeasure>(pmPtr)->getLength();
}
KOALA_INTEROP_DIRECT_1(PathMeasure_GetLength, KFloat, KNativePointer)

KBoolean impl_PathMeasure_GetPosition(KNativePointer pmPtr, KFloat distance, KFloat data[2]) {
    SkPoint position;
    if (graphics_ptr<SkPathMeasure>(pmPtr)->getPosTan(distance, &position, nullptr)) {
        data[0] = position.fX;
        data[1] = position.fY;
        return true;
    }

    return false;
}
KOALA_INTEROP_3(PathMeasure_GetPosition, KBoolean, KNativePointer, KFloat, KFloat*)

KBoolean impl_PathMeasure_GetTangent(KNativePointer pmPtr, KFloat distance, KFloat data[2]) {
    SkVector tangent;
    if (graphics_ptr<SkPathMeasure>(pmPtr)->getPosTan(distance, nullptr, &tangent)) {
        data[0] = tangent.fX;
        data[1] = tangent.fY;
        return true;
    }

    return false;
}
KOALA_INTEROP_3(PathMeasure_GetTangent, KBoolean, KNativePointer, KFloat, KFloat*)

KBoolean impl_PathMeasure_GetRSXform(KNativePointer pmPtr, KFloat distance, KFloat data[4]) {
    SkPoint position;
    SkVector tangent;
    if (graphics_ptr<SkPathMeasure>(pmPtr)->getPosTan(distance, &position, &tangent)) {
        data[0] = tangent.fX;
        data[1] = tangent.fY;
        data[2] = position.fX;
        data[3] = position.fY;
        return true;
    }

    return false;
}
KOALA_INTEROP_3(PathMeasure_GetRSXform, KBoolean, KNativePointer, KFloat, KFloat*)

KBoolean impl_PathMeasure_GetMatrix(KNativePointer pmPtr, KFloat distance, KBoolean getPosition, KBoolean getTangent, KFloat data[9]) {
    SkMatrix matrix;
    int flags = 0;

    if (getPosition)
        flags |= SkPathMeasure::MatrixFlags::kGetPosition_MatrixFlag;
    if (getTangent)
        flags |= SkPathMeasure::MatrixFlags::kGetTangent_MatrixFlag;

    if (graphics_ptr<SkPathMeasure>(pmPtr)->getMatrix(distance, &matrix, static_cast<SkPathMeasure::MatrixFlags>(flags))) {
        data[0] = matrix[0];
        data[1] = matrix[1];
        data[2] = matrix[2];
        data[3] = matrix[3];
        data[4] = matrix[4];
        data[5] = matrix[5];
        data[6] = matrix[6];
        data[7] = matrix[7];
        data[8] = matrix[8];

        return true;
    }

  return false;
}
KOALA_INTEROP_5(PathMeasure_GetMatrix, KBoolean, KNativePointer, KFloat, KBoolean, KBoolean, KFloat*)

KNativePointer impl_PathMeasure_GetSegment(KNativePointer pmPtr, KFloat startD, KFloat endD, KBoolean startWithMoveTo) {
    SkPathBuilder builder;
    auto result = graphics_ptr<SkPathMeasure>(pmPtr)->getSegment(startD, endD, &builder, startWithMoveTo);
    if (result) {
        return graphics_register_ptr(new SkPath(builder.detach()));
    }
    return nullptr;
}
KOALA_INTEROP_DIRECT_4(PathMeasure_GetSegment, KNativePointer, KNativePointer, KFloat, KFloat, KBoolean)

KBoolean impl_PathMeasure_GetClosed(KNativePointer pmPtr) {
    return graphics_ptr<SkPathMeasure>(pmPtr)->isClosed();
}
KOALA_INTEROP_DIRECT_1(PathMeasure_GetClosed, KBoolean, KNativePointer)

KBoolean impl_PathMeasure_NextContour(KNativePointer pmPtr) {
    return graphics_ptr<SkPathMeasure>(pmPtr)->nextContour();
}
KOALA_INTEROP_DIRECT_1(PathMeasure_NextContour, KBoolean, KNativePointer)
