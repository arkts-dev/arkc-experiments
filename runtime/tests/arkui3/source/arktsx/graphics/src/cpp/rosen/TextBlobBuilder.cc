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

KNativePointer impl_TextBlobBuilder_GetFinalizer() { return nullptr; }
KOALA_INTEROP_DIRECT_0(TextBlobBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_TextBlobBuilder_Make() { return nullptr; }
KOALA_INTEROP_DIRECT_0(TextBlobBuilder_Make, KNativePointer)

KNativePointer impl_TextBlobBuilder_Build(KNativePointer) { return nullptr; }
KOALA_INTEROP_DIRECT_1(TextBlobBuilder_Build, KNativePointer, KNativePointer)

void impl_TextBlobBuilder_AppendRun(KNativePointer, KNativePointer, KInteropBuffer, KFloat, KFloat, KFloat*) {}
KOALA_INTEROP_V6(TextBlobBuilder_AppendRun, KNativePointer, KNativePointer, KInteropBuffer, KFloat, KFloat, KFloat*)

void impl_TextBlobBuilder_AppendRunPosH(KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KFloat*) {}
KOALA_INTEROP_V6(TextBlobBuilder_AppendRunPosH, KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KFloat*)

void impl_TextBlobBuilder_AppendRunPos(KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat*) {}
KOALA_INTEROP_V5(TextBlobBuilder_AppendRunPos, KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat*)

void impl_TextBlobBuilder_AppendRunRSXform(KNativePointer, KNativePointer, KInteropBuffer, KFloat*) {}
KOALA_INTEROP_V4(TextBlobBuilder_AppendRunRSXform, KNativePointer, KNativePointer, KInteropBuffer, KFloat*)
