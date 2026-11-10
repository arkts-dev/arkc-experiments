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

#pragma once

#include "android-interop.h"
#include "android/bridges.h"
#include <android/log.h>
#include <memory>

template <class T>
class DrawJobWorker;

#ifdef KOALA_NAPI
template <>
class DrawJobWorker<Napi::Function> : public Napi::AsyncWorker {
public:
    DrawJobWorker(Napi::Function &callback) : Napi::AsyncWorker(callback) {}

    void OnOK() override {
        Napi::HandleScope scope(Env());
        Callback().Call({Napi::Boolean::New(Env(), true)});
    }
};
#endif

extern "C" jobject androidCanvasBegin();
extern "C" void androidCanvasEnd();

template <class T>
class DrawJob : public DrawJobWorker<T> {
public:
    DrawJob(T completer, RedrawerData* data, AndroidPictureData* picture)
        : DrawJobWorker<T>(completer), data(data) {
        data->ref();
        this->androidPictureData = picture;
        if (picture) picture->ref();
    }

    ~DrawJob() {
        data->unref();
        if (androidPictureData) androidPictureData->unref();
    }

    void Execute() override {
        if (DrawJobWorker<T>::lock) data->lock();
        extern void impl_Picture_Draw(KNativePointer, KNativePointer, KFloat[9], KNativePointer);

        jobject androidCanvas = androidCanvasBegin();

        if (androidCanvas) {
            // Reset canvas matrix to identity to ensure a known starting state.
            // lockHardwareCanvas() may return a canvas with a non-identity matrix
            // (e.g. density scaling), which would cause double-scaling when combined
            // with our scaleMatrix.
            JniCaller<void, jobject>::invoke("android/graphics/Canvas", "setMatrix",
                "(Landroid/graphics/Matrix;)V", androidCanvas, nullptr);

            JniCaller<void, jint>::invoke("android/graphics/Canvas", "drawColor",
                "(I)V", androidCanvas, static_cast<jint>(0xFF000000));

            if (androidPictureData != nullptr) {
                __android_log_print(ANDROID_LOG_INFO, "Graphics",
                    "DrawJob: Drawing Android picture %p renderNode=%p refCount=%d",
                    androidPictureData, androidPictureData->renderNode,
                    androidPictureData->refCount.load());

                impl_Picture_Draw(reinterpret_cast<KNativePointer>(androidPictureData),
                    reinterpret_cast<KNativePointer>(androidCanvas),
                    data->scaleMatrix.get(), nullptr);

                // Check for any JNI exceptions from the draw
                if (getEnv()->ExceptionCheck()) {
                    getEnv()->ExceptionDescribe();
                    getEnv()->ExceptionClear();
                    __android_log_print(ANDROID_LOG_ERROR, "Graphics",
                        "DrawJob: Exception during Picture_Draw");
                }
            } else {
                __android_log_print(ANDROID_LOG_WARN, "Graphics",
                    "DrawJob: No picture data to draw");
            }
        }

        androidCanvasEnd();

        if (androidCanvas) {
            getEnv()->DeleteLocalRef(androidCanvas);
        }

        if (DrawJobWorker<T>::lock) data->unlock();
    }

private:
    RedrawerData* data;
    AndroidPictureData* androidPictureData;
};

template <class T>
inline void performDrawOperationAsync(T completer, RedrawerData* data, AndroidPictureData* picture) {
    auto* job = new DrawJob<T>(completer, data, picture);
    job->Queue();
}
