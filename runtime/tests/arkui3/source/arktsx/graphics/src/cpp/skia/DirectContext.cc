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

#include "include/gpu/ganesh/gl/GrGLInterface.h"
#include "include/gpu/ganesh/gl/GrGLDirectContext.h"
#include "GrDirectContext.h"

#include "graphics-interop.h"

#ifdef SK_METAL
#include "mtl/GrMtlBackendContext.h"
#include "ganesh/mtl/GrMtlDirectContext.h"
#endif

#ifdef SK_DIRECT3D
#include "d3d/GrD3DBackendContext.h"
#endif

#include "RefCnt.h"
#include "graphics-interop.h"

KNativePointer impl_DirectContext_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(DirectContext_GetFinalizer, KNativePointer)

KNativePointer impl_DirectContext_MakeGL() {
#ifdef ARKUI3_HEADLESS_ONLY
    // The headless module links no GL/GLX provider (see headless/stubgl.cc),
    // and Skia's MakeGL would call glXGetCurrentContext / glXGetProcAddress,
    // which are undefined there and abort the process inside the dynamic
    // linker. Report "no GL context" the way a GPU-less machine does.
    return nullptr;
#else
    return graphics_register_refptr(GrDirectContexts::MakeGL().release());
#endif
}
KOALA_INTEROP_DIRECT_0(DirectContext_MakeGL, KNativePointer)

KNativePointer impl_DirectContext_MakeGLWithInterface(KNativePointer glPtr) {
#ifdef ARKUI3_HEADLESS_ONLY
    // Same as MakeGL above: no GL interface can be meaningful on this path.
    return nullptr;
#else
    sk_sp<GrGLInterface> iface = sk_ref_sp(graphics_ptr<GrGLInterface>(glPtr));
    return graphics_register_refptr(GrDirectContexts::MakeGL(iface).release());
#endif
}
KOALA_INTEROP_DIRECT_1(DirectContext_MakeGLWithInterface, KNativePointer, KNativePointer)

#ifdef SK_METAL
KNativePointer impl_DirectContext_MakeMetal(KNativePointer devicePtr, KNativePointer queuePtr) {
    GrMtlBackendContext backendContext = {};
    backendContext.fDevice.retain(reinterpret_cast<GrMTLHandle>(devicePtr));
    backendContext.fQueue.retain(reinterpret_cast<GrMTLHandle>(queuePtr));

    return graphics_register_refptr(GrDirectContexts::MakeMetal(backendContext).release());
}
KOALA_INTEROP_DIRECT_2(DirectContext_MakeMetal, KNativePointer, KNativePointer, KNativePointer)
#endif // SK_METAL

KNativePointer impl_DirectContext_MakeDirect3D(KNativePointer adapterPtr, KNativePointer devicePtr, 
                                                         KNativePointer queuePtr) {
#ifdef SK_DIRECT3D
    GrD3DBackendContext backendContext = {};
    backendContext.fAdapter.retain(graphics_ptr<IDXGIAdapter1>(adapterPtr));
    backendContext.fDevice.retain(graphics_ptr<ID3D12Device>(devicePtr));
    backendContext.fQueue.retain(graphics_ptr<ID3D12CommandQueue>(queuePtr));

    return graphics_register_refptr(GrDirectContexts::MakeDirect3D(backendContext).release());
#else // SK_DIRECT3D
    return nullptr;
#endif // SK_DIRECT3D
}
KOALA_INTEROP_DIRECT_3(DirectContext_MakeDirect3D, KNativePointer, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_DirectContext_MakeMock() {
    return graphics_register_refptr(GrDirectContext::MakeMock(nullptr).release());
}
KOALA_INTEROP_DIRECT_0(DirectContext_MakeMock, KNativePointer)

void impl_DirectContext_Flush(KNativePointer contextPtr) {
    graphics_ptr<GrDirectContext>(contextPtr)->flush(GrFlushInfo());
}
KOALA_INTEROP_DIRECT_V1(DirectContext_Flush, KNativePointer)

void impl_DirectContext_Submit(KNativePointer contextPtr, KBoolean syncCpu) {
    graphics_ptr<GrDirectContext>(contextPtr)->submit(syncCpu ? GrSyncCpu::kYes : GrSyncCpu::kNo);
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Submit, KNativePointer, KBoolean)

void impl_DirectContext_Reset(KNativePointer contextPtr, KInt flags) {
    graphics_ptr<GrDirectContext>(contextPtr)->resetContext((uint32_t) flags);
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Reset, KNativePointer, KInt)

void impl_DirectContext_Abandon(KNativePointer contextPtr, KInt flags) {
    graphics_ptr<GrDirectContext>(contextPtr)->releaseResourcesAndAbandonContext();
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Abandon, KNativePointer, KInt)

#ifdef SK_METAL
#endif
#ifdef SK_DIRECT3D
#endif
