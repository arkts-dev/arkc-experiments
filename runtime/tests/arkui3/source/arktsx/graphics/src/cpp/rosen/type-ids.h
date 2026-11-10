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

enum NativeTypeId {
    TYPE_UNKNOWN = 0,
    TYPE_CANVAS,
    TYPE_PEN,
    TYPE_BRUSH,
    TYPE_PATH,
    TYPE_BITMAP,
    TYPE_IMAGE,
    TYPE_SURFACE,
    TYPE_GPU_CONTEXT,
    TYPE_MATRIX,
    TYPE_RECT,
    TYPE_ROUND_RECT,
    TYPE_REGION,
    TYPE_SHADER_EFFECT,
    TYPE_COLOR_FILTER,
    TYPE_IMAGE_FILTER,
    TYPE_MASK_FILTER,
    TYPE_PATH_EFFECT,
    TYPE_FILTER,
    TYPE_FONT,
    TYPE_TYPEFACE,
    TYPE_TEXT_BLOB,
    TYPE_TEXT_BLOB_BUILDER,
    TYPE_FONT_MGR,
    TYPE_FONT_STYLE_SET,
    TYPE_MEMORY_STREAM,
    TYPE_RECORD_CMD,
    TYPE_RECORD_CMD_UTILS,
    TYPE_SAMPLING_OPTIONS,
    TYPE_SHADOW_LAYER,
    TYPE_PIXEL_MAP,
    TYPE_COLOR_SPACE,
    TYPE_PARAGRAPH_BUILDER_HOLDER,
    TYPE_ACCESSIBILITY_TREE_HOST,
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
        "OH_Drawing_Canvas",
        "OH_Drawing_Pen",
        "OH_Drawing_Brush",
        "OH_Drawing_Path",
        "OH_Drawing_Bitmap",
        "OH_Drawing_Image",
        "OH_Drawing_Surface",
        "OH_Drawing_GpuContext",
        "OH_Drawing_Matrix",
        "OH_Drawing_Rect",
        "OH_Drawing_RoundRect",
        "OH_Drawing_Region",
        "OH_Drawing_ShaderEffect",
        "OH_Drawing_ColorFilter",
        "OH_Drawing_ImageFilter",
        "OH_Drawing_MaskFilter",
        "OH_Drawing_PathEffect",
        "OH_Drawing_Filter",
        "OH_Drawing_Font",
        "OH_Drawing_Typeface",
        "OH_Drawing_TextBlob",
        "OH_Drawing_TextBlobBuilder",
        "OH_Drawing_FontMgr",
        "OH_Drawing_FontStyleSet",
        "OH_Drawing_MemoryStream",
        "OH_Drawing_RecordCmd",
        "OH_Drawing_RecordCmdUtils",
        "OH_Drawing_SamplingOptions",
        "OH_Drawing_ShadowLayer",
        "OH_Drawing_PixelMap",
        "OH_Drawing_ColorSpace",
        "ParagraphBuilderHolder",
        "AccessibilityTreeHost",
    };
    if (id >= 0 && id < static_cast<int>(sizeof(names) / sizeof(names[0])))
        return names[id];
    return "unknown";
}

// Type compatibility check — Rosen has no inheritance hierarchy among OH_Drawing types
inline bool isCompatibleType(int registered, int expected) {
    return registered == expected;
}

#endif // GRAPHICS_TYPE_IDS_H
