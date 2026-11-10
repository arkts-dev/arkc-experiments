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

#include <bit>
#include "SkCanvas.h"
#include "SkData.h"
#include "SkStream.h"
#include "SkSVGDOM.h"
#include "SkSVGSVG.h"
#include "graphics-interop.h"
#include "graphics-interop-utils.h"
#include "RefCnt.h"

KNativePointer impl_svg_SVGDOM_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(svg_SVGDOM_GetFinalizer, KNativePointer)

KNativePointer impl_svg_SVGDOM_MakeFromData(KNativePointer dataPtr) {
    SkMemoryStream stream(sk_ref_sp(graphics_ptr<SkData>(dataPtr)));
    sk_sp<SkSVGDOM> instance = SkSVGDOM::MakeFromStream(stream);
    return graphics_register_refptr(instance.release());
}
KOALA_INTEROP_DIRECT_1(svg_SVGDOM_MakeFromData, KNativePointer, KNativePointer)

KNativePointer impl_svg_SVGDOM_GetRoot(KNativePointer domPtr) {
    auto root = graphics_ptr<SkSVGDOM>(domPtr)->getRoot();
    root->ref();
    return graphics_register_refptr(root);
}
KOALA_INTEROP_DIRECT_1(svg_SVGDOM_GetRoot, KNativePointer, KNativePointer)

void impl_svg_SVGDOM_GetContainerSize(KNativePointer domPtr, KFloat point[2]) {
    const SkSize& size = graphics_ptr<SkSVGDOM>(domPtr)->containerSize();
    point[0] = size.fWidth;
    point[1] = size.fHeight;
}
KOALA_INTEROP_V2(svg_SVGDOM_GetContainerSize, KNativePointer, KFloat*)

void impl_svg_SVGDOM_SetContainerSize(KNativePointer domPtr, KFloat width, KFloat height) {
    graphics_ptr<SkSVGDOM>(domPtr)->setContainerSize(SkSize{width, height});
}
KOALA_INTEROP_DIRECT_V3(svg_SVGDOM_SetContainerSize, KNativePointer, KFloat, KFloat)

void impl_svg_SVGDOM_Render(KNativePointer domPtr, KNativePointer canvasPtr) {
    graphics_ptr<SkSVGDOM>(domPtr)->render(graphics_ptr<SkCanvas>(canvasPtr));
}
KOALA_INTEROP_DIRECT_V2(svg_SVGDOM_Render, KNativePointer, KNativePointer)
