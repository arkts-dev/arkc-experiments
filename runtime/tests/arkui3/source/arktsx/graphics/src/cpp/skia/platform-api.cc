/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include <stdio.h>
#include <assert.h>

#include "graphics.h"
#include "common-redrawer.h"
#include "encode/SkJpegEncoder.h"
#include "encode/SkPngEncoder.h"
#include "SkBitmap.h"
#include "SkStream.h"

#include "graphics-interop.h"

#ifdef SK_BUILD_FOR_WIN
#include <windows.h>
#endif

KOALA_ANI_INTEROP_MODULE_CLASSPATH(GraphicsNativeModule, "arktsx.graphics.generated.framework.GraphicsNativeModule")

extern peerFactory_t getHeadlessPeerFactory();
#ifndef ARKUI3_HEADLESS_ONLY
extern peerFactory_t getSystemPeerFactory();
#endif

void impl_Graphics_SetPlatformAPI(InteropVMContext context) {
    // Platform API is set, but peer factory is selected per-call in CreateRedrawerPeer
    // Keep this for backward compatibility
}
KOALA_INTEROP_CTX_V0(Graphics_SetPlatformAPI)

KNativePointer impl_Graphics_CreateRedrawerPeer(KBoolean headless) {
    // TODO: implement release of peer.
    peerFactory_t factory = headless ? getHeadlessPeerFactory()
#ifndef ARKUI3_HEADLESS_ONLY
        : getSystemPeerFactory()
#else
        : nullptr
#endif
        ;
    assert(factory != nullptr);
    RedrawerPeerBase* peer = factory();
    LOGI("impl_Graphics_CreateRedrawerPeer: peer=%p", peer);
    return graphics_register_ptr(peer);
}
KOALA_INTEROP_DIRECT_1(Graphics_CreateRedrawerPeer, KNativePointer, KBoolean)

KNativePointer impl_Graphics_InitRedrawer(KFloat scale, KNativePointer peerPtr, KNativePointer framePtr) {
    auto peer = graphics_ptr<RedrawerPeerBase>(peerPtr);
    auto data = sk_sp<RedrawerData>(new RedrawerData(scale, peer, framePtr));
    return graphics_register_ptr(data.release());
}
KOALA_INTEROP_DIRECT_3(Graphics_InitRedrawer, KNativePointer, KFloat, KNativePointer, KNativePointer)

void impl_Graphics_SetCallbacks(KNativePointer peerPtr, KInt* callbacks) {
    auto peer = graphics_ptr<RedrawerPeerBase>(peerPtr);
    peer->setCallbacks(callbacks);
}
KOALA_INTEROP_V2(Graphics_SetCallbacks, KNativePointer, KInt*)

KVMObjectHandle impl_Graphics_DrawPictureAsync(KVMContext vmContext, KNativePointer picturePtr, KNativePointer dataPtr) {
    SkPicture* picture = graphics_ptr<SkPicture>(picturePtr);
    // The DrawJob adopts this reference and drops it after replay; take one
    // more so the caller's Picture wrapper stays valid past the draw. Release
    // with Graphics_UnrefPicture when the wrapper is done with the object.
    picture->ref();
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    KVMObjectHandle result = nullptr;
    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    performDrawOperationAsync(*deferred, data, picture, true, nullptr);
    return result;
}
KOALA_INTEROP_CTX_2(Graphics_DrawPictureAsync, KVMObjectHandle, KNativePointer, KNativePointer)

void impl_Graphics_DrawPictureSync(KNativePointer picturePtr, KNativePointer dataPtr) {
    SkPicture* picture = graphics_ptr<SkPicture>(picturePtr);
    picture->ref();
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    performDrawOperationSync(data, picture, true, nullptr);
}
KOALA_INTEROP_DIRECT_V2(Graphics_DrawPictureSync, KNativePointer, KNativePointer)

KVMObjectHandle impl_Graphics_DrawPictureWithDamageAsync(KVMContext vmContext, KNativePointer picturePtr, KNativePointer dataPtr, KBoolean fullRedraw, KInt* damage) {
    SkPicture* picture = graphics_ptr<SkPicture>(picturePtr);
    picture->ref();
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    KVMObjectHandle result = nullptr;
    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    performDrawOperationAsync(*deferred, data, picture, fullRedraw, damage);
    return result;
}
KOALA_INTEROP_CTX_4(Graphics_DrawPictureWithDamageAsync, KVMObjectHandle, KNativePointer, KNativePointer, KBoolean, KInt*)

void impl_Graphics_DrawPictureWithDamageSync(KNativePointer picturePtr, KNativePointer dataPtr, KBoolean fullRedraw, KInt* damage) {
    SkPicture* picture = graphics_ptr<SkPicture>(picturePtr);
    picture->ref();
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    performDrawOperationSync(data, picture, fullRedraw, damage);
}

void impl_Graphics_UnrefPicture(KNativePointer picturePtr) {
    SkPicture* picture = graphics_ptr<SkPicture>(picturePtr);
    if (picture) picture->unref();
}
KOALA_INTEROP_DIRECT_V1(Graphics_UnrefPicture, KNativePointer)

// On-demand capture of the retained (offscreen) render target — the surface
// that holds the visible frame under the damage-based redraw model. The
// readback runs as a job on the drawing worker (CaptureJob in
// common-redrawer.h): same lock/makeCurrent discipline as draws, nothing
// retained per frame, and the caller's VM thread is not blocked. The promise
// resolves when the encoded PNG+JPEG are stored on the RedrawerData; the
// ArkTS side then drains them with Graphics_TakeCapturedData.
KVMObjectHandle impl_Graphics_CaptureRetainedAsync(KVMContext vmContext, KNativePointer dataPtr) {
    auto data = sk_ref_sp(graphics_ptr<RedrawerData>(dataPtr));
    KVMObjectHandle result = nullptr;
    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    if (!data) {
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }
    auto* job = new CaptureJob(*deferred, data);
    job->Queue();
    return result;
}
KOALA_INTEROP_CTX_1(Graphics_CaptureRetainedAsync, KVMObjectHandle, KNativePointer)

// Drain the encoded capture produced by the last CaptureJob. Returns empty
// (0-byte) data when nothing was captured — the generated wrapper does not
// null-check the pointer.
KNativePointer impl_Graphics_TakeCapturedData(KNativePointer dataPtr, KBoolean asJpeg) {
    sk_sp<SkData> taken;
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    if (data) {
        data->lock();
        if (asJpeg) {
            taken = std::move(data->capturedJpeg);
            data->capturedJpeg = nullptr;
        } else {
            taken = std::move(data->capturedPng);
            data->capturedPng = nullptr;
        }
        data->unlock();
    }
    if (!taken) taken = SkData::MakeEmpty();
    return graphics_register_ptr(taken.release());
}
KOALA_INTEROP_DIRECT_2(Graphics_TakeCapturedData, KNativePointer, KNativePointer, KBoolean)
KOALA_INTEROP_V4(Graphics_DrawPictureWithDamageSync, KNativePointer, KNativePointer, KBoolean, KInt*)

KBoolean impl_Graphics_CheckEvents(InteropVMContext vmContext, KNativePointer peerPtr, KInt timeoutUs) {
    auto peer = ptr<RedrawerPeerBase>(peerPtr);
    return peer->checkEventsWithContext(vmContext, peer, nullptr, timeoutUs);
}
KOALA_INTEROP_CTX_2(Graphics_CheckEvents, KBoolean, KNativePointer, KInt)

void impl_Graphics_PokeEvents(InteropVMContext vmContext, KNativePointer peerPtr) {
    auto peer = ptr<RedrawerPeerBase>(peerPtr);
    peer->pokeEventsWithContext(vmContext, peer, nullptr);
}
KOALA_INTEROP_CTX_V1(Graphics_PokeEvents, KNativePointer)

void impl_Graphics_AbandonRedrawer(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (data) {
        data->abandon();
        graphics_unregister_ptr(data);
        data->unref();
    }
}
KOALA_INTEROP_DIRECT_V1(Graphics_AbandonRedrawer, KNativePointer)

KNativePointer impl_Graphics_GetDirectContext(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    return data ? data->hwContext.get() : nullptr;
}
KOALA_INTEROP_DIRECT_1(Graphics_GetDirectContext, KNativePointer, KNativePointer)

KNativePointer impl_Graphics_getNativeWindow(KNativePointer dataPtr) {
    return graphics_ptr<RedrawerData>(dataPtr)->frame;
}
KOALA_INTEROP_1(Graphics_getNativeWindow, KNativePointer, KNativePointer)

KNativePointer impl_Graphics_GetRedrawerPeer(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    return data ? reinterpret_cast<KNativePointer>(data->peer) : nullptr;
}
KOALA_INTEROP_DIRECT_1(Graphics_GetRedrawerPeer, KNativePointer, KNativePointer)

KNativePointer impl_Graphics_GetRedrawerFrame(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    return data ? data->frame : nullptr;
}
KOALA_INTEROP_DIRECT_1(Graphics_GetRedrawerFrame, KNativePointer, KNativePointer)

KNativePointer impl_Graphics_GetContentRoots() {
    auto* res = new std::vector<KNativePointer>();
#ifdef SK_BUILD_FOR_WIN
    int bufferSize = 256;
    char* drives = new char[bufferSize];
    DWORD ret = ::GetLogicalDriveStringsA(bufferSize, drives);
    while (ret > bufferSize) {
        delete[] drives;
        drives = new char[ret];
        bufferSize = ret;
        ret = ::GetLogicalDriveStringsA(bufferSize, drives);
    }

    char* drivePtr = drives;
    for (int i = 0; i < ret;) {
        res->push_back(graphics_register_ptr(new SkString(drivePtr)));

        int sectionSize = strlen(drivePtr) + 1;
        i += sectionSize;
        drivePtr += sectionSize;
    }
    delete[] drives;
#else
    res->push_back(new SkString("/"));
#endif
    return graphics_register_ptr(res);
}
KOALA_INTEROP_0(Graphics_GetContentRoots, KNativePointer)

#ifdef KOALA_WINDOWS
// The mingw skia prebuilt calls SkLoadICU() (SkLoadICU.h declares it
// out-of-line under _WIN32) but ships no definition — the datafile-mmap
// loader is MSVC-only. On mingw the ICU data is embedded in libicu.a and
// initialized by ICU's own udata glue, so there is nothing to load.
bool SkLoadICU() { return true; }
#endif
