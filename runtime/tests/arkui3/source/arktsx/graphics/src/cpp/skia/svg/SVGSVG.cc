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
#include "SkSVGSVG.h"
#include "SkSVGRenderContext.h"
#include "graphics-interop.h"
#include "graphics-interop-utils.h"
#include "RefCnt.h"

KNativePointer impl_svg_SVGSVG_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(svg_SVGSVG_GetFinalizer, KNativePointer)

KInt impl_svg_SVGSVG_GetTag(KNativePointer nodePtr) {
    return static_cast<KInt>(graphics_ptr<SkSVGNode>(nodePtr)->tag());
}
KOALA_INTEROP_DIRECT_1(svg_SVGSVG_GetTag, KInt, KNativePointer)

void impl_svg_SVGSVG_GetX(KNativePointer svgPtr, KInt result[2]) {
    return graphics::svg::SVGLength::copyToInterop(graphics_ptr<SkSVGSVG>(svgPtr)->getX(), result);
}
KOALA_INTEROP_V2(svg_SVGSVG_GetX, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetY(KNativePointer svgPtr, KInt result[2]) {
    return graphics::svg::SVGLength::copyToInterop(graphics_ptr<SkSVGSVG>(svgPtr)->getY(), result);
}
KOALA_INTEROP_V2(svg_SVGSVG_GetY, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetHeight(KNativePointer svgPtr, KInt result[2]) {
    return graphics::svg::SVGLength::copyToInterop(graphics_ptr<SkSVGSVG>(svgPtr)->getHeight(), result);
}
KOALA_INTEROP_V2(svg_SVGSVG_GetHeight, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetWidth(KNativePointer svgPtr, KInt result[2]) {
    return graphics::svg::SVGLength::copyToInterop(graphics_ptr<SkSVGSVG>(svgPtr)->getWidth(), result);
}
KOALA_INTEROP_V2(svg_SVGSVG_GetWidth, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetPreserveAspectRatio(KNativePointer svgPtr, KInt result[2]) {
    return graphics::svg::SVGPreserveAspectRatio::copyToInterop(graphics_ptr<SkSVGSVG>(svgPtr)->getPreserveAspectRatio(), result);
}
KOALA_INTEROP_V2(svg_SVGSVG_GetPreserveAspectRatio, KNativePointer, KInt*)

KBoolean impl_svg_SVGSVG_GetViewBox(KNativePointer svgPtr, KFloat result[4]) {
    auto viewBox = graphics_ptr<SkSVGSVG>(svgPtr)->getViewBox();
    if (viewBox.has_value()) {
        graphics::Rect::copyToInterop(*viewBox, result);
        return true;
    } else {
        return false;
    }
}
KOALA_INTEROP_2(svg_SVGSVG_GetViewBox, KBoolean, KNativePointer, KFloat*)

void impl_svg_SVGSVG_GetIntrinsicSize(KNativePointer svgPtr, KFloat width, KFloat height, KFloat dpi, KFloat result[2]) {
    SkSVGLengthContext lc({width, height}, dpi);
    auto size = graphics_ptr<SkSVGSVG>(svgPtr)->intrinsicSize(lc);
    graphics::Point::copyToInterop({size.width(), size.height()}, result);
}
KOALA_INTEROP_V5(svg_SVGSVG_GetIntrinsicSize, KNativePointer, KFloat, KFloat, KFloat, KFloat*)

void impl_svg_SVGSVG_SetX(KNativePointer svgPtr, KFloat value, KInt unit) {
    SkSVGLength lenght(value, static_cast<SkSVGLength::Unit>(unit));
    graphics_ptr<SkSVGSVG>(svgPtr)->setX(lenght);
}
KOALA_INTEROP_V3(svg_SVGSVG_SetX, KNativePointer, KFloat, KInt)

void impl_svg_SVGSVG_SetY(KNativePointer svgPtr, KFloat value, KInt unit) {
    SkSVGLength lenght(value, static_cast<SkSVGLength::Unit>(unit));
    graphics_ptr<SkSVGSVG>(svgPtr)->setY(lenght);
}
KOALA_INTEROP_V3(svg_SVGSVG_SetY, KNativePointer, KFloat, KInt)

void impl_svg_SVGSVG_SetWidth(KNativePointer svgPtr, KInt value[2]) {
    SkSVGLength lenght(reinterpret_cast<float*>(value)[0], static_cast<SkSVGLength::Unit>(value[1]));
    graphics_ptr<SkSVGSVG>(svgPtr)->setWidth(lenght);
}
KOALA_INTEROP_V2(svg_SVGSVG_SetWidth, KNativePointer, KInt*)

void impl_svg_SVGSVG_SetHeight(KNativePointer svgPtr, KInt value[2]) {
    SkSVGLength lenght(reinterpret_cast<float*>(value)[0], static_cast<SkSVGLength::Unit>(value[1]));
    graphics_ptr<SkSVGSVG>(svgPtr)->setHeight(lenght);
}
KOALA_INTEROP_V2(svg_SVGSVG_SetHeight, KNativePointer, KInt*)

void impl_svg_SVGSVG_SetPreserveAspectRatio(KNativePointer svgPtr, KInt* values) {
    graphics_ptr<SkSVGSVG>(svgPtr)->setPreserveAspectRatio(SkSVGPreserveAspectRatio { static_cast<SkSVGPreserveAspectRatio::Align>(values[0]),
                                                                             static_cast<SkSVGPreserveAspectRatio::Scale>(values[1]) });
}
KOALA_INTEROP_V2(svg_SVGSVG_SetPreserveAspectRatio, KNativePointer, KInt*)

void impl_svg_SVGSVG_SetViewBox(KNativePointer svgPtr, KFloat l, KFloat t, KFloat r, KFloat b) {
    graphics_ptr<SkSVGSVG>(svgPtr)->setViewBox(SkRect::MakeLTRB(l, t, r, b));
}
KOALA_INTEROP_DIRECT_V5(svg_SVGSVG_SetViewBox, KNativePointer, KFloat, KFloat, KFloat, KFloat)
