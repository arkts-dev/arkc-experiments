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

#include "graphics-interop.h"
#include "SkRect.h"

static void deleteRect(SkRect* rect) {
    graphics_unregister_ptr(rect);
    delete rect;
}

KNativePointer impl_Rect_GetFinalizer() {
    return fnPtr<SkRect>(&deleteRect);
}
KOALA_INTEROP_DIRECT_0(Rect_GetFinalizer, KNativePointer)

KNativePointer impl_Rect_MakeLTRB(KFloat left, KFloat top, KFloat right, KFloat bottom) {
    return graphics_register_ptr(new SkRect(SkRect::MakeLTRB(left, top, right, bottom)));
}
KOALA_INTEROP_4(Rect_MakeLTRB, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_Rect_MakeXYWH(KFloat x, KFloat y, KFloat w, KFloat h) {
    return graphics_register_ptr(new SkRect(SkRect::MakeXYWH(x, y, w, h)));
}
KOALA_INTEROP_4(Rect_MakeXYWH, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Rect_GetLTRB(KNativePointer rectPtr, KFloat ltrb[4]) {
    auto* r = graphics_ptr<SkRect>(rectPtr);
    ltrb[0] = r->fLeft;
    ltrb[1] = r->fTop;
    ltrb[2] = r->fRight;
    ltrb[3] = r->fBottom;
}
KOALA_INTEROP_V2(Rect_GetLTRB, KNativePointer, KFloat*)
