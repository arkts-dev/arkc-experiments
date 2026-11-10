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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>
#include <map>

#define LOG_TAG "GraphicsAndroidCanvas"

// Factory methods

KNativePointer impl_CanvasBase_MakeFromBitmap(
  KNativePointer bitmapPtr, KInt surfacePropsInts[2]) {
    // For Android, create a Canvas from Bitmap
    jobject bitmap = reinterpret_cast<jobject>(bitmapPtr);
    jclass canvasClass = findClass("android/graphics/Canvas");
    jmethodID canvasConstructor = getEnv()->GetMethodID(canvasClass, "<init>", "(Landroid/graphics/Bitmap;)V");
    jobject canvas = getEnv()->NewObject(canvasClass, canvasConstructor, bitmap);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(canvas));
}
KOALA_INTEROP_2(CanvasBase_MakeFromBitmap, KNativePointer, KNativePointer, KInt*)

// Drawing methods

void impl_CanvasBase_DrawPoint(
  KNativePointer canvasPtr, KFloat x, KFloat y, KNativePointer paintPtr) {
    JniCaller<void, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Canvas", "drawPoint",
        "(FFLandroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(x), static_cast<jfloat>(y),
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_DrawPoint, KNativePointer, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawLine(
  KNativePointer canvasPtr, KFloat x0, KFloat y0, KFloat x1, KFloat y1, KNativePointer paintPtr) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Canvas", "drawLine",
        "(FFFFLandroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(x0), static_cast<jfloat>(y0),
        static_cast<jfloat>(x1), static_cast<jfloat>(y1),
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawLine, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawRect(
  KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer paintPtr) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Canvas", "drawRect",
        "(FFFFLandroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(left), static_cast<jfloat>(top),
        static_cast<jfloat>(right), static_cast<jfloat>(bottom),
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawRect, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawOval(
  KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer paintPtr) {
    // Create RectF object
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(left), static_cast<jfloat>(top),
        static_cast<jfloat>(right), static_cast<jfloat>(bottom));

    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Canvas", "drawOval",
        "(Landroid/graphics/RectF;Landroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr), rectF,
        reinterpret_cast<jobject>(paintPtr));

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawOval, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawCircle(
  KNativePointer canvasPtr, KFloat x, KFloat y, KFloat radius, KNativePointer paintPtr) {
    JniCaller<void, jfloat, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Canvas", "drawCircle",
        "(FFFLandroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(x), static_cast<jfloat>(y),
        static_cast<jfloat>(radius),
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_DrawCircle, KNativePointer, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawRRect(KNativePointer canvasPtr, KFloat rrect[12], KNativePointer paintPtr) {
    // Android Canvas doesn't have direct drawRRect, need to use Path
    // Create a Path and add a rounded rectangle
    jclass pathClass = findClass("android/graphics/Path");
    jmethodID pathConstructor = getEnv()->GetMethodID(pathClass, "<init>", "()V");
    jobject path = getEnv()->NewObject(pathClass, pathConstructor);

    // Create RectF for bounds
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rrect[0]), static_cast<jfloat>(rrect[1]),
        static_cast<jfloat>(rrect[2]), static_cast<jfloat>(rrect[3]));

    // Create radii array (8 floats: x1, y1, x2, y2, x3, y3, x4, y4 for each corner)
    jfloatArray jRadii = getEnv()->NewFloatArray(8);
    getEnv()->SetFloatArrayRegion(jRadii, 0, 8, reinterpret_cast<jfloat*>(rrect + 4));

    // Get Path.Direction (use CW for clockwise)
    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirField = getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;");
    jobject dirObj = getEnv()->GetStaticObjectField(pathDirClass, dirField);

    // Add rounded rectangle to path
    JniCaller<void, jobject, jfloatArray, jobject>::invoke(
        "android/graphics/Path", "addRoundRect",
        "(Landroid/graphics/RectF;[FLandroid/graphics/Path$Direction;)V",
        path, rectF, jRadii, dirObj);

    // Draw the path
    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Canvas", "drawPath",
        "(Landroid/graphics/Path;Landroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr), path,
        reinterpret_cast<jobject>(paintPtr));

    getEnv()->DeleteLocalRef(dirObj);
    getEnv()->DeleteLocalRef(jRadii);
    getEnv()->DeleteLocalRef(rectF);
    getEnv()->DeleteLocalRef(path);
}
KOALA_INTEROP_V3(CanvasBase_DrawRRect, KNativePointer, KFloat*, KNativePointer)

void impl_CanvasBase_DrawDRRect(KNativePointer canvasPtr,
                                KFloat orrect[12],
                                KFloat irrect[12],
                                KNativePointer paintPtr) {
    // Android Canvas doesn't have direct drawDRRect, need to use Path with fill type
    // Create a Path and add outer rounded rectangle
    jclass pathClass = findClass("android/graphics/Path");
    jmethodID pathConstructor = getEnv()->GetMethodID(pathClass, "<init>", "()V");
    jobject path = getEnv()->NewObject(pathClass, pathConstructor);

    // Set fill type to EVEN_ODD to create the hole effect
    jclass fillTypeClass = findClass("android/graphics/Path$FillType");
    jfieldID fillTypeField = getEnv()->GetStaticFieldID(fillTypeClass, "EVEN_ODD", "Landroid/graphics/Path$FillType;");
    jobject fillTypeObj = getEnv()->GetStaticObjectField(fillTypeClass, fillTypeField);
    JniCaller<void, jobject>::invoke(
        "android/graphics/Path", "setFillType",
        "(Landroid/graphics/Path$FillType;)V",
        path, fillTypeObj);

    // Create RectF for outer bounds
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject outerRectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(orrect[0]), static_cast<jfloat>(orrect[1]),
        static_cast<jfloat>(orrect[2]), static_cast<jfloat>(orrect[3]));

    // Create outer radii array
    jfloatArray jOuterRadii = getEnv()->NewFloatArray(8);
    getEnv()->SetFloatArrayRegion(jOuterRadii, 0, 8, reinterpret_cast<jfloat*>(orrect + 4));

    // Get Path.Direction
    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirFieldCW = getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;");
    jobject dirObjCW = getEnv()->GetStaticObjectField(pathDirClass, dirFieldCW);

    // Add outer rounded rectangle to path (CW direction)
    JniCaller<void, jobject, jfloatArray, jobject>::invoke(
        "android/graphics/Path", "addRoundRect",
        "(Landroid/graphics/RectF;[FLandroid/graphics/Path$Direction;)V",
        path, outerRectF, jOuterRadii, dirObjCW);

    // Create RectF for inner bounds
    jobject innerRectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(irrect[0]), static_cast<jfloat>(irrect[1]),
        static_cast<jfloat>(irrect[2]), static_cast<jfloat>(irrect[3]));

    // Create inner radii array
    jfloatArray jInnerRadii = getEnv()->NewFloatArray(8);
    getEnv()->SetFloatArrayRegion(jInnerRadii, 0, 8, reinterpret_cast<jfloat*>(irrect + 4));

    // Add inner rounded rectangle to path (CCW direction to create hole)
    jfieldID dirFieldCCW = getEnv()->GetStaticFieldID(pathDirClass, "CCW", "Landroid/graphics/Path$Direction;");
    jobject dirObjCCW = getEnv()->GetStaticObjectField(pathDirClass, dirFieldCCW);
    JniCaller<void, jobject, jfloatArray, jobject>::invoke(
        "android/graphics/Path", "addRoundRect",
        "(Landroid/graphics/RectF;[FLandroid/graphics/Path$Direction;)V",
        path, innerRectF, jInnerRadii, dirObjCCW);

    // Draw the path
    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Canvas", "drawPath",
        "(Landroid/graphics/Path;Landroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr), path,
        reinterpret_cast<jobject>(paintPtr));

    getEnv()->DeleteLocalRef(dirObjCCW);
    getEnv()->DeleteLocalRef(jInnerRadii);
    getEnv()->DeleteLocalRef(innerRectF);
    getEnv()->DeleteLocalRef(dirObjCW);
    getEnv()->DeleteLocalRef(jOuterRadii);
    getEnv()->DeleteLocalRef(outerRectF);
    getEnv()->DeleteLocalRef(fillTypeObj);
    getEnv()->DeleteLocalRef(path);
}
KOALA_INTEROP_V4(CanvasBase_DrawDRRect, KNativePointer, KFloat*, KFloat*, KNativePointer)

void impl_CanvasBase_DrawPath(
  KNativePointer canvasPtr, KNativePointer pathPtr, KNativePointer paintPtr) {
    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Canvas", "drawPath",
        "(Landroid/graphics/Path;Landroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        reinterpret_cast<jobject>(pathPtr),
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_DrawPath, KNativePointer, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawColor(
  KNativePointer canvasPtr, KInt color) {
    JniCaller<void, jint>::invoke(
        "android/graphics/Canvas", "drawColor",
        "(I)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jint>(color));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_DrawColor, KNativePointer, KInt)

void impl_CanvasBase_Clear(
  KNativePointer canvasPtr, KInt color) {
    // Android doesn't have clear(), use drawColor instead
    JniCaller<void, jint>::invoke(
        "android/graphics/Canvas", "drawColor",
        "(I)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jint>(color));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_Clear, KNativePointer, KInt)

void impl_CanvasBase_DrawPaint(
  KNativePointer canvasPtr, KNativePointer paintPtr) {
    // Use drawRect with full bounds for drawPaint
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Canvas", "drawRect",
        "(FFFFLandroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        -1e30f, -1e30f, 1e30f, 1e30f,
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_DrawPaint, KNativePointer, KNativePointer)

// State management

KInt impl_CanvasBase_Save(
  KNativePointer canvasPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Canvas", "save",
        "()I",
        reinterpret_cast<jobject>(canvasPtr));
}
KOALA_INTEROP_DIRECT_1(CanvasBase_Save, KInt, KNativePointer)

void impl_CanvasBase_Restore(
  KNativePointer canvasPtr) {
    JniCaller<void>::invoke(
        "android/graphics/Canvas", "restore",
        "()V",
        reinterpret_cast<jobject>(canvasPtr));
}
KOALA_INTEROP_DIRECT_V1(CanvasBase_Restore, KNativePointer)

void impl_CanvasBase_RestoreToCount(
  KNativePointer canvasPtr, KInt saveCount) {
    JniCaller<void, jint>::invoke(
        "android/graphics/Canvas", "restoreToCount",
        "(I)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jint>(saveCount));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_RestoreToCount, KNativePointer, KInt)

KInt impl_CanvasBase_GetSaveCount(
  KNativePointer canvasPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Canvas", "getSaveCount",
        "()I",
        reinterpret_cast<jobject>(canvasPtr));
}
KOALA_INTEROP_DIRECT_1(CanvasBase_GetSaveCount, KInt, KNativePointer)

KInt impl_CanvasBase_SaveLayer(
  KNativePointer canvasPtr, KNativePointer paintPtr) {
    // Android saveLayer requires bounds
    // Create a temporary RectF for the entire canvas
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor, 0, 0, 1e30f, 1e30f);

    jint saveCount = JniCaller<jint, jobject, jobject>::invoke(
        "android/graphics/Canvas", "saveLayer",
        "(Landroid/graphics/RectF;Landroid/graphics/Paint;)I",
        reinterpret_cast<jobject>(canvasPtr), rectF,
        reinterpret_cast<jobject>(paintPtr));

    getEnv()->DeleteLocalRef(rectF);
    return saveCount;
}
KOALA_INTEROP_DIRECT_2(CanvasBase_SaveLayer, KInt, KNativePointer, KNativePointer)

// Transform methods

void impl_CanvasBase_Translate(
  KNativePointer canvasPtr, KFloat dx, KFloat dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "translate",
        "(FF)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Translate, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Scale(
  KNativePointer canvasPtr, KFloat sx, KFloat sy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "scale",
        "(FF)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(sx), static_cast<jfloat>(sy));
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Scale, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Rotate(
  KNativePointer canvasPtr, KFloat degrees) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Canvas", "rotate",
        "(F)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(degrees));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_Rotate, KNativePointer, KFloat)

void impl_CanvasBase_RotatePivot(
  KNativePointer canvasPtr, KFloat deg, KFloat pivotX, KFloat pivotY) {
    JniCaller<void, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "rotate",
        "(FFF)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(deg), static_cast<jfloat>(pivotX), static_cast<jfloat>(pivotY));
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_RotatePivot, KNativePointer, KFloat, KFloat, KFloat)

void impl_CanvasBase_Skew(
  KNativePointer canvasPtr, KFloat sx, KFloat sy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "skew",
        "(FF)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(sx), static_cast<jfloat>(sy));
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Skew, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Concat(
  KNativePointer canvasPtr, KFloat matrixArr[9]) {
    // Create Matrix from array
    jclass matrixClass = findClass("android/graphics/Matrix");
    jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
    jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

    // Set the matrix values
    jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
    getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrixArr));
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "setValues",
        "([F)V", matrix, jMatrixArr);

    JniCaller<void, jobject>::invoke(
        "android/graphics/Canvas", "concat",
        "(Landroid/graphics/Matrix;)V",
        reinterpret_cast<jobject>(canvasPtr), matrix);

    getEnv()->DeleteLocalRef(jMatrixArr);
    getEnv()->DeleteLocalRef(matrix);
}
KOALA_INTEROP_V2(CanvasBase_Concat, KNativePointer, KFloat*)

void impl_CanvasBase_Concat44(
  KNativePointer canvasPtr, KFloat matrixArr[16]) {
    // Android doesn't support 4x4 matrices, extract 3x3 portion
    // 4x4 matrix layout:
    // [0]  [1]  [2]  [3]
    // [4]  [5]  [6]  [7]
    // [8]  [9]  [10] [11]
    // [12] [13] [14] [15]
    // 3x3 matrix layout:
    // [0] [1] [2]
    // [3] [4] [5]
    // [6] [7] [8]
    KFloat values33[9] = {
        matrixArr[0],  matrixArr[1],  matrixArr[3],   // scaleX, skewX, transX
        matrixArr[4],  matrixArr[5],  matrixArr[7],   // skewY, scaleY, transY
        matrixArr[12], matrixArr[13], matrixArr[15]   // persX, persY, persW
    };

    // Create Matrix from 3x3 array
    jclass matrixClass = findClass("android/graphics/Matrix");
    jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
    jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

    // Set the matrix values
    jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
    getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(values33));
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "setValues",
        "([F)V", matrix, jMatrixArr);

    JniCaller<void, jobject>::invoke(
        "android/graphics/Canvas", "concat",
        "(Landroid/graphics/Matrix;)V",
        reinterpret_cast<jobject>(canvasPtr), matrix);

    getEnv()->DeleteLocalRef(jMatrixArr);
    getEnv()->DeleteLocalRef(matrix);
}
KOALA_INTEROP_V2(CanvasBase_Concat44, KNativePointer, KFloat*)

void impl_CanvasBase_SetMatrix(
  KNativePointer canvasPtr, KFloat matrixArr[9]) {
    // Create Matrix from array
    jclass matrixClass = findClass("android/graphics/Matrix");
    jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
    jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

    // Set the matrix values
    jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
    getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrixArr));
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "setValues",
        "([F)V", matrix, jMatrixArr);

    JniCaller<void, jobject>::invoke(
        "android/graphics/Canvas", "setMatrix",
        "(Landroid/graphics/Matrix;)V",
        reinterpret_cast<jobject>(canvasPtr), matrix);

    getEnv()->DeleteLocalRef(jMatrixArr);
    getEnv()->DeleteLocalRef(matrix);
}
KOALA_INTEROP_V2(CanvasBase_SetMatrix, KNativePointer, KFloat*)

void impl_CanvasBase_ResetMatrix(
  KNativePointer canvasPtr) {
    JniCaller<void, jobject>::invoke(
        "android/graphics/Canvas", "setMatrix",
        "(Landroid/graphics/Matrix;)V",
        reinterpret_cast<jobject>(canvasPtr), nullptr);
}
KOALA_INTEROP_DIRECT_V1(CanvasBase_ResetMatrix, KNativePointer)

// Clipping methods

void impl_CanvasBase_ClipRect(
  KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom,
  KInt clipMode, KBoolean antiAlias) {
    // Android Canvas.clipRect uses Region.Op, which is similar to ClipMode
    JniCaller<jboolean, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "clipRect",
        "(FFFF)Z",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(left), static_cast<jfloat>(top),
        static_cast<jfloat>(right), static_cast<jfloat>(bottom));
}
KOALA_INTEROP_DIRECT_V7(CanvasBase_ClipRect, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KBoolean)

void impl_CanvasBase_ClipRRect(KNativePointer canvasPtr, KFloat rrect[12], KInt clipMode, KBoolean antiAlias) {
    // Android Canvas doesn't have direct clipRRect, need to use Path
    // Create a Path and add a rounded rectangle
    jclass pathClass = findClass("android/graphics/Path");
    jmethodID pathConstructor = getEnv()->GetMethodID(pathClass, "<init>", "()V");
    jobject path = getEnv()->NewObject(pathClass, pathConstructor);

    // Create RectF for bounds
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rrect[0]), static_cast<jfloat>(rrect[1]),
        static_cast<jfloat>(rrect[2]), static_cast<jfloat>(rrect[3]));

    // Create radii array (8 floats: x1, y1, x2, y2, x3, y3, x4, y4 for each corner)
    jfloatArray jRadii = getEnv()->NewFloatArray(8);
    getEnv()->SetFloatArrayRegion(jRadii, 0, 8, reinterpret_cast<jfloat*>(rrect + 4));

    // Get Path.Direction (use CW for clockwise)
    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirField = getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;");
    jobject dirObj = getEnv()->GetStaticObjectField(pathDirClass, dirField);

    // Add rounded rectangle to path
    JniCaller<void, jobject, jfloatArray, jobject>::invoke(
        "android/graphics/Path", "addRoundRect",
        "(Landroid/graphics/RectF;[FLandroid/graphics/Path$Direction;)V",
        path, rectF, jRadii, dirObj);

    // Clip with the path
    JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Canvas", "clipPath",
        "(Landroid/graphics/Path;)Z",
        reinterpret_cast<jobject>(canvasPtr), path);

    getEnv()->DeleteLocalRef(dirObj);
    getEnv()->DeleteLocalRef(jRadii);
    getEnv()->DeleteLocalRef(rectF);
    getEnv()->DeleteLocalRef(path);
}
KOALA_INTEROP_V4(CanvasBase_ClipRRect, KNativePointer, KFloat*, KInt, KBoolean)

void impl_CanvasBase_ClipPath(
  KNativePointer canvasPtr, KNativePointer pathPtr, KInt clipMode, KBoolean antiAlias) {
    // Android Canvas.clipPath uses Region.Op
    JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Canvas", "clipPath",
        "(Landroid/graphics/Path;)Z",
        reinterpret_cast<jobject>(canvasPtr),
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_ClipPath, KNativePointer, KNativePointer, KInt, KBoolean)

// Pixel operations

KBoolean impl_CanvasBase_ReadPixels(
  KNativePointer canvasPtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY) {
    // This is a complex operation that requires bitmap dimensions
    // For now, return false as not implemented
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ReadPixels not fully implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_4(CanvasBase_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_CanvasBase_WritePixels(
  KNativePointer canvasPtr, KNativePointer bitmapPtr, KInt x, KInt y) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "WritePixels not fully implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_4(CanvasBase_WritePixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

// Finalizer

KNativePointer impl_CanvasBase_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(CanvasBase_GetFinalizer, KNativePointer)

// Additional methods stubs for methods not directly supported in Android

void impl_CanvasBase_DrawArc(
  KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom,
  KFloat startAngle, KFloat sweepAngle, KBoolean includeCenter, KNativePointer paintPtr) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jfloat, jfloat, jboolean, jobject>::invoke(
        "android/graphics/Canvas", "drawArc",
        "(FFFFFFZLandroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr),
        static_cast<jfloat>(left), static_cast<jfloat>(top),
        static_cast<jfloat>(right), static_cast<jfloat>(bottom),
        static_cast<jfloat>(startAngle), static_cast<jfloat>(sweepAngle),
        static_cast<jboolean>(includeCenter),
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V9(CanvasBase_DrawArc, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KBoolean, KNativePointer)

void impl_CanvasBase_DrawDrawable(KNativePointer canvasPtr, KNativePointer drawablePtr, KFloat matrixArr[9]) {
    // DrawableData structure - picture field holds Android Picture
    struct DrawableData {
        jobject bitmap;
        jobject picture;     // Android Picture (was renderNode)
        jobject canvas;
        KFloat bounds[4];
        KInt generationId;
        jboolean isVector;
    };

    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    jobject destCanvas = reinterpret_cast<jobject>(canvasPtr);

    if (data->isVector) {
        // Vector mode: Draw Picture using drawPicture() (works on ALL canvas types)
        if (data->picture == nullptr) {
            return;
        }

        // Use save/restore so the matrix concat is temporary
        JniCaller<jint>::invoke("android/graphics/Canvas", "save", "()I", destCanvas);

        // Apply transformation matrix using concat
        if (matrixArr != nullptr) {
            jclass matrixClass = findClass("android/graphics/Matrix");
            jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
            jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

            jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
            getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrixArr));
            JniCaller<void, jfloatArray>::invoke(
                "android/graphics/Matrix", "setValues",
                "([F)V", matrix, jMatrixArr);
            getEnv()->DeleteLocalRef(jMatrixArr);

            JniCaller<void, jobject>::invoke(
                "android/graphics/Canvas", "concat",
                "(Landroid/graphics/Matrix;)V", destCanvas, matrix);

            getEnv()->DeleteLocalRef(matrix);
        }

        // Draw the Picture - works on Recording, Hardware, and Software canvases
        JniCaller<void, jobject>::invoke(
            "android/graphics/Canvas", "drawPicture",
            "(Landroid/graphics/Picture;)V", destCanvas, data->picture);

        JniCaller<void>::invoke("android/graphics/Canvas", "restore", "()V", destCanvas);
    } else {
        // Bitmap mode: Draw bitmap
        if (data->bitmap == nullptr) {
            __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "DrawDrawable: No bitmap to draw");
            return;
        }

        // Create a Matrix and set its values
        jclass matrixClass = findClass("android/graphics/Matrix");
        jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
        jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

        // Set the matrix values
        jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
        getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrixArr));
        JniCaller<void, jfloatArray>::invoke(
            "android/graphics/Matrix", "setValues",
            "([F)V", matrix, jMatrixArr);

        // Draw the bitmap with matrix
        JniCaller<void, jobject, jobject, jobject>::invoke(
            "android/graphics/Canvas", "drawBitmap",
            "(Landroid/graphics/Bitmap;Landroid/graphics/Matrix;Landroid/graphics/Paint;)V",
            destCanvas, data->bitmap, matrix, nullptr);

        getEnv()->DeleteLocalRef(jMatrixArr);
        getEnv()->DeleteLocalRef(matrix);
    }
}
KOALA_INTEROP_V3(CanvasBase_DrawDrawable, KNativePointer, KNativePointer, KFloat*)

// DrawPicture - delegates to impl_Picture_Draw for nested picture rendering
// Forward declaration from PictureRecorder.cc
extern void impl_Picture_Draw(KNativePointer, KNativePointer, KFloat[9], KNativePointer);

void impl_CanvasBase_DrawPicture(KNativePointer canvasPtr, KNativePointer picturePtr,
                                  KFloat matrixArr[9], KNativePointer paintPtr) {
    impl_Picture_Draw(picturePtr, canvasPtr, matrixArr, paintPtr);
}
KOALA_INTEROP_V4(CanvasBase_DrawPicture, KNativePointer, KNativePointer, KFloat*, KNativePointer)

// ShadowUtils stub - Android doesn't have native shadow drawing support
// This is a no-op stub that prevents crashes when shadow drawing is requested

void impl_ShadowUtils_DrawShadow(KNativePointer canvasPtr, KNativePointer pathPtr,
                                  KFloat zPlane[3], KFloat lightPos[3], KFloat lightRadius,
                                  KInt ambientColor, KInt spotColor,
                                  KBoolean transparentOccluder, KBoolean geometricOnly) {
    // Android doesn't have native shadow drawing like Skia
    // This is a stub that prevents crashes - shadows will not be rendered
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
        "DrawShadow: Shadow drawing not supported on Android (no-op)");
    // No-op - shadows are not drawn
}
KOALA_INTEROP_V9(ShadowUtils_DrawShadow, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat, KInt, KInt, KBoolean, KBoolean)

// Image drawing support

// Image data structure for Android - matches the one in Image.cc
struct ImageData {
    jobject bitmap;      // The Android Bitmap
    KInt width;          // Image width
    KInt height;         // Image height
    KInt refCount;       // Reference count for shared images
};

// DrawImageRect implementation for Android
void impl_CanvasBase_DrawImageRect(KNativePointer canvasPtr, KNativePointer imagePtr,
                                   KFloat srect[4], KFloat drect[4],
                                   KFloat samplingModePtr[3], KNativePointer paintPtr, KBoolean strict) {
    // Image pointer should be an ImageData* created by Image.makeFromEncoded
    ImageData* imageData = reinterpret_cast<ImageData*>(imagePtr);

    if (imageData == nullptr || imageData->bitmap == nullptr) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "DrawImageRect: null image or bitmap, imagePtr=%p", (void*)imagePtr);
        return;
    }

    // Create source and destination RectF
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");

    jobject srcRect = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(srect[0]), static_cast<jfloat>(srect[1]),
        static_cast<jfloat>(srect[2]), static_cast<jfloat>(srect[3]));

    jobject dstRect = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(drect[0]), static_cast<jfloat>(drect[1]),
        static_cast<jfloat>(drect[2]), static_cast<jfloat>(drect[3]));

    // Draw the bitmap with source and destination rectangles
    JniCaller<void, jobject, jobject, jobject, jobject>::invoke(
        "android/graphics/Canvas", "drawBitmap",
        "(Landroid/graphics/Bitmap;Landroid/graphics/RectF;Landroid/graphics/RectF;Landroid/graphics/Paint;)V",
        reinterpret_cast<jobject>(canvasPtr), imageData->bitmap, srcRect, dstRect,
        reinterpret_cast<jobject>(paintPtr));

    getEnv()->DeleteLocalRef(dstRect);
    getEnv()->DeleteLocalRef(srcRect);
}
KOALA_INTEROP_V7(CanvasBase_DrawImageRect, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat*, KNativePointer, KBoolean)

// DrawImageNine implementation for Android (nine-patch scaling)
void impl_CanvasBase_DrawImageNine(KNativePointer canvasPtr, KNativePointer imagePtr,
                                   KInt crBuf[4], KFloat dsBuf[4],
                                   KInt filterMode, KNativePointer paintPtr) {
    // Android doesn't have native nine-patch bitmap drawing
    // Fall back to simple stretch using DrawImageRect

    ImageData* imageData = reinterpret_cast<ImageData*>(imagePtr);

    if (imageData == nullptr || imageData->bitmap == nullptr) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "DrawImageNine: null image or bitmap, imagePtr=%p", (void*)imagePtr);
        return;
    }

    // Get bitmap dimensions
    KFloat srect[4] = {0, 0, static_cast<KFloat>(imageData->width), static_cast<KFloat>(imageData->height)};
    KFloat drect[4] = {dsBuf[0], dsBuf[1], dsBuf[2], dsBuf[3]};

    // Use DrawImageRect for simple stretch
    impl_CanvasBase_DrawImageRect(canvasPtr, imagePtr, srect, drect, nullptr, paintPtr, false);

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "DrawImageNine: using simple stretch (nine-patch not fully supported)");
}
KOALA_INTEROP_V6(CanvasBase_DrawImageNine, KNativePointer, KNativePointer, KInt*, KFloat*, KInt, KNativePointer)

// Additional drawing methods that were missing

void impl_CanvasBase_DrawPoints(KNativePointer canvasPtr, KInt mode, KFloat* coords, KNativePointer paintPtr) {
    // Android doesn't have direct drawPoints, draw each point individually
    KInt count = static_cast<KInt>(coords[0]);
    coords = coords + 1;

    for (int i = 0; i < count; i++) {
        JniCaller<void, jfloat, jfloat, jobject>::invoke(
            "android/graphics/Canvas", "drawPoint",
            "(FFLandroid/graphics/Paint;)V",
            reinterpret_cast<jobject>(canvasPtr),
            static_cast<jfloat>(coords[2 * i]),
            static_cast<jfloat>(coords[2 * i + 1]),
            reinterpret_cast<jobject>(paintPtr));
    }
}
KOALA_INTEROP_V4(CanvasBase_DrawPoints, KNativePointer, KInt, KFloat*, KNativePointer)

KInt impl_CanvasBase_SaveLayerRect(KNativePointer canvasPtr,
                                   KFloat rect[4],
                                   KNativePointer paintPtr, KInt flag) {
    // Create RectF for bounds
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rect[0]), static_cast<jfloat>(rect[1]),
        static_cast<jfloat>(rect[2]), static_cast<jfloat>(rect[3]));

    jint saveCount = JniCaller<jint, jobject, jobject>::invoke(
        "android/graphics/Canvas", "saveLayer",
        "(Landroid/graphics/RectF;Landroid/graphics/Paint;)I",
        reinterpret_cast<jobject>(canvasPtr), rectF,
        reinterpret_cast<jobject>(paintPtr));

    getEnv()->DeleteLocalRef(rectF);
    return saveCount;
}
KOALA_INTEROP_4(CanvasBase_SaveLayerRect, KInt, KNativePointer, KFloat*, KNativePointer, KInt)

void impl_CanvasBase_GetLocalToDevice(KNativePointer canvasPtr, KFloat resultingFloats[16]) {
    // Android doesn't have 4x4 matrix support, return identity with 3x3 portion
    for (int i = 0; i < 16; i++) {
        resultingFloats[i] = 0.0f;
    }
    resultingFloats[0] = 1.0f;  // scaleX
    resultingFloats[5] = 1.0f;  // scaleY
    resultingFloats[10] = 1.0f; // scaleZ (unused in 2D)
    resultingFloats[12] = 0.0f; // transX
    resultingFloats[13] = 0.0f; // transY
    resultingFloats[15] = 1.0f; // perspective

    // Try to get the current 3x3 matrix
    jclass matrixClass = findClass("android/graphics/Matrix");
    jobject matrix = getEnv()->NewObject(matrixClass, getEnv()->GetMethodID(matrixClass, "<init>", "()V"));

    // getMatrix is an instance method that fills the passed matrix
    JniCaller<void, jobject>::invoke(
        "android/graphics/Canvas", "getMatrix",
        "(Landroid/graphics/Matrix;)V",
        reinterpret_cast<jobject>(canvasPtr), matrix);

    jfloatArray values = getEnv()->NewFloatArray(9);
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "getValues",
        "([F)V", matrix, values);

    jfloat* matrixValues = getEnv()->GetFloatArrayElements(values, nullptr);
    // Map 3x3 to 4x4
    resultingFloats[0] = matrixValues[0];  // scaleX
    resultingFloats[1] = matrixValues[1];  // skewX
    resultingFloats[3] = matrixValues[2];  // transX
    resultingFloats[4] = matrixValues[3];  // skewY
    resultingFloats[5] = matrixValues[4];  // scaleY
    resultingFloats[7] = matrixValues[5];  // transY
    resultingFloats[12] = matrixValues[6]; // persX
    resultingFloats[13] = matrixValues[7]; // persY
    resultingFloats[15] = matrixValues[8]; // persW

    getEnv()->ReleaseFloatArrayElements(values, matrixValues, JNI_ABORT);
    getEnv()->DeleteLocalRef(values);
    getEnv()->DeleteLocalRef(matrix);
}
KOALA_INTEROP_V2(CanvasBase_GetLocalToDevice, KNativePointer, KFloat*)
