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

// Android SVGDOM using NanoSVG.
// SVG data arrives as a raw pointer (AndroidData struct, not JNI).
// Parsing is pure C (nanosvg). Rendering uses android.graphics.*
// via JniCaller — same pattern as Path.cc / Canvas.cc / Paint.cc.

#define NANOSVG_IMPLEMENTATION
#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>
#include <cstring>
#include <cstdlib>
#include "nanosvg.h"
#include "svg/nanosvg-dom.h"

#define LOG_TAG "GraphicsNanoSVGDOM"

// Reject SVGs larger than 10 MB to prevent memory exhaustion.
static const size_t MAX_SVG_SIZE = 10 * 1024 * 1024;

// Mirror of AndroidData from Data.cc — raw struct, not JNI
struct AndroidData {
    void* data;
    unsigned int length;
    jboolean ownsData;
};

// --- JNI helpers for Path, Paint, Canvas ---
// These match the pattern used in Path.cc / Paint.cc / Canvas.cc

static jobject makeGlobalRef(jobject local) {
    return getEnv()->NewGlobalRef(local);
}

static void deleteGlobalRef(jobject ref) {
    if (ref) getEnv()->DeleteGlobalRef(ref);
}

static jobject jniNewPath() {
    jclass cls = findClass("android/graphics/Path");
    jmethodID ctor = getMethodID(cls, "<init>", "()V", false);
    return makeGlobalRef(getEnv()->NewObject(cls, ctor));
}

static void jniPathReset(jobject path) {
    JniCaller<void>::invoke("android/graphics/Path", "reset", "()V", path);
}

static void jniPathMoveTo(jobject path, float x, float y) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Path", "moveTo", "(FF)V", path,
        static_cast<jfloat>(x), static_cast<jfloat>(y));
}

static void jniPathLineTo(jobject path, float x, float y) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Path", "lineTo", "(FF)V", path,
        static_cast<jfloat>(x), static_cast<jfloat>(y));
}

static void jniPathCubicTo(jobject path,
        float x1, float y1, float x2, float y2, float x3, float y3) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Path", "cubicTo", "(FFFFFF)V", path,
        static_cast<jfloat>(x1), static_cast<jfloat>(y1),
        static_cast<jfloat>(x2), static_cast<jfloat>(y2),
        static_cast<jfloat>(x3), static_cast<jfloat>(y3));
}

static void jniPathClose(jobject path) {
    JniCaller<void>::invoke("android/graphics/Path", "close", "()V", path);
}

static jobject jniNewPaint() {
    jclass cls = findClass("android/graphics/Paint");
    jmethodID ctor = getMethodID(cls, "<init>", "()V", false);
    jobject p = getEnv()->NewObject(cls, ctor);
    // Anti-alias on by default
    JniCaller<void, jboolean>::invoke(
        "android/graphics/Paint", "setAntiAlias", "(Z)V", p, JNI_TRUE);
    return makeGlobalRef(p);
}

static void jniPaintSetColor(jobject paint, unsigned int color) {
    JniCaller<void, jint>::invoke(
        "android/graphics/Paint", "setColor", "(I)V", paint,
        static_cast<jint>(color));
}

static void jniPaintSetStyleFill(jobject paint) {
    jclass cls = findClass("android/graphics/Paint$Style");
    jfieldID fld = getEnv()->GetStaticFieldID(cls, "FILL", "Landroid/graphics/Paint$Style;");
    jobject style = getEnv()->GetStaticObjectField(cls, fld);
    JniCaller<void, jobject>::invoke(
        "android/graphics/Paint", "setStyle", "(Landroid/graphics/Paint$Style;)V", paint, style);
    getEnv()->DeleteLocalRef(style);
}

static void jniPaintSetStyleStroke(jobject paint) {
    jclass cls = findClass("android/graphics/Paint$Style");
    jfieldID fld = getEnv()->GetStaticFieldID(cls, "STROKE", "Landroid/graphics/Paint$Style;");
    jobject style = getEnv()->GetStaticObjectField(cls, fld);
    JniCaller<void, jobject>::invoke(
        "android/graphics/Paint", "setStyle", "(Landroid/graphics/Paint$Style;)V", paint, style);
    getEnv()->DeleteLocalRef(style);
}

static void jniPaintSetStrokeWidth(jobject paint, float width) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Paint", "setStrokeWidth", "(F)V", paint,
        static_cast<jfloat>(width));
}

static void jniCanvasSave(jobject canvas) {
    JniCaller<jint>::invoke("android/graphics/Canvas", "save", "()I", canvas);
}

static void jniCanvasRestore(jobject canvas) {
    JniCaller<void>::invoke("android/graphics/Canvas", "restore", "()V", canvas);
}

static void jniCanvasTranslate(jobject canvas, float dx, float dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "translate", "(FF)V", canvas,
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}

static void jniCanvasScale(jobject canvas, float sx, float sy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Canvas", "scale", "(FF)V", canvas,
        static_cast<jfloat>(sx), static_cast<jfloat>(sy));
}

static void jniCanvasDrawPath(jobject canvas, jobject path, jobject paint) {
    JniCaller<void, jobject, jobject>::invoke(
        "android/graphics/Canvas", "drawPath",
        "(Landroid/graphics/Path;Landroid/graphics/Paint;)V",
        canvas, path, paint);
}

static unsigned int blendColor(unsigned int color, float opacity) {
    unsigned int a = (unsigned int)(((color >> 24) & 0xFF) * opacity);
    if (a > 255) a = 255;
    return (a << 24) | (color & 0x00FFFFFF);
}

// --- Rendering ---

static void renderNSVGToAndroid(NSVGimage* image, KNativePointer canvasPtr) {
    if (!image || !canvasPtr) return;

    jobject canvas = reinterpret_cast<jobject>(canvasPtr);
    jobject path = jniNewPath();
    jobject fillPaint = jniNewPaint();
    jobject strokePaint = jniNewPaint();
    jniPaintSetStyleFill(fillPaint);
    jniPaintSetStyleStroke(strokePaint);

    for (NSVGshape* shape = image->shapes; shape != NULL; shape = shape->next) {
        if (!(shape->flags & NSVG_FLAGS_VISIBLE)) continue;

        jniCanvasSave(canvas);

        float tx = shape->xform[4];
        float ty = shape->xform[5];
        if (tx != 0.0f || ty != 0.0f) {
            jniCanvasTranslate(canvas, tx, ty);
        }

        bool hasFill = (shape->fill.type != NSVG_PAINT_NONE);
        bool hasStroke = (shape->stroke.type != NSVG_PAINT_NONE);

        if (hasFill) {
            jniPaintSetColor(fillPaint, blendColor(shape->fill.color, shape->opacity));
        }
        if (hasStroke) {
            jniPaintSetColor(strokePaint, blendColor(shape->stroke.color, shape->opacity));
            jniPaintSetStrokeWidth(strokePaint,
                shape->strokeWidth > 0 ? shape->strokeWidth : 1.0f);
        }

        for (NSVGpath* nsvgPath = shape->paths; nsvgPath != NULL; nsvgPath = nsvgPath->next) {
            if (nsvgPath->npts < 2) continue;

            jniPathReset(path);
            float* pts = nsvgPath->pts;
            int npts = nsvgPath->npts;

            jniPathMoveTo(path, pts[0], pts[1]);

            int ptIdx = 0;
            while (ptIdx + 6 < npts * 2) {
                jniPathCubicTo(path,
                    pts[ptIdx + 2], pts[ptIdx + 3],
                    pts[ptIdx + 4], pts[ptIdx + 5],
                    pts[ptIdx + 6], pts[ptIdx + 7]);
                ptIdx += 6;
            }
            for (int i = ptIdx + 2; i < npts * 2; i += 2) {
                jniPathLineTo(path, pts[i], pts[i + 1]);
            }
            if (nsvgPath->closed) {
                jniPathClose(path);
            }

            if (hasFill)  jniCanvasDrawPath(canvas, path, fillPaint);
            if (hasStroke) jniCanvasDrawPath(canvas, path, strokePaint);
        }

        jniCanvasRestore(canvas);
    }

    deleteGlobalRef(path);
    deleteGlobalRef(fillPaint);
    deleteGlobalRef(strokePaint);
}

// --- SVGDOM API ---

static void deleteNanoSVGDOM(KNativePointer ptr) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(ptr);
    if (dom) delete dom;
}

KNativePointer impl_svg_SVGDOM_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteNanoSVGDOM);
}
KOALA_INTEROP_DIRECT_0(svg_SVGDOM_GetFinalizer, KNativePointer)

KNativePointer impl_svg_SVGDOM_MakeFromData(KNativePointer dataPtr) {
    auto* data = reinterpret_cast<AndroidData*>(dataPtr);
    if (!data || !data->data || data->length == 0) return nullptr;

    size_t len = data->length;
    if (len > MAX_SVG_SIZE) return nullptr;

    char* svgStr = static_cast<char*>(malloc(len + 1));
    if (!svgStr) return nullptr;
    memcpy(svgStr, data->data, len);
    svgStr[len] = '\0';

    NSVGimage* image = nsvgParse(svgStr, "px", 96.0f);
    free(svgStr);

    if (!image) return nullptr;

    auto* dom = new NanoSVGDOM();
    dom->image = image;
    dom->width = image->width;
    dom->height = image->height;
    return reinterpret_cast<KNativePointer>(dom);
}
KOALA_INTEROP_DIRECT_1(svg_SVGDOM_MakeFromData, KNativePointer, KNativePointer)

KNativePointer impl_svg_SVGDOM_GetRoot(KNativePointer domPtr) {
    return domPtr;
}
KOALA_INTEROP_DIRECT_1(svg_SVGDOM_GetRoot, KNativePointer, KNativePointer)

void impl_svg_SVGDOM_GetContainerSize(KNativePointer domPtr, KFloat point[2]) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(domPtr);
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
    auto* dom = reinterpret_cast<NanoSVGDOM*>(domPtr);
    if (dom) {
        dom->width = width;
        dom->height = height;
    }
}
KOALA_INTEROP_DIRECT_V3(svg_SVGDOM_SetContainerSize, KNativePointer, KFloat, KFloat)

void impl_svg_SVGDOM_Render(KNativePointer domPtr, KNativePointer canvasPtr) {
    auto* dom = reinterpret_cast<NanoSVGDOM*>(domPtr);
    if (!dom || !dom->image || !canvasPtr) return;

    jobject canvas = reinterpret_cast<jobject>(canvasPtr);

    // Apply container size scaling so SVG intrinsic coordinates
    // map to the target rect set via SetWidth/SetHeight on the root.
    float scaleX = (dom->width > 0 && dom->image->width > 0)
        ? dom->width / dom->image->width : 1.0f;
    float scaleY = (dom->height > 0 && dom->image->height > 0)
        ? dom->height / dom->image->height : 1.0f;

    if (scaleX != 1.0f || scaleY != 1.0f) {
        jniCanvasSave(canvas);
        jniCanvasScale(canvas, scaleX, scaleY);
        renderNSVGToAndroid(dom->image, canvasPtr);
        jniCanvasRestore(canvas);
    } else {
        renderNSVGToAndroid(dom->image, canvasPtr);
    }
}
KOALA_INTEROP_DIRECT_V2(svg_SVGDOM_Render, KNativePointer, KNativePointer)
