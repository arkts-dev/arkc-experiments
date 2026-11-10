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

#include <jni.h>
#include <android/log.h>
#include <atomic>
#include "android/bridges.h"
#include "koala-types.h"
#include "GraphicsCursor.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "graphics-interop-utils.h"
#include "SerializerBase.h"
#include "redrawer-peer-base.h"
#include "redrawer-data-base.h"
#include "drawing-worker.h"

// Android Picture structure - holds the RenderNode that was recorded
struct AndroidPictureData {
    jobject renderNode;  // RenderNode for vector mode (API 29+)
    jobject canvas;
    KFloat bounds[4];
    jboolean isVector;
    std::atomic<int> refCount{1};

    void ref() { refCount++; }
    void unref() {
        if (--refCount == 0) {
            JNIEnv* env = getEnv();
            if (canvas != nullptr) env->DeleteGlobalRef(canvas);
            if (renderNode != nullptr) env->DeleteGlobalRef(renderNode);
            delete this;
        }
    }
};

// RedrawerData for Android — uses Android Canvas via JNI
struct RedrawerData : public RedrawerDataBase {
    bool useAndroidCanvas;
    AndroidPictureData* androidPictureData;  // Instead of sk_sp<SkPicture>
    std::unique_ptr<KFloat[]> scaleMatrix;
    std::atomic<int> refCount{1};

    // Android doesn't use GPU context/surface/canvas
    void* hwContext;  // Always nullptr
    void* surface;    // Always nullptr
    void* canvas;     // Always nullptr

    RedrawerData(KFloat scale, RedrawerPeerBase* peer, KNativePointer frame);
    ~RedrawerData();
    void ref() { refCount++; }
    void unref() { if (--refCount == 0) delete this; }
    void abandon();
};

// Helper functions
void performDrawOperationSync(RedrawerData* data, AndroidPictureData* picture);
