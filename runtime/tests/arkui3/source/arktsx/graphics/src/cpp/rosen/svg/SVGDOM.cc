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

// Rosen backend SVGDOM using NanoSVG.
// Parses SVG data via nanosvg and renders to OH_Drawing_Canvas.

#define NANOSVG_IMPLEMENTATION
#include "common-interop.h"
#include "graphics-interop-utils.h"
#include "rosen-interop.h"
#include "svg/nanosvg-dom.h"

#include <cstring>

// Reject SVGs larger than 10 MB to prevent memory exhaustion.
static const size_t MAX_SVG_SIZE = 10 * 1024 * 1024;

static void renderNSVGToRosen(NSVGimage* image, OH_Drawing_Canvas* canvas) {
    if (!image || !canvas) return;

    OH_Drawing_Path* path = OH_Drawing_PathCreate();
    OH_Drawing_Brush* brush = OH_Drawing_BrushCreate();
    OH_Drawing_Pen* pen = OH_Drawing_PenCreate();
    OH_Drawing_PenSetAntiAlias(pen, true);
    OH_Drawing_BrushSetAntiAlias(brush, true);

    for (NSVGshape* shape = image->shapes; shape != NULL; shape = shape->next) {
        if (!(shape->flags & NSVG_FLAGS_VISIBLE)) continue;

        OH_Drawing_CanvasSave(canvas);

        float tx = shape->xform[4];
        float ty = shape->xform[5];
        if (tx != 0.0f || ty != 0.0f) {
            OH_Drawing_CanvasTranslate(canvas, tx, ty);
        }

        bool hasFill = (shape->fill.type != NSVG_PAINT_NONE);
        bool hasStroke = (shape->stroke.type != NSVG_PAINT_NONE);

        if (hasFill) {
            unsigned int c = shape->fill.color;
            unsigned int a = (unsigned int)(((c >> 24) & 0xFF) * shape->opacity);
            if (a > 255) a = 255;
            OH_Drawing_BrushSetColor(brush, (a << 24) | (c & 0x00FFFFFF));
        }
        if (hasStroke) {
            unsigned int c = shape->stroke.color;
            unsigned int a = (unsigned int)(((c >> 24) & 0xFF) * shape->opacity);
            if (a > 255) a = 255;
            OH_Drawing_PenSetColor(pen, (a << 24) | (c & 0x00FFFFFF));
            OH_Drawing_PenSetWidth(pen, shape->strokeWidth > 0 ? shape->strokeWidth : 1.0f);
        }

        for (NSVGpath* nsvgPath = shape->paths; nsvgPath != NULL; nsvgPath = nsvgPath->next) {
            if (nsvgPath->npts < 2) continue;

            float* pts = nsvgPath->pts;
            int npts = nsvgPath->npts;

            OH_Drawing_PathReset(path);
            OH_Drawing_PathMoveTo(path, pts[0], pts[1]);

            int ptIdx = 0;
            while (ptIdx + 6 < npts * 2) {
                OH_Drawing_PathCubicTo(path,
                    pts[ptIdx + 2], pts[ptIdx + 3],
                    pts[ptIdx + 4], pts[ptIdx + 5],
                    pts[ptIdx + 6], pts[ptIdx + 7]);
                ptIdx += 6;
            }

            for (int i = ptIdx + 2; i < npts * 2; i += 2) {
                OH_Drawing_PathLineTo(path, pts[i], pts[i + 1]);
            }

            if (nsvgPath->closed) {
                OH_Drawing_PathClose(path);
            }

            if (hasFill) {
                OH_Drawing_CanvasAttachBrush(canvas, brush);
                OH_Drawing_CanvasDrawPath(canvas, path);
                OH_Drawing_CanvasDetachBrush(canvas);
            }
            if (hasStroke) {
                OH_Drawing_CanvasAttachPen(canvas, pen);
                OH_Drawing_CanvasDrawPath(canvas, path);
                OH_Drawing_CanvasDetachPen(canvas);
            }
        }

        OH_Drawing_CanvasRestore(canvas);
    }

    OH_Drawing_PathDestroy(path);
    OH_Drawing_BrushDestroy(brush);
    OH_Drawing_PenDestroy(pen);
}

// ============================================================================
// SVGDOM API implementation
// ============================================================================

static void deleteNanoSVGDOM(KNativePointer ptr) {
    auto* dom = graphics_ptr<NanoSVGDOM>(ptr);
    if (dom) delete dom;
}

KNativePointer impl_svg_SVGDOM_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteNanoSVGDOM);
}
KOALA_INTEROP_DIRECT_0(svg_SVGDOM_GetFinalizer, KNativePointer)

KNativePointer impl_svg_SVGDOM_MakeFromData(KNativePointer dataPtr) {
    auto* data = graphics_ptr<RosenData>(dataPtr);
    if (!data || !data->bytes() || data->getSize() == 0) return nullptr;

    size_t len = data->getSize();
    if (len > MAX_SVG_SIZE) {
        return nullptr;
    }

    // nanosvg needs a null-terminated string — make a copy
    char* svgStr = static_cast<char*>(malloc(len + 1));
    if (!svgStr) return nullptr;
    memcpy(svgStr, data->bytes(), len);
    svgStr[len] = '\0';

    NSVGimage* image = nsvgParse(svgStr, "px", 96.0f);
    free(svgStr);

    if (!image) return nullptr;

    auto* dom = new NanoSVGDOM();
    dom->image = image;
    dom->width = image->width;
    dom->height = image->height;
    return graphics_register_ptr(dom);
}
KOALA_INTEROP_DIRECT_1(svg_SVGDOM_MakeFromData, KNativePointer, KNativePointer)

KNativePointer impl_svg_SVGDOM_GetRoot(KNativePointer domPtr) {
    return domPtr;
}
KOALA_INTEROP_DIRECT_1(svg_SVGDOM_GetRoot, KNativePointer, KNativePointer)

void impl_svg_SVGDOM_GetContainerSize(KNativePointer domPtr, KFloat point[2]) {
    auto* dom = graphics_ptr<NanoSVGDOM>(domPtr);
    if (dom) {
        point[0] = dom->width;
        point[1] = dom->height;
    } else {
        point[0] = 0.0f;
        point[1] = 0.0f;
    }
}
KOALA_INTEROP_V2(svg_SVGDOM_GetContainerSize, KNativePointer, KFloat*)

void impl_svg_SVGDOM_SetContainerSize(KNativePointer domPtr, KFloat width, KFloat height) {
    auto* dom = graphics_ptr<NanoSVGDOM>(domPtr);
    if (dom) {
        dom->width = width;
        dom->height = height;
    }
}
KOALA_INTEROP_DIRECT_V3(svg_SVGDOM_SetContainerSize, KNativePointer, KFloat, KFloat)

void impl_svg_SVGDOM_Render(KNativePointer domPtr, KNativePointer canvasPtr) {
    auto* dom = graphics_ptr<NanoSVGDOM>(domPtr);
    auto* canvas = graphics_ptr<OH_Drawing_Canvas>(canvasPtr);
    if (dom && dom->image && canvas) {
        // Apply container size scaling so that SVG intrinsic coordinates
        // map to the target rect set via SetWidth/SetHeight on the root.
        float scaleX = (dom->width > 0 && dom->image->width > 0)
            ? dom->width / dom->image->width : 1.0f;
        float scaleY = (dom->height > 0 && dom->image->height > 0)
            ? dom->height / dom->image->height : 1.0f;

        OH_Drawing_CanvasSave(canvas);
        OH_Drawing_CanvasScale(canvas, scaleX, scaleY);
        renderNSVGToRosen(dom->image, canvas);
        OH_Drawing_CanvasRestore(canvas);
    }
}
KOALA_INTEROP_DIRECT_V2(svg_SVGDOM_Render, KNativePointer, KNativePointer)
