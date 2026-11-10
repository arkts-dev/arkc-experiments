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

#define LOG_TAG "GraphicsAndroidPath"

// Factory methods

KNativePointer impl_Path_Make() {
    jclass pathClass = findClass("android/graphics/Path");
    jmethodID pathConstructor = getEnv()->GetMethodID(pathClass, "<init>", "()V");
    jobject path = getEnv()->NewObject(pathClass, pathConstructor);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(path));
}
KOALA_INTEROP_DIRECT_0(Path_Make, KNativePointer)

KNativePointer impl_Path_MakeFromSVGString(const KStringPtr& svgString) {
    JNIEnv* env = getEnv();
    if (!env) return nullptr;

    // android.util.PathParser.createPathFromPathData(String) -> Path
    // Public since API 26 (Android 8.0). Parses SVG path data syntax
    // (M/m L/l H/h V/v C/c S/s Q/q T/t A/a Z/z), which is the subset
    // commonly used in icon/vector path data.
    //
    // On parse failure, PathParser returns null. We return nullptr (matching
    // the Skia backend) so getValid() reports the failure and the caller's
    // guard (pathPainterSVG / MultiPathPainterImpl) can discard the path and
    // log it, instead of silently drawing an empty path.
    jclass pathParserClass = findClass("android/util/PathParser");
    if (!pathParserClass) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "MakeFromSVGString: PathParser class not found (need API 26+)");
        return nullptr;
    }
    jmethodID createMethod = env->GetStaticMethodID(pathParserClass,
        "createPathFromPathData", "(Ljava/lang/String;)Landroid/graphics/Path;");
    if (!createMethod) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "MakeFromSVGString: createPathFromPathData method not found");
        return nullptr;
    }

    const char* svg = svgString.c_str();
    if (!svg) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
            "MakeFromSVGString: null input string");
        return nullptr;
    }

    jstring jSvg = env->NewStringUTF(svg);
    if (env->ExceptionCheck()) env->ExceptionClear();
    if (!jSvg) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "MakeFromSVGString: NewStringUTF returned null");
        return nullptr;
    }

    jobject path = env->CallStaticObjectMethod(pathParserClass, createMethod, jSvg);
    env->DeleteLocalRef(jSvg);
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
            "MakeFromSVGString: PathParser threw (length=%d)", svgString.length());
    }

    if (!path) {
        // Parse failure — return nullptr so getValid() reports it as invalid,
        // matching the Skia backend. The callers (pathPainterSVG, MultiPathPainter)
        // guard with getValid() before using the path.
        __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG,
            "MakeFromSVGString: parse failed, returning nullptr (length=%d)",
            svgString.length());
        return nullptr;
    }

    jobject globalRef = env->NewGlobalRef(path);
    env->DeleteLocalRef(path);

    return reinterpret_cast<KNativePointer>(globalRef);
}
KOALA_INTEROP_1(Path_MakeFromSVGString, KNativePointer, KStringPtr)

KBoolean impl_Path_Equals(KNativePointer lpPtr, KNativePointer rpPtr) {
    return reinterpret_cast<jobject>(lpPtr) == reinterpret_cast<jobject>(rpPtr);
}
KOALA_INTEROP_DIRECT_2(Path_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Path_GetValid(KNativePointer pathPtr) {
    // MakeFromSVGString returns nullptr on a parse failure (matching the Skia
    // backend), so a null pointer is the invalid state the caller guards on.
    return pathPtr != nullptr;
}
KOALA_INTEROP_DIRECT_1(Path_GetValid, KBoolean, KNativePointer)

// Path construction

void impl_Path_MoveTo(KNativePointer pathPtr, KFloat x, KFloat y) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Path", "moveTo",
        "(FF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(x), static_cast<jfloat>(y));
}
KOALA_INTEROP_DIRECT_V3(Path_MoveTo, KNativePointer, KFloat, KFloat)

void impl_Path_RMoveTo(KNativePointer pathPtr, KFloat dx, KFloat dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Path", "rMoveTo",
        "(FF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}
KOALA_INTEROP_DIRECT_V3(Path_RMoveTo, KNativePointer, KFloat, KFloat)

void impl_Path_LineTo(KNativePointer pathPtr, KFloat x, KFloat y) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Path", "lineTo",
        "(FF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(x), static_cast<jfloat>(y));
}
KOALA_INTEROP_DIRECT_V3(Path_LineTo, KNativePointer, KFloat, KFloat)

void impl_Path_RLineTo(KNativePointer pathPtr, KFloat dx, KFloat dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Path", "rLineTo",
        "(FF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}
KOALA_INTEROP_DIRECT_V3(Path_RLineTo, KNativePointer, KFloat, KFloat)

void impl_Path_QuadTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "quadTo",
        "(FFFF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(x1), static_cast<jfloat>(y1),
        static_cast<jfloat>(x2), static_cast<jfloat>(y2));
}
KOALA_INTEROP_DIRECT_V5(Path_QuadTo, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RQuadTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "rQuadTo",
        "(FFFF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(dx1), static_cast<jfloat>(dy1),
        static_cast<jfloat>(dx2), static_cast<jfloat>(dy2));
}
KOALA_INTEROP_DIRECT_V5(Path_RQuadTo, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Path_ConicTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2, KFloat weight) {
    // Android doesn't have conicTo, approximate with quadTo
    JniCaller<void, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "quadTo",
        "(FFFF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(x1), static_cast<jfloat>(y1),
        static_cast<jfloat>(x2), static_cast<jfloat>(y2));
}
KOALA_INTEROP_DIRECT_V6(Path_ConicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RConicTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2, KFloat w) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "rQuadTo",
        "(FFFF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(dx1), static_cast<jfloat>(dy1),
        static_cast<jfloat>(dx2), static_cast<jfloat>(dy2));
}
KOALA_INTEROP_DIRECT_V6(Path_RConicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_CubicTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2, KFloat x3, KFloat y3) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "cubicTo",
        "(FFFFFF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(x1), static_cast<jfloat>(y1),
        static_cast<jfloat>(x2), static_cast<jfloat>(y2),
        static_cast<jfloat>(x3), static_cast<jfloat>(y3));
}
KOALA_INTEROP_V7(Path_CubicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RCubicTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2, KFloat dx3, KFloat dy3) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "rCubicTo",
        "(FFFFFF)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(dx1), static_cast<jfloat>(dy1),
        static_cast<jfloat>(dx2), static_cast<jfloat>(dy2),
        static_cast<jfloat>(dx3), static_cast<jfloat>(dy3));
}
KOALA_INTEROP_DIRECT_V7(Path_RCubicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_ArcTo(KNativePointer pathPtr, KFloat rect[4], KFloat startAngle, KFloat sweepAngle, KBoolean forceMoveTo) {
    // Create RectF
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rect[0]), static_cast<jfloat>(rect[1]),
        static_cast<jfloat>(rect[2]), static_cast<jfloat>(rect[3]));

    JniCaller<void, jobject, jfloat, jfloat, jboolean>::invoke(
        "android/graphics/Path", "arcTo",
        "(Landroid/graphics/RectF;FFZ)V",
        reinterpret_cast<jobject>(pathPtr), rectF,
        static_cast<jfloat>(startAngle), static_cast<jfloat>(sweepAngle),
        static_cast<jboolean>(forceMoveTo));

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_V5(Path_ArcTo, KNativePointer, KFloat*, KFloat, KFloat, KBoolean)

void impl_Path_ClosePath(KNativePointer pathPtr) {
    JniCaller<void>::invoke(
        "android/graphics/Path", "close",
        "()V",
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_DIRECT_V1(Path_ClosePath, KNativePointer)

// Shape helpers

void impl_Path_AddRect(KNativePointer pathPtr, KFloat rect[4], KInt direction, KInt start) {
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rect[0]), static_cast<jfloat>(rect[1]),
        static_cast<jfloat>(rect[2]), static_cast<jfloat>(rect[3]));

    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirField = (direction == 0) ?
        getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;") :
        getEnv()->GetStaticFieldID(pathDirClass, "CCW", "Landroid/graphics/Path$Direction;");
    jobject dirObj = getEnv()->GetStaticObjectField(pathDirClass, dirField);

    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Path", "addRect",
        "(Landroid/graphics/RectF;Landroid/graphics/Path$Direction;)V",
        reinterpret_cast<jobject>(pathPtr), rectF, dirObj);

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_V4(Path_AddRect, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddOval(KNativePointer pathPtr, KFloat rect[4], KInt direction, KInt start) {
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rect[0]), static_cast<jfloat>(rect[1]),
        static_cast<jfloat>(rect[2]), static_cast<jfloat>(rect[3]));

    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirField = (direction == 0) ?
        getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;") :
        getEnv()->GetStaticFieldID(pathDirClass, "CCW", "Landroid/graphics/Path$Direction;");
    jobject dirObj = getEnv()->GetStaticObjectField(pathDirClass, dirField);

    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Path", "addOval",
        "(Landroid/graphics/RectF;Landroid/graphics/Path$Direction;)V",
        reinterpret_cast<jobject>(pathPtr), rectF, dirObj);

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_V4(Path_AddOval, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddCircle(KNativePointer pathPtr, KFloat x, KFloat y, KFloat radius, KInt direction) {
    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirField = (direction == 0) ?
        getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;") :
        getEnv()->GetStaticFieldID(pathDirClass, "CCW", "Landroid/graphics/Path$Direction;");
    jobject dirObj = getEnv()->GetStaticObjectField(pathDirClass, dirField);

    JniCaller<void, jfloat, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Path", "addCircle",
        "(FFFLandroid/graphics/Path$Direction;)V",
        reinterpret_cast<jobject>(pathPtr),
        static_cast<jfloat>(x), static_cast<jfloat>(y),
        static_cast<jfloat>(radius), dirObj);
}
KOALA_INTEROP_DIRECT_V5(Path_AddCircle, KNativePointer, KFloat, KFloat, KFloat, KInt)

void impl_Path_AddArc(KNativePointer pathPtr, KFloat rect[4], KFloat startAngle, KFloat sweepAngle) {
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rect[0]), static_cast<jfloat>(rect[1]),
        static_cast<jfloat>(rect[2]), static_cast<jfloat>(rect[3]));

    JniCaller<void, jobject, jfloat, jfloat>::invoke(
        "android/graphics/Path", "addArc",
        "(Landroid/graphics/RectF;FF)V",
        reinterpret_cast<jobject>(pathPtr), rectF,
        static_cast<jfloat>(startAngle), static_cast<jfloat>(sweepAngle));

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_V4(Path_AddArc, KNativePointer, KFloat*, KFloat, KFloat)

void impl_Path_AddRRect(KNativePointer pathPtr, KFloat rrect[12], KInt direction, KInt start) {
    // Android Path doesn't have direct addRRect, need to construct from components
    // For now, add as rect
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(rrect[0]), static_cast<jfloat>(rrect[1]),
        static_cast<jfloat>(rrect[2]), static_cast<jfloat>(rrect[3]));

    jclass pathDirClass = findClass("android/graphics/Path$Direction");
    jfieldID dirField = (direction == 0) ?
        getEnv()->GetStaticFieldID(pathDirClass, "CW", "Landroid/graphics/Path$Direction;") :
        getEnv()->GetStaticFieldID(pathDirClass, "CCW", "Landroid/graphics/Path$Direction;");
    jobject dirObj = getEnv()->GetStaticObjectField(pathDirClass, dirField);

    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Path", "addRect",
        "(Landroid/graphics/RectF;Landroid/graphics/Path$Direction;)V",
        reinterpret_cast<jobject>(pathPtr), rectF, dirObj);

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_V4(Path_AddRRect, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddPoly(KNativePointer pathPtr, KFloat* points, KInt count, KBoolean close) {
    // Create float array from points
    jfloatArray jPoints = getEnv()->NewFloatArray(count * 2);
    getEnv()->SetFloatArrayRegion(jPoints, 0, count * 2, reinterpret_cast<jfloat*>(points));

    JniCaller<void, jfloatArray, jboolean>::invoke(
        "android/graphics/Path", "addPath",
        "([FZ)V",
        reinterpret_cast<jobject>(pathPtr), jPoints, static_cast<jboolean>(close));

    getEnv()->DeleteLocalRef(jPoints);
}
KOALA_INTEROP_V4(Path_AddPoly, KNativePointer, KFloat*, KInt, KBoolean)

void impl_Path_AddPath(KNativePointer pathPtr, KNativePointer srcPtr, KBoolean extend) {
    JniCaller<void, jobject, jfloat, jfloat>::invoke(
        "android/graphics/Path", "addPath",
        "(Landroid/graphics/Path;FF)V",
        reinterpret_cast<jobject>(pathPtr),
        reinterpret_cast<jobject>(srcPtr), 0.0f, 0.0f);
}
KOALA_INTEROP_DIRECT_V3(Path_AddPath, KNativePointer, KNativePointer, KBoolean)

void impl_Path_Offset(KNativePointer pathPtr, KFloat dx, KFloat dy, KNativePointer dstPtr) {
    jobject dst = reinterpret_cast<jobject>(dstPtr);
    if (dst == nullptr) {
        JniCaller<void, jfloat, jfloat>::invoke(
            "android/graphics/Path", "offset",
            "(FF)V",
            reinterpret_cast<jobject>(pathPtr),
            static_cast<jfloat>(dx), static_cast<jfloat>(dy));
    } else {
        JniCaller<void, jfloat, jfloat, jobject>::invoke(
            "android/graphics/Path", "offset",
            "(FFLandroid/graphics/Path;)V",
            reinterpret_cast<jobject>(pathPtr),
            static_cast<jfloat>(dx), static_cast<jfloat>(dy), dst);
    }
}
KOALA_INTEROP_DIRECT_V4(Path_Offset, KNativePointer, KFloat, KFloat, KNativePointer)

void impl_Path_Transform(KNativePointer pathPtr, KFloat matrix[9], KNativePointer dstPtr, KBoolean pcBool) {
    jclass matrixClass = findClass("android/graphics/Matrix");
    jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
    jobject matrixObj = getEnv()->NewObject(matrixClass, matrixConstructor);

    // Set the matrix values
    jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
    getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrix));
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "setValues",
        "([F)V", matrixObj, jMatrixArr);

    jobject dst = reinterpret_cast<jobject>(dstPtr);
    if (dst == nullptr) {
        JniCaller<void, jobject>::invoke(
            "android/graphics/Path", "transform",
            "(Landroid/graphics/Matrix;)V",
            reinterpret_cast<jobject>(pathPtr), matrixObj);
    } else {
        JniCaller<void, jobject, jobject>::invoke(
            "android/graphics/Path", "transform",
            "(Landroid/graphics/Matrix;Landroid/graphics/Path;)V",
            reinterpret_cast<jobject>(pathPtr), matrixObj, dst);
    }

    getEnv()->DeleteLocalRef(jMatrixArr);
    getEnv()->DeleteLocalRef(matrixObj);
}
KOALA_INTEROP_V4(Path_Transform, KNativePointer, KFloat*, KNativePointer, KBoolean)

// Path info and properties

void impl_Path_GetBounds(KNativePointer pathPtr, KFloat bounds[4]) {
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "()V");
    jobject rectF = getEnv()->NewObject(rectFClass, rectFConstructor);

    JniCaller<void, jobject, jboolean>::invoke(
        "android/graphics/Path", "computeBounds",
        "(Landroid/graphics/RectF;Z)V",
        reinterpret_cast<jobject>(pathPtr), rectF, JNI_FALSE);

    // Get values from RectF
    jfieldID leftField = getEnv()->GetFieldID(rectFClass, "left", "F");
    jfieldID topField = getEnv()->GetFieldID(rectFClass, "top", "F");
    jfieldID rightField = getEnv()->GetFieldID(rectFClass, "right", "F");
    jfieldID bottomField = getEnv()->GetFieldID(rectFClass, "bottom", "F");

    bounds[0] = getEnv()->GetFloatField(rectF, leftField);
    bounds[1] = getEnv()->GetFloatField(rectF, topField);
    bounds[2] = getEnv()->GetFloatField(rectF, rightField);
    bounds[3] = getEnv()->GetFloatField(rectF, bottomField);

    getEnv()->DeleteLocalRef(rectF);
}
KOALA_INTEROP_V2(Path_GetBounds, KNativePointer, KFloat*)

KBoolean impl_Path_Contains(KNativePointer pathPtr, KFloat x, KFloat y) {
    // Android doesn't have contains, approximate with Region
    return false;
}
KOALA_INTEROP_DIRECT_3(Path_Contains, KBoolean, KNativePointer, KFloat, KFloat)

KBoolean impl_Path_IsEmpty(KNativePointer pathPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Path", "isEmpty",
        "()Z",
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_1(Path_IsEmpty, KBoolean, KNativePointer)

void impl_Path_Reset(KNativePointer pathPtr) {
    JniCaller<void>::invoke(
        "android/graphics/Path", "reset",
        "()V",
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_DIRECT_V1(Path_Reset, KNativePointer)

void impl_Path_Rewind(KNativePointer pathPtr) {
    JniCaller<void>::invoke(
        "android/graphics/Path", "rewind",
        "()V",
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_DIRECT_V1(Path_Rewind, KNativePointer)

KBoolean impl_Path_IsConvex(KNativePointer pathPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Path", "isConvex",
        "()Z",
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_1(Path_IsConvex, KBoolean, KNativePointer)

KInt impl_Path_GetPointsCount(KNativePointer pathPtr) {
    // Android doesn't expose point count directly
    return 0;
}
KOALA_INTEROP_DIRECT_1(Path_GetPointsCount, KInt, KNativePointer)

// Finalizer

KNativePointer impl_Path_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(Path_GetFinalizer, KNativePointer)
