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

#ifndef GRAPHICS_TYPE_IDS_H
#define GRAPHICS_TYPE_IDS_H

// Android graphics backend type IDs.
// The android backend uses JNI objects (jobject) for graphics types,
// so there are no native C++ types to forward-declare.

enum NativeTypeId {
    TYPE_UNKNOWN = 0,
    TYPE_CANVAS,
    TYPE_PAINT,
    TYPE_PATH,
    TYPE_BITMAP,
    TYPE_REGION,
    TYPE_MATRIX,
    TYPE_SURFACE,
    TYPE_PICTURE_RECORDER,
    TYPE_DRAWABLE,
    TYPE_DATA,
    TYPE_TYPEFACE,
    TYPE_FONT_MGR,
    TYPE_PARAGRAPH,
    TYPE_COLOR_FILTER,
    TYPE_BACKEND_RENDER_TARGET,
    TYPE_BLENDER,
    TYPE_CODEC,
    TYPE_COLOR_SPACE,
    TYPE_DIRECT_CONTEXT,
    TYPE_FONT,
    TYPE_FONT_STYLE_SET,
    TYPE_FRAME_INFO,
    TYPE_IMAGE_FILTER,
    TYPE_IMAGE_GENERATOR,
    TYPE_MASK_FILTER,
    TYPE_NATIVE_RENDERER,
    TYPE_PATH_EFFECT,
    TYPE_PATH_MEASURE,
    TYPE_PATH_SEGMENT_ITERATOR,
    TYPE_PIXEL_REF,
    TYPE_PIXMAP,
    TYPE_RECORDING_CONTEXT,
    TYPE_RUNTIME_EFFECT,
    TYPE_RUNTIME_SHADER_BUILDER,
    TYPE_SHADER,
    TYPE_TEXT_BLOB,
    TYPE_TEXT_BLOB_ITER,
    TYPE_TEXT_BLOB_BUILDER,
    TYPE_TEXTURED_IMAGE,
    TYPE_EXTENSION,
    TYPE_SVG_DOM,
    TYPE_SVG_NODE,
    TYPE_SVG_SVG,
    TYPE_COUNT
};

// Primary template (returns TYPE_UNKNOWN for unregistered types)
template<typename T>
inline constexpr NativeTypeId nativeTypeFor() { return TYPE_UNKNOWN; }

// Check if a type ID represents an unknown/unregistered type
inline bool isTypeUnknown(NativeTypeId id) { return id == TYPE_UNKNOWN; }

// Convert type ID to string for error messages
inline const char* nativeTypeToString(int id) {
    static const char* names[] = {
        "unknown",
        "AndroidCanvas",
        "AndroidPaint",
        "AndroidPath",
        "AndroidBitmap",
        "AndroidRegion",
        "AndroidMatrix",
        "AndroidSurface",
        "AndroidPictureRecorder",
        "AndroidDrawable",
        "AndroidData",
        "AndroidTypeface",
        "AndroidFontMgr",
        "AndroidParagraph",
        "AndroidColorFilter",
        "AndroidBackendRenderTarget",
        "AndroidBlender",
        "AndroidCodec",
        "AndroidColorSpace",
        "AndroidDirectContext",
        "AndroidFont",
        "AndroidFontStyleSet",
        "AndroidFrameInfo",
        "AndroidImageFilter",
        "AndroidImageGenerator",
        "AndroidMaskFilter",
        "AndroidNativeRenderer",
        "AndroidPathEffect",
        "AndroidPathMeasure",
        "AndroidPathSegmentIterator",
        "AndroidPixelRef",
        "AndroidPixmap",
        "AndroidRecordingContext",
        "AndroidRuntimeEffect",
        "AndroidRuntimeShaderBuilder",
        "AndroidShader",
        "AndroidTextBlob",
        "AndroidTextBlobIter",
        "AndroidTextBlobBuilder",
        "AndroidTexturedImage",
        "AndroidExtension",
        "AndroidSvgDOM",
        "AndroidSvgNode",
        "AndroidSvgSVG",
    };
    if (id >= 0 && id < static_cast<int>(sizeof(names) / sizeof(names[0])))
        return names[id];
    return "unknown";
}

// Type compatibility check — Android JNI objects have no inheritance hierarchy here
inline bool isCompatibleType(int registered, int expected) {
    return registered == expected;
}

#endif // GRAPHICS_TYPE_IDS_H
