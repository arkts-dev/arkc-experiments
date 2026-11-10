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
#include "android-interop.h"
#include <android/log.h>

#define LOG_TAG "GraphicsAndroidPictureRecorder"

// Forward declare Drawable structure (from Drawable.cc)
struct DrawableData {
    jobject bitmap;
    jobject picture;     // Android Picture (replaces renderNode)
    jobject canvas;
    KFloat bounds[4];
    KInt generationId;
    jboolean isVector;
};

// AndroidPictureData is defined in android-interop.h (shared with android-redrawer.h)

// Android PictureRecorder - uses android.graphics.Picture directly.
// Picture.beginRecording() returns a Canvas we can draw on, then we use
// drawPicture() for playback (works on ALL canvas types).
struct PictureRecorderData {
    jobject picture;       // android.graphics.Picture (Java object)
    jobject canvas;        // Canvas from beginRecording (global ref)
    KFloat bounds[4];
    jboolean recording;
};

// Helper: draw an Android Picture on a canvas with optional matrix transform
static void drawPictureOnCanvas(jobject destCanvas, jobject picture, KFloat matrix[9]) {
    JNIEnv* env = getEnv();

    JniCaller<jint>::invoke("android/graphics/Canvas", "save", "()I", destCanvas);

    // Apply transformation matrix
    if (matrix != nullptr) {
        jclass matrixClass = findClass("android/graphics/Matrix");
        jmethodID matrixConstructor = env->GetMethodID(matrixClass, "<init>", "()V");
        jobject jmatrix = env->NewObject(matrixClass, matrixConstructor);

        jfloatArray jMatrixArr = env->NewFloatArray(9);
        env->SetFloatArrayRegion(jMatrixArr, 0, 9, reinterpret_cast<jfloat*>(matrix));
        JniCaller<void, jfloatArray>::invoke(
            "android/graphics/Matrix", "setValues",
            "([F)V", jmatrix, jMatrixArr);
        env->DeleteLocalRef(jMatrixArr);

        JniCaller<void, jobject>::invoke(
            "android/graphics/Canvas", "concat",
            "(Landroid/graphics/Matrix;)V", destCanvas, jmatrix);
        env->DeleteLocalRef(jmatrix);
    }

    // Draw the Picture - works on ALL canvas types (Recording, Hardware, Software)
    JniCaller<void, jobject>::invoke(
        "android/graphics/Canvas", "drawPicture",
        "(Landroid/graphics/Picture;)V", destCanvas, picture);

    JniCaller<void>::invoke("android/graphics/Canvas", "restore", "()V", destCanvas);
}

// Factory methods

KNativePointer impl_PictureRecorder_Make() {
    PictureRecorderData* data = new PictureRecorderData();
    data->picture = nullptr;
    data->canvas = nullptr;
    data->bounds[0] = 0;
    data->bounds[1] = 0;
    data->bounds[2] = 0;
    data->bounds[3] = 0;
    data->recording = JNI_FALSE;
    return reinterpret_cast<KNativePointer>(data);
}
KOALA_INTEROP_DIRECT_0(PictureRecorder_Make, KNativePointer)

KNativePointer impl_PictureRecorder_BeginRecording(
    KNativePointer recorderPtr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    PictureRecorderData* data = reinterpret_cast<PictureRecorderData*>(recorderPtr);

    // Store bounds
    data->bounds[0] = left;
    data->bounds[1] = top;
    data->bounds[2] = right;
    data->bounds[3] = bottom;
    data->recording = JNI_TRUE;

    // Clean up any previous recording
    JNIEnv* env = getEnv();
    if (data->picture != nullptr) {
        env->DeleteGlobalRef(data->picture);
        data->picture = nullptr;
    }
    if (data->canvas != nullptr) {
        env->DeleteGlobalRef(data->canvas);
        data->canvas = nullptr;
    }

    // Tolerate degenerate dimensions.
    //
    // android.graphics.Picture.beginRecording(int, int) is documented to record
    // into a Canvas of the given size. On stock AOSP neither the Java layer nor
    // Skia's SkPictureRecorder reject width/height <= 0, but several OEM forks
    // (e.g. Huawei EMUI) throw IllegalArgumentException for non-positive values,
    // and an inverted rect (right < left / bottom < top) yields negative ints
    // via the static_cast above which is also undefined territory per vendor.
    //
    // The skia/rosen backends always return a usable canvas for a degenerate
    // cull rect; mirror that here by clamping the *recording* dimensions to
    // 1x1. The original (possibly 0x0 / inverted) bounds are preserved in
    // data->bounds above for FinishRecordingAs{Picture,Drawable}, so consumers
    // that report bounds still see what the caller asked for.
    KInt width = static_cast<KInt>(right - left);
    KInt height = static_cast<KInt>(bottom - top);

    if (width <= 0 || height <= 0) {
        __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG,
            "BeginRecording: Clamping degenerate dimensions (w=%d, h=%d) to 1x1",
            width, height);
        if (width <= 0) width = 1;
        if (height <= 0) height = 1;
    }

    // Create android.graphics.Picture and begin recording
    jclass pictureClass = findClass("android/graphics/Picture");
    if (pictureClass == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "BeginRecording: Failed to find Picture class");
        data->recording = JNI_FALSE;
        return nullptr;
    }

    jmethodID constructor = env->GetMethodID(pictureClass, "<init>", "()V");
    jobject picture = env->NewObject(pictureClass, constructor);
    if (picture == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "BeginRecording: Failed to create Picture");
        data->recording = JNI_FALSE;
        return nullptr;
    }

    // beginRecording(int width, int height) returns a Canvas
    jmethodID beginMethod = env->GetMethodID(pictureClass, "beginRecording",
        "(II)Landroid/graphics/Canvas;");
    if (beginMethod == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "BeginRecording: Failed to get beginRecording method");
        env->DeleteLocalRef(picture);
        data->recording = JNI_FALSE;
        return nullptr;
    }

    jobject canvas = env->CallObjectMethod(picture, beginMethod, width, height);
    if (canvas == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "BeginRecording: beginRecording returned null canvas");
        env->DeleteLocalRef(picture);
        data->recording = JNI_FALSE;
        return nullptr;
    }

    // Store global references
    data->picture = env->NewGlobalRef(picture);
    data->canvas = env->NewGlobalRef(canvas);
    env->DeleteLocalRef(picture);
    env->DeleteLocalRef(canvas);

    return reinterpret_cast<KNativePointer>(data->canvas);
}
KOALA_INTEROP_DIRECT_5(PictureRecorder_BeginRecording, KNativePointer, KNativePointer, KFloat, KFloat, KFloat, KFloat)

// Helper: end recording, returns Picture jobject (global ref, ownership transferred)
static jobject endRecordingAndGetPicture(PictureRecorderData* data) {
    if (!data->recording || data->picture == nullptr) {
        return nullptr;
    }
    data->recording = JNI_FALSE;

    JNIEnv* env = getEnv();

    // For android.graphics.Picture, recording ends implicitly when we stop
    // drawing on the canvas. Just clean up the canvas ref.
    if (data->canvas != nullptr) {
        env->DeleteGlobalRef(data->canvas);
        data->canvas = nullptr;
    }

    // Transfer ownership of the picture global ref to the caller
    jobject picture = data->picture;
    data->picture = nullptr;

    return picture;
}

KNativePointer impl_PictureRecorder_FinishRecordingAsPicture(KNativePointer recorderPtr) {
    PictureRecorderData* data = reinterpret_cast<PictureRecorderData*>(recorderPtr);

    jobject picture = endRecordingAndGetPicture(data);
    if (picture == nullptr) {
        return nullptr;
    }

    // Create an AndroidPictureData structure
    AndroidPictureData* pictureData = new AndroidPictureData();
    pictureData->bounds[0] = data->bounds[0];
    pictureData->bounds[1] = data->bounds[1];
    pictureData->bounds[2] = data->bounds[2];
    pictureData->bounds[3] = data->bounds[3];
    pictureData->canvas = nullptr;
    pictureData->isVector = JNI_TRUE;
    pictureData->renderNode = picture;  // Store Picture (reuses renderNode field)

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
        "FinishRecordingAsPicture: Created picture %p, bounds [%.0f,%.0f,%.0f,%.0f]",
        pictureData->renderNode, pictureData->bounds[0], pictureData->bounds[1],
        pictureData->bounds[2], pictureData->bounds[3]);

    return reinterpret_cast<KNativePointer>(pictureData);
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_FinishRecordingAsPicture, KNativePointer, KNativePointer)

KNativePointer impl_PictureRecorder_FinishRecordingAsPictureWithCull(
    KNativePointer recorderPtr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    return impl_PictureRecorder_FinishRecordingAsPicture(recorderPtr);
}
KOALA_INTEROP_DIRECT_5(PictureRecorder_FinishRecordingAsPictureWithCull, KNativePointer, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_PictureRecorder_FinishRecordingAsDrawable(KNativePointer recorderPtr) {
    PictureRecorderData* data = reinterpret_cast<PictureRecorderData*>(recorderPtr);

    jobject picture = endRecordingAndGetPicture(data);
    if (picture == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "FinishRecordingAsDrawable: Failed to get Picture");
        return nullptr;
    }

    // Create a DrawableData structure wrapping the Picture
    DrawableData* drawable = new DrawableData();
    drawable->bounds[0] = data->bounds[0];
    drawable->bounds[1] = data->bounds[1];
    drawable->bounds[2] = data->bounds[2];
    drawable->bounds[3] = data->bounds[3];
    drawable->generationId = 1;
    drawable->canvas = nullptr;
    drawable->bitmap = nullptr;
    drawable->isVector = JNI_TRUE;
    drawable->picture = picture;  // Store Picture (global ref, ownership transferred)

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
        "FinishRecordingAsDrawable: Created drawable with Picture %p, bounds [%.0f,%.0f,%.0f,%.0f]",
        drawable->picture, drawable->bounds[0], drawable->bounds[1],
        drawable->bounds[2], drawable->bounds[3]);

    return reinterpret_cast<KNativePointer>(drawable);
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_FinishRecordingAsDrawable, KNativePointer, KNativePointer)

// Getter for recording canvas

KNativePointer impl_PictureRecorder_GetRecordingCanvas(KNativePointer recorderPtr) {
    PictureRecorderData* data = reinterpret_cast<PictureRecorderData*>(recorderPtr);
    if (data->recording && data->canvas != nullptr) {
        return reinterpret_cast<KNativePointer>(data->canvas);
    }
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_GetRecordingCanvas, KNativePointer, KNativePointer)

// Finalizer

namespace {
    void pictureRecorderFinalizer(PictureRecorderData* data) {
        JNIEnv* env = getEnv();
        if (data->canvas != nullptr) {
            env->DeleteGlobalRef(data->canvas);
        }
        if (data->picture != nullptr) {
            env->DeleteGlobalRef(data->picture);
        }
        delete data;
    }
}

KNativePointer impl_PictureRecorder_GetFinalizer() {
    return fnPtr<PictureRecorderData>(pictureRecorderFinalizer);
}
KOALA_INTEROP_DIRECT_0(PictureRecorder_GetFinalizer, KNativePointer)

// Picture methods - uses drawPicture() which works on ALL canvas types

void impl_Picture_Draw(KNativePointer picturePtr, KNativePointer canvasPtr, KFloat matrix[9], KNativePointer paintPtr) {
    AndroidPictureData* pictureData = reinterpret_cast<AndroidPictureData*>(picturePtr);
    jobject destCanvas = reinterpret_cast<jobject>(canvasPtr);

    if (!pictureData || !pictureData->renderNode) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "Picture_Draw: No picture data");
        return;
    }

    drawPictureOnCanvas(destCanvas, pictureData->renderNode, matrix);

    // Check for JNI exceptions
    JNIEnv* env = getEnv();
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "Picture_Draw: Exception during drawPicture");
    }
}
KOALA_INTEROP_V4(Picture_Draw, KNativePointer, KNativePointer, KFloat*, KNativePointer)

KInt impl_Picture_GetApproximateBytesUsed(KNativePointer picturePtr) {
    return sizeof(AndroidPictureData);
}
KOALA_INTEROP_1(Picture_GetApproximateBytesUsed, KInt, KNativePointer)

KBoolean impl_Picture_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    return aPtr == bPtr;
}
KOALA_INTEROP_2(Picture_Equals, KBoolean, KNativePointer, KNativePointer)

void impl_Picture_GetBounds(KNativePointer picturePtr, KFloat bounds[4]) {
    AndroidPictureData* pictureData = reinterpret_cast<AndroidPictureData*>(picturePtr);
    if (pictureData) {
        bounds[0] = pictureData->bounds[0];
        bounds[1] = pictureData->bounds[1];
        bounds[2] = pictureData->bounds[2];
        bounds[3] = pictureData->bounds[3];
    } else {
        bounds[0] = 0;
        bounds[1] = 0;
        bounds[2] = 0;
        bounds[3] = 0;
    }
}
KOALA_INTEROP_V2(Picture_GetBounds, KNativePointer, KFloat*)

KNativePointer impl_Picture_MakeFromData(KNativePointer dataPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeFromData not supported for Android Picture");
    return nullptr;
}
KOALA_INTEROP_1(Picture_MakeFromData, KNativePointer, KNativePointer)

KNativePointer impl_Picture_SerializeToData(KNativePointer picturePtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "SerializeToData not supported for Android Picture");
    return nullptr;
}
KOALA_INTEROP_1(Picture_SerializeToData, KNativePointer, KNativePointer)

namespace {
    void pictureFinalizer(AndroidPictureData* data) {
        data->unref();
    }
}

KNativePointer impl_Picture_GetFinalizer() {
    return fnPtr<AndroidPictureData>(pictureFinalizer);
}
KOALA_INTEROP_DIRECT_0(Picture_GetFinalizer, KNativePointer)
