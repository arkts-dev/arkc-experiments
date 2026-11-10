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

static void deleteRect(OH_Drawing_Rect* rect) {
    graphics_unregister_ptr(rect);
    OH_Drawing_RectDestroy(rect);
}

KNativePointer impl_Rect_GetFinalizer() {
    return fnPtr<OH_Drawing_Rect>(&deleteRect);
}
KOALA_INTEROP_DIRECT_0(Rect_GetFinalizer, KNativePointer)

KNativePointer impl_Rect_MakeLTRB(KFloat left, KFloat top, KFloat right, KFloat bottom) {
    auto* rect = OH_Drawing_RectCreate(left, top, right, bottom);
    return graphics_register_ptr(rect);
}
KOALA_INTEROP_4(Rect_MakeLTRB, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_Rect_MakeXYWH(KFloat x, KFloat y, KFloat w, KFloat h) {
    auto* rect = OH_Drawing_RectCreate(x, y, x + w, y + h);
    return graphics_register_ptr(rect);
}
KOALA_INTEROP_4(Rect_MakeXYWH, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Rect_GetLTRB(KNativePointer rectPtr, KFloat ltrb[4]) {
    auto* rect = graphics_ptr<OH_Drawing_Rect>(rectPtr);
    ltrb[0] = OH_Drawing_RectGetLeft(rect);
    ltrb[1] = OH_Drawing_RectGetTop(rect);
    ltrb[2] = OH_Drawing_RectGetRight(rect);
    ltrb[3] = OH_Drawing_RectGetBottom(rect);
}
KOALA_INTEROP_V2(Rect_GetLTRB, KNativePointer, KFloat*)
