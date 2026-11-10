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
#include <stdlib.h>

#include "graphics-interop.h"
#include "GraphicsCursor.h"
#include "common-redrawer.h"
#include "SkString.h"

#if defined(SK_BUILD_FOR_OHOS)
#include "interop-logging.h"
#include "arktsxcomponent.h"
#endif

KNativePointer impl_Graphics_GetFrame(KNativePointer peerPtr, const KStringPtr& titlePtr, int width, int height, int flags, int placement, int x, int y) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    peer->title.assign(titlePtr.c_str());
    return peer->getFrame ? peer->getFrame(peer->engine, peer, width, height, flags, placement, x, y) : peer;
}
KOALA_INTEROP_8(Graphics_GetFrame, KNativePointer, KNativePointer, KStringPtr, KInt, KInt, KInt, KInt, KInt, KInt)

void impl_Graphics_setFrameTitle(KNativePointer peerPtr, KNativePointer frame, const KStringPtr& titlePtr) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->setFrameTitle) peer->setFrameTitle(peer->engine, frame, titlePtr.c_str());
}
KOALA_INTEROP_V3(Graphics_setFrameTitle, KNativePointer, KNativePointer, KStringPtr)

KInt impl_Graphics_getFrameX(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameX ? peer->getFrameX(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameX, KInt, KNativePointer, KNativePointer)

KInt impl_Graphics_getFrameY(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameY ? peer->getFrameY(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameY, KInt, KNativePointer, KNativePointer)

KInt impl_Graphics_getFrameWidth(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameWidth ? peer->getFrameWidth(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameWidth, KInt, KNativePointer, KNativePointer)

KInt impl_Graphics_getFrameHeight(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameHeight ? peer->getFrameHeight(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameHeight, KInt, KNativePointer, KNativePointer)

KFloat impl_Graphics_GetContentScale(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getContentScale ? peer->getContentScale(peer->engine, frame) : 1.0f;
}
KOALA_INTEROP_DIRECT_2(Graphics_GetContentScale, KFloat, KNativePointer, KNativePointer)

void impl_Graphics_requestHaptic(KNativePointer peerPtr, KInt p1, KInt p2) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->requestHaptic) peer->requestHaptic(peer->engine, p1, p2);
}
KOALA_INTEROP_V3(Graphics_requestHaptic, KNativePointer, KInt, KInt)

KInt impl_Graphics_getOrientation(KNativePointer peerPtr) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getOrientation ? peer->getOrientation(peer->engine) : -1;
}
KOALA_INTEROP_1(Graphics_getOrientation, KInt, KNativePointer)

void impl_Graphics_SoftKeyboard(KNativePointer peerPtr, KBoolean show) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->softKeyboard) peer->softKeyboard(peer->engine, show);
}
KOALA_INTEROP_DIRECT_V2(Graphics_SoftKeyboard, KNativePointer, KBoolean)

void impl_Graphics_CommitInput(KNativePointer peerPtr) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->commitInput) peer->commitInput(peer->engine);
}
KOALA_INTEROP_DIRECT_V1(Graphics_CommitInput, KNativePointer)

/*
void impl_Graphics_askPermissions(KNativePointer peerPtr, KStringList perms) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->askPermissions) peer->askPermissions(peer->engine, perms);
}
KOALA_INTEROP_V2(Graphics_askPermissions, KNativePointer, KStringList)
*/
void impl_Graphics_SendRequest(KNativePointer peerPtr, KNativePointer frame, KInt type, KInt data1, KInt data2) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->sendRequest) peer->sendRequest(peer->engine, frame, type, data1, data2);
}
KOALA_INTEROP_DIRECT_V5(Graphics_SendRequest, KNativePointer, KNativePointer, KInt, KInt, KInt)

void impl_Graphics_SetCursor(KNativePointer peerPtr, KNativePointer frame, KInt cursor) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->setCursor) peer->setCursor(peer->engine, frame, static_cast<GraphicsCursor>(cursor));
}
KOALA_INTEROP_DIRECT_V3(Graphics_SetCursor, KNativePointer, KNativePointer, KInt)

void impl_Graphics_SetWindowIcon(KNativePointer peerPtr, KNativePointer frame, KNativePointer pixelsPtr, KInt width, KInt height) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->setWindowIcon) peer->setWindowIcon(peer->engine, frame, pixelsPtr, width, height);
}
KOALA_INTEROP_DIRECT_V5(Graphics_SetWindowIcon, KNativePointer, KNativePointer, KNativePointer, KInt, KInt)

void impl_Graphics_SetAppId(KNativePointer peerPtr, const KStringPtr& appId) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer) peer->appId = appId.c_str();
}
KOALA_INTEROP_V2(Graphics_SetAppId, KNativePointer, KStringPtr)

void impl_Graphics_ExitApp(KNativePointer peerPtr, KInt code) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->exitApp) peer->exitApp(peer->engine, code);
}
KOALA_INTEROP_V2(Graphics_ExitApp, KNativePointer, KInt)

void impl_Graphics_CloseFrame(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->closeFrame) peer->closeFrame(peer->engine, frame);
}
KOALA_INTEROP_DIRECT_V2(Graphics_CloseFrame, KNativePointer, KNativePointer)

void impl_Graphics_getGlobalPointer(KNativePointer peerPtr, KInt* pointer) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->getGlobalPointer) {
        peer->getGlobalPointer(peerPtr, pointer);
    }
}
KOALA_INTEROP_V2(Graphics_getGlobalPointer, KNativePointer, KInt*)

KStringPtr impl_Graphics_GetClipboardText(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (!data || !data->peer || !data->peer->readFromClipboard) {
        // todo: return KStringPtr(""), not KStringPtr() — ANI convertTo crashes on null KStringPtr
        return KStringPtr("");
    }
    char* text = data->peer->readFromClipboard(data->peer->engine, data->frame);
    if (!text) {
        // todo: return KStringPtr(""), not KStringPtr() — ANI convertTo crashes on null KStringPtr
        return KStringPtr("");
    }
    KStringPtr result(text);
    delete[] text;
    return result;
}
KOALA_INTEROP_1(Graphics_GetClipboardText, KStringPtr, KNativePointer)

void impl_Graphics_SetClipboardText(KNativePointer dataPtr, const KStringPtr& text) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (!data || !data->peer || !data->peer->writeToClipboard) {
        return;
    }
    data->peer->writeToClipboard(data->peer->engine, data->frame, text.c_str());
}
KOALA_INTEROP_V2(Graphics_SetClipboardText, KNativePointer, KStringPtr)

void impl_Graphics_SetClipboardData(KNativePointer dataPtr, KNativePointer bytesPtr, KInt length, const KStringPtr& mimeType) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (!data || !data->peer || !data->peer->writeClipboardData) {
        return;
    }
    data->peer->writeClipboardData(data->peer->engine, data->frame, reinterpret_cast<const void*>(bytesPtr), length, mimeType.c_str());
}
KOALA_INTEROP_V4(Graphics_SetClipboardData, KNativePointer, KNativePointer, KInt, KStringPtr)

void impl_Graphics_Exit(KInt code) {
    exit(0);
}
KOALA_INTEROP_DIRECT_V1(Graphics_Exit, KInt)

void impl_Graphics_SetClearColor(KInt color) {
#if defined(SK_BUILD_FOR_OHOS)
    XComponent::engine.clearColor = static_cast<uint32_t>(color);
#endif
}
KOALA_INTEROP_DIRECT_V1(Graphics_SetClearColor, KInt)
