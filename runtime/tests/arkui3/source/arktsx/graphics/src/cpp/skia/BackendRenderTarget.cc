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

#include <stdint.h>
#include "include/gpu/ganesh/GrBackendSurface.h"

#include "gl/GrGLTypes.h"
#include "ganesh/gl/GrGLBackendSurface.h"
#ifdef SK_METAL
#include "mtl/GrMtlTypes.h"
#include "ganesh/mtl/GrMtlBackendSurface.h"
#endif

#include "graphics-interop.h"

#ifdef SK_BUILD_FOR_ANDROID
#include <GLES3/gl32.h>
#endif
#ifdef SK_DIRECT3D
#include "d3d/GrD3DTypes.h"
#endif

static void deleteBackendRenderTarget(GrBackendRenderTarget* rt) {
    delete rt;
}
KNativePointer impl_BackendRenderTarget_GetFinalizer() {
    return fnPtr<GrBackendRenderTarget>(&deleteBackendRenderTarget);
}
KOALA_INTEROP_DIRECT_0(BackendRenderTarget_GetFinalizer, KNativePointer)

KNativePointer impl_BackendRenderTarget_MakeGL
  (KInt width, KInt height, KInt sampleCnt, KInt stencilBits, KInt fbId, KInt fbFormat) {
#ifdef ARKUI3_HEADLESS_ONLY
    // GL-backed target: the headless module has no GL provider (see
    // headless/stubgl.cc), so refuse it as on a GPU-less host instead of
    // handing out a target nobody can render into.
    return nullptr;
#else
#ifdef SK_BUILD_FOR_ANDROID
    if (fbId == 0) {
        glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &fbId);
    }
#endif
    GrGLFramebufferInfo glInfo = { static_cast<unsigned int>(fbId), static_cast<unsigned int>(fbFormat) };
    auto instance = new GrBackendRenderTarget;
    *instance = GrBackendRenderTargets::MakeGL(width, height, sampleCnt, stencilBits, glInfo);
    return graphics_register_ptr(instance);
#endif
}
KOALA_INTEROP_DIRECT_6(BackendRenderTarget_MakeGL, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt)

KNativePointer impl_BackendRenderTarget_nMakeMetal
  ( KInt width, KInt height, KNativePointer texturePtr) {
#ifdef SK_METAL
    GrMTLHandle texture = reinterpret_cast<GrMTLHandle>((texturePtr));
    GrMtlTextureInfo fbInfo;
    fbInfo.fTexture.retain(texture);
    GrBackendRenderTarget* instance = new GrBackendRenderTarget(GrBackendRenderTargets::MakeMtl(width, height, fbInfo));
    return graphics_register_ptr(instance);
#else
    return 0;
#endif
}
KOALA_INTEROP_3(BackendRenderTarget_nMakeMetal, KNativePointer, KInt, KInt, KNativePointer)

KNativePointer impl_BackendRenderTarget_MakeDirect3D
  (KInt width, KInt height, KNativePointer texturePtr, KInt format, KInt sampleCnt, KInt levelCnt) {
#ifdef SK_DIRECT3D
    GrD3DTextureResourceInfo texResInfo = {};
    ID3D12Resource* resource = reinterpret_cast<ID3D12Resource*>((texturePtr));
    texResInfo.fResource.retain(resource);
    texResInfo.fResourceState = D3D12_RESOURCE_STATE_COMMON;
    texResInfo.fFormat = static_cast<DXGI_FORMAT>(format);
    texResInfo.fSampleCount = static_cast<uint32_t>(sampleCnt);
    texResInfo.fLevelCount = static_cast<uint32_t>(levelCnt);
    GrBackendRenderTarget* instance = new GrBackendRenderTarget(width, height, texResInfo);
    return graphics_register_ptr(instance);
#else
    return 0;
#endif
}
KOALA_INTEROP_6(BackendRenderTarget_MakeDirect3D, KNativePointer, KInt, KInt, KNativePointer, KInt, KInt, KInt)
