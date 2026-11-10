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

#include "android-interop.h"
#include <cstdio>
#include <cstring>

// Helper to create a KFloat[9] matrix array
std::unique_ptr<KFloat[]> androidGraphicsMatrix(KFloat* matrixArray) {
    if (matrixArray == nullptr)
        return std::unique_ptr<KFloat[]>(nullptr);
    else {
        std::unique_ptr<KFloat[]> ptr = std::make_unique<KFloat[]>(9);
        std::memcpy(ptr.get(), matrixArray, 9 * sizeof(KFloat));
        return ptr;
    }
}

RedrawerData::RedrawerData(KFloat scale, RedrawerPeerBase* peer, KNativePointer frame)
    : RedrawerDataBase{peer->getPhysicalWidth(peer->engine, frame),
                       peer->getPhysicalHeight(peer->engine, frame),
                       peer, frame, {}},
      useAndroidCanvas(true),
      androidPictureData(nullptr),
      hwContext(nullptr),
      surface(nullptr),
      canvas(nullptr) {
    fprintf(stderr, "Android RedrawerData: constructor start, scale=%f, peer=%p, frame=%p, physicalWidth=%d, physicalHeight=%d\n",
            scale, peer, frame, physicalWidth, physicalHeight);

    // Android: Skip GPU surface creation, use JavaBridge_Begin() later
    __android_log_print(ANDROID_LOG_DEBUG, "KOALA KOALA", "Scale is %f", scale);
    KFloat matrix[] = { scale, 0,     0,
                        0,     scale, 0,
                        0,     0,     1 };
    scaleMatrix = androidGraphicsMatrix(matrix);
}

RedrawerData::~RedrawerData() {
    fprintf(stderr, "Android RedrawerData: destructor\n");
}

void RedrawerData::abandon() {
    lock();

    // Android: No GPU resources to clean up
    useAndroidCanvas = false;
    androidPictureData = nullptr;

    unlock();
}
