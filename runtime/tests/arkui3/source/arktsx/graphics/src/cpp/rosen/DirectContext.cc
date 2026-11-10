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

// Rosen uses OH_Drawing_GpuContext instead of GrDirectContext.
// Most Skia-specific functions (MakeGL, MakeMetal, MakeDirect3D, MakeMock) don't
// have Rosen equivalents. We implement stubs that return nullptr for GL/Metal/D3D.
// For flush/submit/reset/abandon, we use OH_Drawing_GpuContextFlush where available,
// otherwise no-op stubs.

static void deleteGpuContext(OH_Drawing_GpuContext* context) {
    graphics_unregister_ptr(context);
    OH_Drawing_GpuContextDestroy(context);
}

KNativePointer impl_DirectContext_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(DirectContext_GetFinalizer, KNativePointer)

KNativePointer impl_DirectContext_MakeGL() {
    // Rosen does not have a direct MakeGL equivalent.
    // Return nullptr; GPU context is created through the surface/render pipeline.
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(DirectContext_MakeGL, KNativePointer)

KNativePointer impl_DirectContext_MakeGLWithInterface(KNativePointer glPtr) {
    // Rosen does not support GL interface creation.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(DirectContext_MakeGLWithInterface, KNativePointer, KNativePointer)

KNativePointer impl_DirectContext_MakeDirect3D(KNativePointer adapterPtr, KNativePointer devicePtr,
                                                         KNativePointer queuePtr) {
    // Rosen does not support Direct3D.
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(DirectContext_MakeDirect3D, KNativePointer, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_DirectContext_MakeMock() {
    // Rosen does not have a mock context.
    // Create a basic GPU context as a fallback.
    OH_Drawing_GpuContext* context = OH_Drawing_GpuContextCreate();
    if (context) {
        return graphics_register_ptr(context);
    }
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(DirectContext_MakeMock, KNativePointer)

void impl_DirectContext_Flush(KNativePointer contextPtr) {
    // OH_Drawing_GpuContextFlush is not available in this SDK version.
    // GPU context flush is handled internally by the surface/render pipeline.
}
KOALA_INTEROP_DIRECT_V1(DirectContext_Flush, KNativePointer)

void impl_DirectContext_Submit(KNativePointer contextPtr, KBoolean syncCpu) {
    // No separate submit in Rosen — flush is handled by surface.
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Submit, KNativePointer, KBoolean)

void impl_DirectContext_Reset(KNativePointer contextPtr, KInt flags) {
    // Rosen does not have a direct resetContext equivalent.
    // No-op: context state management is handled internally.
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Reset, KNativePointer, KInt)

void impl_DirectContext_Abandon(KNativePointer contextPtr, KInt flags) {
    // Rosen does not have releaseResourcesAndAbandonContext.
    // The GPU context will be cleaned up when destroyed via the finalizer.
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Abandon, KNativePointer, KInt)
