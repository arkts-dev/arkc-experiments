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
#include "android-redrawer.h"

KOALA_ANI_INTEROP_MODULE_CLASSPATH(GraphicsNativeModule, "arktsx.graphics.generated.framework.GraphicsNativeModule")

extern peerFactory_t getSystemPeerFactory();
extern peerFactory_t getHeadlessPeerFactory();

void impl_Graphics_SetPlatformAPI(InteropVMContext context) {
    // Platform API is set, but peer factory is selected per-call in CreateRedrawerPeer
    // Keep this for backward compatibility
}
KOALA_INTEROP_CTX_V0(Graphics_SetPlatformAPI)

KNativePointer impl_Graphics_CreateRedrawerPeer(KBoolean headless) {
    // TODO: implement release of peer.
    peerFactory_t factory = headless ? getHeadlessPeerFactory() : getSystemPeerFactory();
    assert(factory != nullptr);
    RedrawerPeerBase* peer = factory();
    LOGI("impl_Graphics_CreateRedrawerPeer: peer=%p", peer);
    return graphics_register_ptr(peer);
}
KOALA_INTEROP_DIRECT_1(Graphics_CreateRedrawerPeer, KNativePointer, KBoolean)

KNativePointer impl_Graphics_InitRedrawer(KFloat scale, KNativePointer peerPtr, KNativePointer framePtr) {
    auto peer = graphics_ptr<RedrawerPeerBase>(peerPtr);
    auto data = new RedrawerData(scale, peer, framePtr);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_3(Graphics_InitRedrawer, KNativePointer, KFloat, KNativePointer, KNativePointer)

void impl_Graphics_SetCallbacks(KNativePointer peerPtr, KInt* callbacks) {
    auto peer = graphics_ptr<RedrawerPeerBase>(peerPtr);
    peer->setCallbacks(callbacks);
}
KOALA_INTEROP_V2(Graphics_SetCallbacks, KNativePointer, KInt*)

KVMObjectHandle impl_Graphics_DrawPictureAsync(KVMContext vmContext, KNativePointer picturePtr, KNativePointer dataPtr) {
    AndroidPictureData* picture = reinterpret_cast<AndroidPictureData*>(picturePtr);
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    KVMObjectHandle result = nullptr;
    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    performDrawOperationAsync(*deferred, data, picture);
    return result;
}
KOALA_INTEROP_CTX_2(Graphics_DrawPictureAsync, KVMObjectHandle, KNativePointer, KNativePointer)

void impl_Graphics_DrawPictureSync(KNativePointer picturePtr, KNativePointer dataPtr) {
    AndroidPictureData* picture = reinterpret_cast<AndroidPictureData*>(picturePtr);
    RedrawerData* data = graphics_ptr<RedrawerData>(dataPtr);
    performDrawOperationSync(data, picture);
}
KOALA_INTEROP_DIRECT_V2(Graphics_DrawPictureSync, KNativePointer, KNativePointer)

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

KNativePointer impl_Graphics_getDirectContext(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    return data ? data->hwContext : nullptr;
}
KOALA_INTEROP_1(Graphics_getDirectContext, KNativePointer, KNativePointer)

KNativePointer impl_Graphics_getNativeWindow(KNativePointer dataPtr) {
    return graphics_ptr<RedrawerData>(dataPtr)->frame;
}
KOALA_INTEROP_1(Graphics_getNativeWindow, KNativePointer, KNativePointer)

KNativePointer impl_Graphics_GetContentRoots() {
    auto* res = new std::vector<KNativePointer>();
    // Android: Return a single root ("/")
    res->push_back(graphics_register_ptr(new std::string("/")));
    return graphics_register_ptr(res);
}
KOALA_INTEROP_0(Graphics_GetContentRoots, KNativePointer)
