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

#define LOG_TAG "GraphicsAndroidDrawable"

// Drawable data structure for Android
struct DrawableData {
    jobject bitmap;       // The bitmap backing the drawable (for bitmap mode)
    jobject picture;      // Android Picture (replaces renderNode)
    jobject canvas;       // Canvas for drawing (optional, for getOnDrawCanvas)
    KFloat bounds[4];     // Bounds of the drawable
    KInt generationId;    // Generation ID for change tracking
    jboolean isVector;    // true = vector (Picture), false = bitmap
};

// Static counter for generation IDs
static KInt nextGenerationId = 1;

// Forward declaration for CanvasBase_DrawDrawable (implemented in Canvas.cc)
extern void impl_CanvasBase_DrawDrawable(KNativePointer canvasPtr, KNativePointer drawablePtr, KFloat matrixArr[9]);

// Factory methods

// Helper to create a Drawable from a bitmap (used by PictureRecorder)
static KNativePointer impl_Drawable_MakeFromBitmap(jobject bitmap) {
    if (bitmap == nullptr) {
        return nullptr;
    }
    DrawableData* data = new DrawableData();
    data->bitmap = getEnv()->NewGlobalRef(bitmap);
    data->picture = nullptr;
    data->canvas = nullptr;
    data->bounds[0] = 0;
    data->bounds[1] = 0;
    data->bounds[2] = 0;
    data->bounds[3] = 0;
    data->generationId = nextGenerationId++;
    data->isVector = JNI_FALSE;
    return reinterpret_cast<KNativePointer>(data);
}

KNativePointer impl_Drawable_Make() {
    DrawableData* data = new DrawableData();
    data->bitmap = nullptr;
    data->picture = nullptr;
    data->canvas = nullptr;
    data->bounds[0] = 0;
    data->bounds[1] = 0;
    data->bounds[2] = 0;
    data->bounds[3] = 0;
    data->generationId = nextGenerationId++;
    data->isVector = JNI_FALSE;
    return reinterpret_cast<KNativePointer>(data);
}
KOALA_INTEROP_0(Drawable_Make, KNativePointer)

// CustomDrawable stubs (not supported on Android)

KNativePointer impl_CustomDrawable_Make() {
    return impl_Drawable_Make();
}
KOALA_INTEROP_0(CustomDrawable_Make, KNativePointer)

void impl_CustomDrawable_Init(KNativePointer drawablePtr, KNativePointer onGetBounds, KNativePointer onDraw) {
}
KOALA_INTEROP_V3(CustomDrawable_Init, KNativePointer, KNativePointer, KNativePointer)

// Drawing methods

void impl_Drawable_Draw(KNativePointer drawablePtr, KNativePointer canvasPtr, KFloat matrixArr[9]) {
    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    jobject destCanvas = reinterpret_cast<jobject>(canvasPtr);

    if (data->isVector) {
        // Vector mode: Draw Picture
        if (data->picture == nullptr) {
            return;
        }

        // Save canvas state so the matrix concat is temporary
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

        // Draw the Picture
        JniCaller<void, jobject>::invoke(
            "android/graphics/Canvas", "drawPicture",
            "(Landroid/graphics/Picture;)V", destCanvas, data->picture);

        // Restore canvas state
        JniCaller<void>::invoke("android/graphics/Canvas", "restore", "()V", destCanvas);
    } else {
        // Bitmap mode: Draw bitmap
        if (data->bitmap == nullptr) {
            return;
        }

        jclass matrixClass = findClass("android/graphics/Matrix");
        jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
        jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

        jfloatArray jMatrixArr = getEnv()->NewFloatArray(9);
        getEnv()->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrixArr));
        JniCaller<void, jfloatArray>::invoke(
            "android/graphics/Matrix", "setValues",
            "([F)V", matrix, jMatrixArr);

        JniCaller<void, jobject, jobject, jobject>::invoke(
            "android/graphics/Canvas", "drawBitmap",
            "(Landroid/graphics/Bitmap;Landroid/graphics/Matrix;Landroid/graphics/Paint;)V",
            destCanvas, data->bitmap, matrix, nullptr);

        getEnv()->DeleteLocalRef(jMatrixArr);
        getEnv()->DeleteLocalRef(matrix);
    }
}
KOALA_INTEROP_V3(Drawable_Draw, KNativePointer, KNativePointer, KFloat*)

// Snapshot

KNativePointer impl_Drawable_MakePictureSnapshot(KNativePointer drawablePtr) {
    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    if (data->picture != nullptr) {
        jobject globalRef = getEnv()->NewGlobalRef(data->picture);
        return reinterpret_cast<KNativePointer>(globalRef);
    }
    if (data->bitmap != nullptr) {
        jobject globalRef = getEnv()->NewGlobalRef(data->bitmap);
        return reinterpret_cast<KNativePointer>(globalRef);
    }
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Drawable_MakePictureSnapshot, KNativePointer, KNativePointer)

// Properties

KInt impl_Drawable_GetGenerationId(KNativePointer drawablePtr) {
    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    return data->generationId;
}
KOALA_INTEROP_DIRECT_1(Drawable_GetGenerationId, KInt, KNativePointer)

void impl_Drawable_NotifyDrawingChanged(KNativePointer drawablePtr) {
    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    data->generationId = nextGenerationId++;
}
KOALA_INTEROP_DIRECT_V1(Drawable_NotifyDrawingChanged, KNativePointer)

void impl_Drawable_SetBounds(KNativePointer drawablePtr, KFloat rectBuf[4]) {
    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    data->bounds[0] = rectBuf[0];
    data->bounds[1] = rectBuf[1];
    data->bounds[2] = rectBuf[2];
    data->bounds[3] = rectBuf[3];
}
KOALA_INTEROP_V2(Drawable_SetBounds, KNativePointer, KFloat*)

KNativePointer impl_Drawable_GetOnDrawCanvas(KNativePointer drawablePtr) {
    DrawableData* data = reinterpret_cast<DrawableData*>(drawablePtr);
    if (data->canvas != nullptr) {
        return reinterpret_cast<KNativePointer>(data->canvas);
    }
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Drawable_GetOnDrawCanvas, KNativePointer, KNativePointer)

// CustomDrawable-specific methods

void impl_CustomDrawable_SetBounds(KNativePointer drawablePtr, KFloat rectBuf[4]) {
    impl_Drawable_SetBounds(drawablePtr, rectBuf);
}
KOALA_INTEROP_V2(CustomDrawable_SetBounds, KNativePointer, KFloat*)

// Finalizer

namespace {
    void drawableFinalizer(DrawableData* data) {
        JNIEnv* env = getEnv();
        if (data->bitmap != nullptr) {
            env->DeleteGlobalRef(data->bitmap);
        }
        if (data->picture != nullptr) {
            env->DeleteGlobalRef(data->picture);
        }
        if (data->canvas != nullptr) {
            env->DeleteGlobalRef(data->canvas);
        }
        delete data;
    }
}

KNativePointer impl_Drawable_GetFinalizer() {
    return fnPtr<DrawableData>(drawableFinalizer);
}
KOALA_INTEROP_DIRECT_0(Drawable_GetFinalizer, KNativePointer)
