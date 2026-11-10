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

#include "common-interop.h"
#include "SkCodec.h"
#include "graphics-interop.h"

static void deleteFrameInfo(SkCodec::FrameInfo* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_FrameInfo_GetFinalizer() {
    return fnPtr<SkCodec::FrameInfo>(&deleteFrameInfo);
}
KOALA_INTEROP_DIRECT_0(FrameInfo_GetFinalizer, KNativePointer)

KInt impl_FrameInfo_GetRequiredFrame(KNativePointer fiPtr) {
    return graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fRequiredFrame;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetRequiredFrame, KInt, KNativePointer)

KInt impl_FrameInfo_GetDuration(KNativePointer fiPtr) {
    return graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fDuration;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetDuration, KInt, KNativePointer)

KBoolean impl_FrameInfo_GetFullyReceived(KNativePointer fiPtr) {
    return graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fFullyReceived;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetFullyReceived, KBoolean, KNativePointer)

KInt impl_FrameInfo_GetAlphaType(KNativePointer fiPtr) {
    return static_cast<KInt>(graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fAlphaType);
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetAlphaType, KInt, KNativePointer)

KBoolean impl_FrameInfo_GetHasAlphaWithinBounds(KNativePointer fiPtr) {
    return graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fHasAlphaWithinBounds;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetHasAlphaWithinBounds, KBoolean, KNativePointer)

KInt impl_FrameInfo_GetDisposalMethod(KNativePointer fiPtr) {
    return static_cast<KInt>(graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fDisposalMethod);
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetDisposalMethod, KInt, KNativePointer)

KInt impl_FrameInfo_GetBlendMode(KNativePointer fiPtr) {
    return static_cast<KInt>(graphics_ptr<SkCodec::FrameInfo>(fiPtr)->fBlend);
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetBlendMode, KInt, KNativePointer)

void impl_FrameInfo_GetFrameRect(KNativePointer fiPtr, KInt result[4]) {
    auto instance = graphics_ptr<SkCodec::FrameInfo>(fiPtr);
    result[0] = instance->fFrameRect.left();
    result[1] = instance->fFrameRect.top();
    result[2] = instance->fFrameRect.right();
    result[3] = instance->fFrameRect.bottom();
}
KOALA_INTEROP_V2(FrameInfo_GetFrameRect, KNativePointer, KInt*)
