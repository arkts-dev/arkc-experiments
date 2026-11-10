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

#include "SkPixelRef.h"
#include "common-interop.h"
#include "graphics-interop.h"
#include "RefCnt.h"

KNativePointer impl_PixelRef_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(PixelRef_GetFinalizer, KNativePointer)

KInt impl_PixelRef_GetWidth(KNativePointer prPtr) {
    return graphics_ptr<SkPixelRef>(prPtr)->width();
}
KOALA_INTEROP_DIRECT_1(PixelRef_GetWidth, KInt, KNativePointer)

KInt impl_PixelRef_GetHeight(KNativePointer prPtr) {
    return graphics_ptr<SkPixelRef>(prPtr)->height();
}
KOALA_INTEROP_DIRECT_1(PixelRef_GetHeight, KInt, KNativePointer)

KUInt impl_PixelRef_GetRowBytes(KNativePointer prPtr) {
    return graphics_ptr<SkPixelRef>(prPtr)->rowBytes();
}
KOALA_INTEROP_DIRECT_1(PixelRef_GetRowBytes, KUInt, KNativePointer)

KUInt impl_PixelRef_GetGenerationId(KNativePointer prPtr) {
    return graphics_ptr<SkPixelRef>(prPtr)->getGenerationID();
}
KOALA_INTEROP_DIRECT_1(PixelRef_GetGenerationId, KUInt, KNativePointer)

void impl_PixelRef_NotifyPixelsChanged(KNativePointer prPtr) {
    graphics_ptr<SkPixelRef>(prPtr)->notifyPixelsChanged();
}
KOALA_INTEROP_DIRECT_V1(PixelRef_NotifyPixelsChanged, KNativePointer)

KBoolean impl_PixelRef_GetImmutable(KNativePointer prPtr) {
    return graphics_ptr<SkPixelRef>(prPtr)->isImmutable();
}
KOALA_INTEROP_DIRECT_1(PixelRef_GetImmutable, KBoolean, KNativePointer)

void impl_PixelRef_SetImmutable(KNativePointer prPtr) {
    graphics_ptr<SkPixelRef>(prPtr)->setImmutable();
}
KOALA_INTEROP_DIRECT_V1(PixelRef_SetImmutable, KNativePointer)
