/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

// Rosen backend SVGSVG implementation (NanoSVG-based).
// SVGSVG wraps the same pointer as SVGDOM — cleanup is owned by SVGDOM.

#include "common-interop.h"
#include "graphics-interop-utils.h"
#include "svg/nanosvg-dom.h"
#include <cstring>

// SVGSVG shares the DOM pointer — no-op finalizer to avoid double-free.
static void svgsvgNoopFinalizer(KNativePointer /*ptr*/) {}

KNativePointer impl_svg_SVGSVG_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&svgsvgNoopFinalizer);
}
KOALA_INTEROP_DIRECT_0(svg_SVGSVG_GetFinalizer, KNativePointer)

KInt impl_svg_SVGSVG_GetTag(KNativePointer nodePtr) {
    return 0;  // SVGTag::SVG
}
KOALA_INTEROP_DIRECT_1(svg_SVGSVG_GetTag, KInt, KNativePointer)

void impl_svg_SVGSVG_GetX(KNativePointer svgPtr, KInt result[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        float v = dom->x;
        memcpy(&result[0], &v, sizeof(v));
        result[1] = 0;
    } else {
        result[0] = 0; result[1] = 0;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_GetX, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetY(KNativePointer svgPtr, KInt result[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        float v = dom->y;
        memcpy(&result[0], &v, sizeof(v));
        result[1] = 0;
    } else {
        result[0] = 0; result[1] = 0;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_GetY, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetHeight(KNativePointer svgPtr, KInt result[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        float h = dom->height;
        memcpy(&result[0], &h, sizeof(h));
        result[1] = 0;
    } else {
        result[0] = 0; result[1] = 0;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_GetHeight, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetWidth(KNativePointer svgPtr, KInt result[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        float w = dom->width;
        memcpy(&result[0], &w, sizeof(w));
        result[1] = 0;
    } else {
        result[0] = 0; result[1] = 0;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_GetWidth, KNativePointer, KInt*)

void impl_svg_SVGSVG_GetPreserveAspectRatio(KNativePointer svgPtr, KInt result[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        result[0] = dom->preserveAspectRatioAlign;
        result[1] = dom->preserveAspectRatioMeetOrSlice;
    } else {
        result[0] = 0; result[1] = 0;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_GetPreserveAspectRatio, KNativePointer, KInt*)

KBoolean impl_svg_SVGSVG_GetViewBox(KNativePointer svgPtr, KFloat result[4]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom && dom->hasViewBox) {
        result[0] = dom->viewBox[0];
        result[1] = dom->viewBox[1];
        result[2] = dom->viewBox[2];
        result[3] = dom->viewBox[3];
        return true;
    }
    result[0] = 0.0f; result[1] = 0.0f; result[2] = 0.0f; result[3] = 0.0f;
    return false;
}
KOALA_INTEROP_2(svg_SVGSVG_GetViewBox, KBoolean, KNativePointer, KFloat*)

void impl_svg_SVGSVG_GetIntrinsicSize(KNativePointer svgPtr, KFloat width, KFloat height, KFloat dpi, KFloat result[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        if (dom->hasViewBox) {
            result[0] = dom->viewBox[2] - dom->viewBox[0];
            result[1] = dom->viewBox[3] - dom->viewBox[1];
        } else {
            result[0] = dom->width;
            result[1] = dom->height;
        }
    } else {
        result[0] = 0.0f; result[1] = 0.0f;
    }
}
KOALA_INTEROP_V5(svg_SVGSVG_GetIntrinsicSize, KNativePointer, KFloat, KFloat, KFloat, KFloat*)

void impl_svg_SVGSVG_SetX(KNativePointer svgPtr, KFloat value, KInt unit) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) dom->x = value;
}
KOALA_INTEROP_V3(svg_SVGSVG_SetX, KNativePointer, KFloat, KInt)

void impl_svg_SVGSVG_SetY(KNativePointer svgPtr, KFloat value, KInt unit) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) dom->y = value;
}
KOALA_INTEROP_V3(svg_SVGSVG_SetY, KNativePointer, KFloat, KInt)

void impl_svg_SVGSVG_SetWidth(KNativePointer svgPtr, KInt value[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        float w;
        memcpy(&w, &value[0], sizeof(w));
        dom->width = w;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_SetWidth, KNativePointer, KInt*)

void impl_svg_SVGSVG_SetHeight(KNativePointer svgPtr, KInt value[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        float h;
        memcpy(&h, &value[0], sizeof(h));
        dom->height = h;
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_SetHeight, KNativePointer, KInt*)

void impl_svg_SVGSVG_SetPreserveAspectRatio(KNativePointer svgPtr, KInt* values) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        dom->preserveAspectRatioAlign = values[0];
        dom->preserveAspectRatioMeetOrSlice = values[1];
    }
}
KOALA_INTEROP_V2(svg_SVGSVG_SetPreserveAspectRatio, KNativePointer, KInt*)

void impl_svg_SVGSVG_SetViewBox(KNativePointer svgPtr, KFloat l, KFloat t, KFloat r, KFloat b) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(svgPtr);
    if (dom) {
        dom->viewBox[0] = l;
        dom->viewBox[1] = t;
        dom->viewBox[2] = r;
        dom->viewBox[3] = b;
        dom->hasViewBox = true;
    }
}
KOALA_INTEROP_DIRECT_V5(svg_SVGSVG_SetViewBox, KNativePointer, KFloat, KFloat, KFloat, KFloat)
