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

KNativePointer impl_RuntimeEffect_GetFinalizer() { return nullptr; }
KOALA_INTEROP_DIRECT_0(RuntimeEffect_GetFinalizer, KNativePointer)

KNativePointer impl_RuntimeEffect_MakeShaderInternal(KNativePointer, KNativePointer, KInteropBuffer, KFloat[9]) { return nullptr; }
KOALA_INTEROP_4(RuntimeEffect_MakeShaderInternal, KNativePointer, KNativePointer, KNativePointer, KInteropBuffer, KFloat*)

KNativePointer impl_RuntimeEffect_MakeColorFilterInternal(KNativePointer, KNativePointer, KInteropBuffer) { return nullptr; }
KOALA_INTEROP_3(RuntimeEffect_MakeColorFilterInternal, KNativePointer, KNativePointer, KNativePointer, KInteropBuffer)

KNativePointer impl_RuntimeEffect_MakeBlenderInternal(KNativePointer, KNativePointer, KInteropBuffer) { return nullptr; }
KOALA_INTEROP_3(RuntimeEffect_MakeBlenderInternal, KNativePointer, KNativePointer, KNativePointer, KInteropBuffer)

KNativePointer impl_RuntimeEffect_MakeForShader(const KStringPtr&) { return nullptr; }
KOALA_INTEROP_1(RuntimeEffect_MakeForShader, KNativePointer, KStringPtr)

KNativePointer impl_RuntimeEffect_MakeForColorFilter(const KStringPtr&) { return nullptr; }
KOALA_INTEROP_1(RuntimeEffect_MakeForColorFilter, KNativePointer, KStringPtr)

KNativePointer impl_RuntimeEffect_MakeForBlender(const KStringPtr&) { return nullptr; }
KOALA_INTEROP_1(RuntimeEffect_MakeForBlender, KNativePointer, KStringPtr)

KNativePointer impl_RuntimeEffect__1Result_nGetPtr(KNativePointer) { return nullptr; }
KOALA_INTEROP_1(RuntimeEffect__1Result_nGetPtr, KNativePointer, KNativePointer)

KNativePointer impl_RuntimeEffect__1Result_nGetError(KNativePointer) { return nullptr; }
KOALA_INTEROP_1(RuntimeEffect__1Result_nGetError, KNativePointer, KNativePointer)

void impl_RuntimeEffect__1Result_nDestroy(KNativePointer) {}
KOALA_INTEROP_V1(RuntimeEffect__1Result_nDestroy, KNativePointer)
