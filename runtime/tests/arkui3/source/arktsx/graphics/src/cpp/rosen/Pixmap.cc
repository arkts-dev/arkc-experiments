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

#include "rosen-interop.h"

KNativePointer impl_Pixmap_GetFinalizer() { return nullptr; }
KOALA_INTEROP_DIRECT_0(Pixmap_GetFinalizer, KNativePointer)

KNativePointer impl_Pixmap_MakeNull() { return nullptr; }
KOALA_INTEROP_DIRECT_0(Pixmap_MakeNull, KNativePointer)

KNativePointer impl_Pixmap_Make(KInt, KInt, KInt, KInt, KNativePointer, KInteropBuffer, KInt) { return nullptr; }
KOALA_INTEROP_7(Pixmap_Make, KNativePointer, KInt, KInt, KInt, KInt, KNativePointer, KInteropBuffer, KInt)

void impl_Pixmap_Reset(KNativePointer) {}
KOALA_INTEROP_DIRECT_V1(Pixmap_Reset, KNativePointer)

void impl_Pixmap_ResetWithInfo(KNativePointer, KInt[6], KInteropBuffer, KInt) {}
KOALA_INTEROP_V4(Pixmap_ResetWithInfo, KNativePointer, KInt*, KInteropBuffer, KInt)

void impl_Pixmap_SetColorSpace(KNativePointer, KNativePointer) {}
KOALA_INTEROP_DIRECT_V2(Pixmap_SetColorSpace, KNativePointer, KNativePointer)

KBoolean impl_Pixmap_ExtractSubset(KNativePointer, KNativePointer, KInt[4]) { return false; }
KOALA_INTEROP_3(Pixmap_ExtractSubset, KBoolean, KNativePointer, KNativePointer, KInt*)

void impl_Pixmap_GetInfo(KNativePointer, KInt info[6]) {
    for (int i = 0; i < 6; i++) info[i] = 0;
}
KOALA_INTEROP_V2(Pixmap_GetInfo, KNativePointer, KInt*)

KInt impl_Pixmap_GetRowBytes(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(Pixmap_GetRowBytes, KInt, KNativePointer)

KNativePointer impl_Pixmap_GetAddr(KNativePointer) { return nullptr; }
KOALA_INTEROP_DIRECT_1(Pixmap_GetAddr, KNativePointer, KNativePointer)

KInt impl_Pixmap_GetRowBytesAsPixels(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(Pixmap_GetRowBytesAsPixels, KInt, KNativePointer)

KInt impl_Pixmap_ComputeByteSize(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(Pixmap_ComputeByteSize, KInt, KNativePointer)

KBoolean impl_Pixmap_ComputeIsOpaque(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(Pixmap_ComputeIsOpaque, KBoolean, KNativePointer)

KInt impl_Pixmap_GetColor(KNativePointer, KInt, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(Pixmap_GetColor, KInt, KNativePointer, KInt, KInt)

KFloat impl_Pixmap_GetAlphaF(KNativePointer, KInt, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(Pixmap_GetAlphaF, KFloat, KNativePointer, KInt, KInt)

KNativePointer impl_Pixmap_GetAddrAt(KNativePointer, KInt, KInt) { return nullptr; }
KOALA_INTEROP_DIRECT_3(Pixmap_GetAddrAt, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Pixmap_ReadPixels(KNativePointer, KInt[6], KInteropBuffer, KInt) { return false; }
KOALA_INTEROP_4(Pixmap_ReadPixels, KBoolean, KNativePointer, KInt*, KInteropBuffer, KInt)

KBoolean impl_Pixmap_ReadPixelsFromPoint(KNativePointer, KInt[6], KInteropBuffer, KInt, KInt, KInt) { return false; }
KOALA_INTEROP_6(Pixmap_ReadPixelsFromPoint, KBoolean, KNativePointer, KInt*, KInteropBuffer, KInt, KInt, KInt)

KBoolean impl_Pixmap_ReadPixelsToPixmap(KNativePointer, KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_2(Pixmap_ReadPixelsToPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Pixmap_ReadPixelsToPixmapFromPoint(KNativePointer, KNativePointer, KInt, KInt) { return false; }
KOALA_INTEROP_DIRECT_4(Pixmap_ReadPixelsToPixmapFromPoint, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Pixmap_ScalePixels(KNativePointer, KNativePointer, KFloat[3]) { return false; }
KOALA_INTEROP_3(Pixmap_ScalePixels, KBoolean, KNativePointer, KNativePointer, KFloat*)

KBoolean impl_Pixmap_Erase(KNativePointer, KInt) { return false; }
KOALA_INTEROP_DIRECT_2(Pixmap_Erase, KBoolean, KNativePointer, KInt)

KBoolean impl_Pixmap_EraseSubset(KNativePointer, KInt, KInt[4]) { return false; }
KOALA_INTEROP_3(Pixmap_EraseSubset, KBoolean, KNativePointer, KInt, KInt*)
