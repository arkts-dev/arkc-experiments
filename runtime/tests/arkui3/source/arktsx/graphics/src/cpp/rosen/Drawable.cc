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

KNativePointer impl_Drawable_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(Drawable_GetFinalizer, KNativePointer)

void impl_Drawable_Draw(KNativePointer, KNativePointer, KFloat[9]) {}
KOALA_INTEROP_V3(Drawable_Draw, KNativePointer, KNativePointer, KFloat*)

KNativePointer impl_Drawable_MakePictureSnapshot(KNativePointer) { return nullptr; }
KOALA_INTEROP_DIRECT_1(Drawable_MakePictureSnapshot, KNativePointer, KNativePointer)

KInt impl_Drawable_GetGenerationId(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(Drawable_GetGenerationId, KInt, KNativePointer)

void impl_Drawable_NotifyDrawingChanged(KNativePointer) {}
KOALA_INTEROP_DIRECT_V1(Drawable_NotifyDrawingChanged, KNativePointer)

void impl_CustomDrawable_SetBounds(KNativePointer, KFloat[4]) {}
KOALA_INTEROP_V2(CustomDrawable_SetBounds, KNativePointer, KFloat*)

KNativePointer impl_CustomDrawable_GetOnDrawCanvas(KNativePointer) { return nullptr; }
KOALA_INTEROP_DIRECT_1(CustomDrawable_GetOnDrawCanvas, KNativePointer, KNativePointer)

KNativePointer impl_CustomDrawable_Make() { return nullptr; }
KOALA_INTEROP_0(CustomDrawable_Make, KNativePointer)

void impl_CustomDrawable_Init(KNativePointer, KNativePointer, KNativePointer) {}
KOALA_INTEROP_V3(CustomDrawable_Init, KNativePointer, KNativePointer, KNativePointer)
