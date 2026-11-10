/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include <cstring>
#include <cstdint>
#include "SkRuntimeEffect.h"
#include "SkImage.h"
#include "graphics-interop.h"
#include "RefCnt.h"

SkRuntimeEffect::ChildPtr makeChildPtr(void* srcPtr) {
    return sk_ref_sp(graphics_ptr<SkFlattenable>(srcPtr));
}

std::vector<SkRuntimeEffect::ChildPtr> makeChildren(int childrenPtrsArr[], KInt childCount) {
    std::vector<SkRuntimeEffect::ChildPtr> children(childCount);
    for (int i = 0; i < childCount; i++) {
        int lo = childrenPtrsArr[i * 2];
        int hi = childrenPtrsArr[i * 2 + 1];
        auto ptr = static_cast<std::uintptr_t>(static_cast<uint32_t>(lo)) |
            (static_cast<std::uintptr_t>(static_cast<uint32_t>(hi)) << 32);
        children[i] = makeChildPtr(reinterpret_cast<void*>(ptr));
    }
    return children;
}

KNativePointer makeFor(SkRuntimeEffect::Result (*builder)(SkString sksl), const KStringPtr& sksl) {
    SkString skslProper(sksl.c_str());
    auto result = builder(skslProper);
    if (!result.effect) {
        // Store error text in a thread-local so ArkTS can retrieve it
        fprintf(stderr, "[RuntimeEffect] SKSL compilation error: %s\n", result.errorText.c_str());
        return 0;
    }
    return graphics_register_refptr(result.effect.release());
}

KNativePointer impl_RuntimeEffect_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(RuntimeEffect_GetFinalizer, KNativePointer)

KNativePointer impl_RuntimeEffect_MakeShaderInternal(
    KNativePointer rePtr, KNativePointer uniformPtr,
    KInteropBuffer childrenPtrsArr,
    KFloat localMatrixArr[9]
) {
    auto childrenCount = childrenPtrsArr.length / 8;
    auto localMatrix = graphicsMatrix(localMatrixArr);
    std::vector<SkRuntimeEffect::ChildPtr> children(makeChildren((int*)childrenPtrsArr.data, childrenCount));
    auto shader = graphics_ptr<SkRuntimeEffect>(rePtr)->makeShader(
        sk_ref_sp(graphics_ptr<SkData>(uniformPtr)), children, localMatrix.get()
    ).release();
    return graphics_register_refptr(shader);
}
KOALA_INTEROP_4(RuntimeEffect_MakeShaderInternal, KNativePointer, KNativePointer, KNativePointer, KInteropBuffer, KFloat*)

KNativePointer impl_RuntimeEffect_MakeColorFilterInternal(KNativePointer rePtr, KNativePointer uniformPtr,
                                                            KInteropBuffer childrenPtrsArr) {
    auto runtimeEffect = graphics_ptr<SkRuntimeEffect>(rePtr);
    sk_sp<SkData> uniform = uniformPtr ? sk_ref_sp(graphics_ptr<SkData>(uniformPtr)) : nullptr;
    KInt childCount = static_cast<KInt>(childrenPtrsArr.length / 8);
    auto children = makeChildren((int*)childrenPtrsArr.data, childCount);
    auto colorFilter = runtimeEffect->makeColorFilter(uniform, children).release();
    return graphics_register_refptr(colorFilter);
}
KOALA_INTEROP_3(RuntimeEffect_MakeColorFilterInternal, KNativePointer, KNativePointer, KNativePointer, KInteropBuffer)

KNativePointer impl_RuntimeEffect_MakeBlenderInternal(KNativePointer rePtr, KNativePointer uniformPtr,
                                                        KInteropBuffer childrenPtrsArr) {
    auto runtimeEffect = graphics_ptr<SkRuntimeEffect>(rePtr);
    sk_sp<SkData> uniform = uniformPtr ? sk_ref_sp(graphics_ptr<SkData>(uniformPtr)) : nullptr;
    KInt childCount = static_cast<KInt>(childrenPtrsArr.length / 8);
    auto children = makeChildren((int*)childrenPtrsArr.data, childCount);
    auto blender = runtimeEffect->makeBlender(uniform, children).release();
    return graphics_register_refptr(blender);
}
KOALA_INTEROP_3(RuntimeEffect_MakeBlenderInternal, KNativePointer, KNativePointer, KNativePointer, KInteropBuffer)

KNativePointer impl_RuntimeEffect_MakeForShader(const KStringPtr& sksl) {
    return makeFor(SkRuntimeEffect::MakeForShader, sksl);
}
KOALA_INTEROP_1(RuntimeEffect_MakeForShader, KNativePointer, KStringPtr)

KNativePointer impl_RuntimeEffect_MakeForColorFilter(const KStringPtr& sksl) {
    return makeFor(SkRuntimeEffect::MakeForColorFilter, sksl);
}
KOALA_INTEROP_1(RuntimeEffect_MakeForColorFilter, KNativePointer, KStringPtr)

KNativePointer impl_RuntimeEffect_MakeForBlender(const KStringPtr& sksl) {
    return makeFor(SkRuntimeEffect::MakeForBlender, sksl);
}
KOALA_INTEROP_1(RuntimeEffect_MakeForBlender, KNativePointer, KStringPtr)

// Result
KNativePointer impl_RuntimeEffect__1Result_nGetPtr(KNativePointer resultPtr) {
    return graphics_register_refptr(graphics_ptr<SkRuntimeEffect::Result>(resultPtr)->effect.release());
}
KOALA_INTEROP_1(RuntimeEffect__1Result_nGetPtr, KNativePointer, KNativePointer)

KNativePointer impl_RuntimeEffect__1Result_nGetError(KNativePointer resultPtr) {
    return graphics_register_ptr(new SkString(graphics_ptr<SkRuntimeEffect::Result>(resultPtr)->errorText));
}
KOALA_INTEROP_1(RuntimeEffect__1Result_nGetError, KNativePointer, KNativePointer)

void impl_RuntimeEffect__1Result_nDestroy(KNativePointer resultPtr) {
    delete graphics_ptr<SkRuntimeEffect::Result>(resultPtr);
}
KOALA_INTEROP_V1(RuntimeEffect__1Result_nDestroy, KNativePointer)
