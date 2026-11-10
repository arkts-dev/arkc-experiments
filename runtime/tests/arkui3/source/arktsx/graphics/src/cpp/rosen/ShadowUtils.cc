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

void impl_ShadowUtils_DrawShadow(KNativePointer canvasPtr, KNativePointer pathPtr,
                                           KFloat zPlane[3], KFloat lightPos[3], KFloat lightRadius,
                                           KInt ambientColor, KInt spotColor,
                                           KBoolean transparentOccluder, KBoolean geometricOnly) {
    auto* canvas = graphics_ptr<OH_Drawing_Canvas>(canvasPtr);
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    int flags = 0;
    if (transparentOccluder) {
        flags |= OH_Drawing_CanvasShadowFlags::SHADOW_FLAGS_TRANSPARENT_OCCLUDER;
    }
    if (geometricOnly) {
        flags |= OH_Drawing_CanvasShadowFlags::SHADOW_FLAGS_GEOMETRIC_ONLY;
    }
    OH_Drawing_CanvasDrawShadow(
        canvas,
        path,
        { zPlane[0], zPlane[1], zPlane[2] },
        { lightPos[0], lightPos[1], lightPos[2] },
        lightRadius,
        ambientColor,
        spotColor,
        static_cast<OH_Drawing_CanvasShadowFlags>(flags)
    );
}
KOALA_INTEROP_V9(ShadowUtils_DrawShadow, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat, KInt, KInt, KBoolean, KBoolean)

KInt impl_ShadowUtils_ComputeTonalAmbientColor(KInt, KInt) { return 0; }
KOALA_INTEROP_DIRECT_2(ShadowUtils_ComputeTonalAmbientColor, KInt, KInt, KInt)

KInt impl_ShadowUtils_ComputeTonalSpotColor(KInt, KInt) { return 0; }
KOALA_INTEROP_DIRECT_2(ShadowUtils_ComputeTonalSpotColor, KInt, KInt, KInt)
