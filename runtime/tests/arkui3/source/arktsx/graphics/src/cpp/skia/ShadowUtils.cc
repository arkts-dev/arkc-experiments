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

#include "SkShadowUtils.h"
#include "SkPoint3.h"

#include "common-interop.h"
#include "graphics-interop.h"

void impl_ShadowUtils_DrawShadow(KNativePointer canvasPtr, KNativePointer pathPtr,
                                           KFloat zPlane[3], KFloat lightPos[3], KFloat lightRadius,
                                           KInt ambientColor, KInt spotColor,
                                           KBoolean transparentOccluder, KBoolean geometricOnly) {
    int flags = 0;
    if (transparentOccluder) {
        flags |= 1;
    }
    if (geometricOnly) {
        flags |= 2;
    }
    auto canvas = graphics_ptr<SkCanvas>(canvasPtr);
    SkShadowUtils::DrawShadow(canvas, graphics_ref<SkPath>(pathPtr), {zPlane[0], zPlane[1], zPlane[2]}, {lightPos[0], lightPos[1], lightPos[2]},
                              lightRadius, ambientColor, spotColor, flags);
}
KOALA_INTEROP_V9(ShadowUtils_DrawShadow, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat, KInt, KInt, KBoolean, KBoolean)

KInt impl_ShadowUtils_ComputeTonalAmbientColor(KInt ambientColor, KInt spotColor) {
    SkColor outAmbientColor, outSpotColor;
    SkShadowUtils::ComputeTonalColors(ambientColor, spotColor, &outAmbientColor, &outSpotColor);
    return outAmbientColor;
}
KOALA_INTEROP_DIRECT_2(ShadowUtils_ComputeTonalAmbientColor, KInt, KInt, KInt)

KInt impl_ShadowUtils_ComputeTonalSpotColor(KInt ambientColor, KInt spotColor) {
    SkColor outAmbientColor, outSpotColor;
    SkShadowUtils::ComputeTonalColors(ambientColor, spotColor, &outAmbientColor, &outSpotColor);
    return outSpotColor;
}
KOALA_INTEROP_DIRECT_2(ShadowUtils_ComputeTonalSpotColor, KInt, KInt, KInt)
