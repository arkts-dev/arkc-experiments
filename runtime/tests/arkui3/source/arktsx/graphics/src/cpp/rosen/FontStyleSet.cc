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

KNativePointer impl_FontStyleSet_GetFinalizer() { return nullptr; }
KOALA_INTEROP_DIRECT_0(FontStyleSet_GetFinalizer, KNativePointer)

KNativePointer impl_FontStyleSet_MakeEmpty() { return nullptr; }
KOALA_INTEROP_DIRECT_0(FontStyleSet_MakeEmpty, KNativePointer)

KInt impl_FontStyleSet_GetCount(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(FontStyleSet_GetCount, KInt, KNativePointer)

void impl_FontStyleSet_GetStyle(KNativePointer, KInt, KInt style[3]) {
    for (int i = 0; i < 3; i++) style[i] = 0;
}
KOALA_INTEROP_V3(FontStyleSet_GetStyle, KNativePointer, KInt, KInt*)

KStringPtr impl_FontStyleSet_GetStyleName(KNativePointer, KInt) { return KStringPtr(""); }
KOALA_INTEROP_2(FontStyleSet_GetStyleName, KStringPtr, KNativePointer, KInt)

KNativePointer impl_FontStyleSet_GetTypeface(KNativePointer, KInt) { return nullptr; }
KOALA_INTEROP_DIRECT_2(FontStyleSet_GetTypeface, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontStyleSet_MatchStyle(KNativePointer, KInt[3]) { return nullptr; }
KOALA_INTEROP_2(FontStyleSet_MatchStyle, KNativePointer, KNativePointer, KInt*)
