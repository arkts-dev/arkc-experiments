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

#include "SkPath.h"
#include "SkRuntimeEffect.h"
#include "SkCodec.h"
#include "SkFlattenable.h"

// Forward declarations of Skia types
class SkPaint;
class SkPicture;
class SkPictureRecorder;
class SkDrawable;
class CustomDrawable;
class SkCanvas;
class SkBitmap;
class SkPixelRef;
class SkPath;
class SkPathMeasure;
class SkImage;
class SkImage_Base;
class SkFont;
class SkSurface;
class SkTextBlob;
class SkShader;
class SkColorFilter;
class SkImageFilter;
class SkMaskFilter;
class SkPathEffect;
class SkBlender;
class SkRegion;
class SkColorSpace;
class SkTypeface;
class SkData;
class SkString;
class SkWStream;
class SkSVGDOM;
class SkSVGSVG;
struct SkPoint;
struct SkIPoint;
struct SkRSXform;
class SkTextBlobBuilder;
class SkFontMgr;
class SkFontStyleSet;
// Paragraph types
namespace skia { namespace textlayout {
class Paragraph;
class ParagraphImpl;
class ParagraphBuilder;
struct ParagraphStyle;
struct StrutStyle;
class TextStyle;
class FontCollection;
class TypefaceFontProvider;
class TypefaceFontStyleSet;
class LineMetrics;
struct TextBox;
class ParagraphCache;
}}
using SkParagraph = skia::textlayout::Paragraph;
using SkParagraphImpl = skia::textlayout::ParagraphImpl;
using SkParagraphBuilder = skia::textlayout::ParagraphBuilder;
using SkParagraphStyle = skia::textlayout::ParagraphStyle;
using SkStrutStyle = skia::textlayout::StrutStyle;
using SkTextStyle = skia::textlayout::TextStyle;
using SkFontCollection = skia::textlayout::FontCollection;
using SkTypefaceFontProvider = skia::textlayout::TypefaceFontProvider;
using SkTypefaceFontStyleSet = skia::textlayout::TypefaceFontStyleSet;
using SkLineMetrics = skia::textlayout::LineMetrics;
using SkTextBox = skia::textlayout::TextBox;
using SkParagraphCache = skia::textlayout::ParagraphCache;
// Other graphics types
class SkCodec;
class SkPixmap;
class SkRRect;
class SkMatrix;
class SkVertices;
class SkYUVAPixmapInfo;
class SkFlattenable;
class SkRuntimeEffect;
// SkRuntimeShaderBuilder: defined as using alias in Skia m152 (SkRuntimeEffect.h)
class GrDirectContext;
class GrBackendRenderTarget;
class GrRecordingContext;
#ifdef SK_METAL
// For Metal builds, match Skia's definition
using GrMTLHandle = const void*;
#else
class GrMTLHandle;
#endif
struct GrGLInterface;
struct IDXGIAdapter1;
struct ID3D12Device;
struct ID3D12CommandQueue;
struct RedrawerPeerBase;
struct RedrawerData;
struct GraphicsNativeRenderer;
struct SkoalaNativeModule;
class TextBlobIter;
// SkPathIter: now standalone class in m152 (SkPathIter.h)
using KPointersArray = std::vector<KNativePointer>;

// Accessibility types
class AccessibilityTreeHost;

enum class NativeType {
    Unknown,
    SkPaint,
    SkPicture,
    SkPictureRecorder,
    SkDrawable,
    CustomDrawable,
    SkCanvas,
    SkBitmap,
    SkPixelRef,
    SkPath,
    SkPathMeasure,
    SkImage,
    SkFont,
    SkSurface,
    SkTextBlob,
    SkShader,
    SkColorFilter,
    SkImageFilter,
    SkMaskFilter,
    SkPathEffect,
    SkBlender,
    SkRegion,
    SkColorSpace,
    SkTypeface,
    SkFontMgr,
    SkFontStyleSet,
    SkData,
    SkString,
    SkWStream,
    SkSVGDOM,
    SkSVGSVG,
    SkPoint,
    SkIPoint,
    SkRSXform,
    SkTextBlobBuilder,
    // Paragraph types
    SkParagraph,
    SkParagraphImpl,
    SkParagraphBuilder,
    SkParagraphStyle,
    SkStrutStyle,
    SkTextStyle,
    SkFontCollection,
    SkTypefaceFontProvider,
    SkTypefaceFontStyleSet,
    SkLineMetrics,
    SkTextBox,
    SkParagraphCache,
    // Other graphics types
    SkCodec,
    SkCodecFrameInfo,
    SkPixmap,
    SkRRect,
    SkMatrix,
    SkVertices,
    SkYUVAPixmapInfo,
    SkFlattenable,
    SkRuntimeEffect,
    SkRuntimeEffectResult,
    SkRuntimeShaderBuilder,
    StdVectorFrameInfo,
    FloatPtr,
    VoidPtr,
    BytePtr,
    GrDirectContext,
    GrBackendRenderTarget,
    GrRecordingContext,
    GrMTLHandle,
    GrGLInterface,
    IDXGIAdapter1,
    ID3D12Device,
    ID3D12CommandQueue,
    RedrawerPeerBase,
    RedrawerData,
    GraphicsNativeRenderer,
    SkoalaNativeModule,
    TextBlobIter,
    SkPathIter,
    StdVectorPointer,
    StdVectorString,
    StdVectorSkString,
    AccessibilityTreeHost,
    // Add more as needed
};

// Primary template (returns Unknown for unregistered types)
template<typename T>
inline NativeType nativeTypeFor() { return NativeType::Unknown; }

// Check if a type ID represents an unknown/unregistered type
inline bool isTypeUnknown(NativeType type) { return type == NativeType::Unknown; }

// Convert type ID to string for error messages
inline const char* nativeTypeToString(int type) {
    switch (static_cast<NativeType>(type)) {
        case NativeType::Unknown: return "Unknown";
        case NativeType::SkPaint: return "SkPaint";
        case NativeType::SkPicture: return "SkPicture";
        case NativeType::SkPictureRecorder: return "SkPictureRecorder";
        case NativeType::SkDrawable: return "SkDrawable";
        case NativeType::CustomDrawable: return "CustomDrawable";
        case NativeType::SkCanvas: return "SkCanvas";
        case NativeType::SkBitmap: return "SkBitmap";
        case NativeType::SkPixelRef: return "SkPixelRef";
        case NativeType::SkPath: return "SkPath";
        case NativeType::SkPathMeasure: return "SkPathMeasure";
        case NativeType::SkImage: return "SkImage";
        case NativeType::SkFont: return "SkFont";
        case NativeType::SkSurface: return "SkSurface";
        case NativeType::SkTextBlob: return "SkTextBlob";
        case NativeType::SkShader: return "SkShader";
        case NativeType::SkColorFilter: return "SkColorFilter";
        case NativeType::SkImageFilter: return "SkImageFilter";
        case NativeType::SkMaskFilter: return "SkMaskFilter";
        case NativeType::SkPathEffect: return "SkPathEffect";
        case NativeType::SkBlender: return "SkBlender";
        case NativeType::SkRegion: return "SkRegion";
        case NativeType::SkColorSpace: return "SkColorSpace";
        case NativeType::SkTypeface: return "SkTypeface";
        case NativeType::SkFontMgr: return "SkFontMgr";
        case NativeType::SkFontStyleSet: return "SkFontStyleSet";
        case NativeType::SkData: return "SkData";
        case NativeType::SkString: return "SkString";
        case NativeType::SkWStream: return "SkWStream";
        case NativeType::SkSVGDOM: return "SkSVGDOM";
        case NativeType::SkSVGSVG: return "SkSVGSVG";
        case NativeType::SkPoint: return "SkPoint";
        case NativeType::SkIPoint: return "SkIPoint";
        case NativeType::SkRSXform: return "SkRSXform";
        case NativeType::SkTextBlobBuilder: return "SkTextBlobBuilder";
        case NativeType::SkParagraph: return "SkParagraph";
        case NativeType::SkParagraphImpl: return "SkParagraphImpl";
        case NativeType::SkParagraphBuilder: return "SkParagraphBuilder";
        case NativeType::SkParagraphStyle: return "SkParagraphStyle";
        case NativeType::SkStrutStyle: return "SkStrutStyle";
        case NativeType::SkTextStyle: return "SkTextStyle";
        case NativeType::SkFontCollection: return "SkFontCollection";
        case NativeType::SkTypefaceFontProvider: return "SkTypefaceFontProvider";
        case NativeType::SkTypefaceFontStyleSet: return "SkTypefaceFontStyleSet";
        case NativeType::SkLineMetrics: return "SkLineMetrics";
        case NativeType::SkTextBox: return "SkTextBox";
        case NativeType::SkParagraphCache: return "SkParagraphCache";
        case NativeType::SkCodec: return "SkCodec";
        case NativeType::SkCodecFrameInfo: return "SkCodecFrameInfo";
        case NativeType::SkPixmap: return "SkPixmap";
        case NativeType::SkRRect: return "SkRRect";
        case NativeType::SkMatrix: return "SkMatrix";
        case NativeType::SkVertices: return "SkVertices";
        case NativeType::SkYUVAPixmapInfo: return "SkYUVAPixmapInfo";
        case NativeType::GrDirectContext: return "GrDirectContext";
        case NativeType::GrBackendRenderTarget: return "GrBackendRenderTarget";
        case NativeType::GrRecordingContext: return "GrRecordingContext";
        case NativeType::GrMTLHandle: return "GrMTLHandle";
        case NativeType::GrGLInterface: return "GrGLInterface";
        case NativeType::IDXGIAdapter1: return "IDXGIAdapter1";
        case NativeType::ID3D12Device: return "ID3D12Device";
        case NativeType::ID3D12CommandQueue: return "ID3D12CommandQueue";
        case NativeType::RedrawerPeerBase: return "RedrawerPeerBase";
        case NativeType::RedrawerData: return "RedrawerData";
        case NativeType::TextBlobIter: return "TextBlobIter";
        case NativeType::SkPathIter: return "SkPathIter";
        case NativeType::StdVectorPointer: return "StdVectorPointer";
        case NativeType::StdVectorString: return "StdVectorString";
        case NativeType::StdVectorSkString: return "StdVectorSkString";
        case NativeType::GraphicsNativeRenderer: return "GraphicsNativeRenderer";
        case NativeType::SkoalaNativeModule: return "SkoalaNativeModule";
        case NativeType::AccessibilityTreeHost: return "AccessibilityTreeHost";
        case NativeType::SkFlattenable: return "SkFlattenable";
        case NativeType::SkRuntimeEffect: return "SkRuntimeEffect";
        case NativeType::SkRuntimeEffectResult: return "SkRuntimeEffectResult";
        case NativeType::SkRuntimeShaderBuilder: return "SkRuntimeShaderBuilder";
        case NativeType::StdVectorFrameInfo: return "StdVectorFrameInfo";
        case NativeType::FloatPtr: return "FloatPtr";
        case NativeType::VoidPtr: return "VoidPtr";
        case NativeType::BytePtr: return "BytePtr";
        default: return "Invalid";
    }
}

// Specializations for each Skia type
template<> inline NativeType nativeTypeFor<SkPaint>() { return NativeType::SkPaint; }
template<> inline NativeType nativeTypeFor<SkPicture>() { return NativeType::SkPicture; }
template<> inline NativeType nativeTypeFor<SkPictureRecorder>() { return NativeType::SkPictureRecorder; }
template<> inline NativeType nativeTypeFor<SkDrawable>() { return NativeType::SkDrawable; }
template<> inline NativeType nativeTypeFor<CustomDrawable>() { return NativeType::CustomDrawable; }
template<> inline NativeType nativeTypeFor<SkCanvas>() { return NativeType::SkCanvas; }
template<> inline NativeType nativeTypeFor<SkBitmap>() { return NativeType::SkBitmap; }
template<> inline NativeType nativeTypeFor<SkPixelRef>() { return NativeType::SkPixelRef; }
template<> inline NativeType nativeTypeFor<SkPath>() { return NativeType::SkPath; }
template<> inline NativeType nativeTypeFor<SkPathMeasure>() { return NativeType::SkPathMeasure; }
template<> inline NativeType nativeTypeFor<SkImage>() { return NativeType::SkImage; }
template<> inline NativeType nativeTypeFor<SkImage_Base>() { return NativeType::SkImage; }
template<> inline NativeType nativeTypeFor<SkFont>() { return NativeType::SkFont; }
template<> inline NativeType nativeTypeFor<SkSurface>() { return NativeType::SkSurface; }
template<> inline NativeType nativeTypeFor<SkTextBlob>() { return NativeType::SkTextBlob; }
template<> inline NativeType nativeTypeFor<SkShader>() { return NativeType::SkShader; }
template<> inline NativeType nativeTypeFor<SkColorFilter>() { return NativeType::SkColorFilter; }
template<> inline NativeType nativeTypeFor<SkImageFilter>() { return NativeType::SkImageFilter; }
template<> inline NativeType nativeTypeFor<SkMaskFilter>() { return NativeType::SkMaskFilter; }
template<> inline NativeType nativeTypeFor<SkPathEffect>() { return NativeType::SkPathEffect; }
template<> inline NativeType nativeTypeFor<SkBlender>() { return NativeType::SkBlender; }
template<> inline NativeType nativeTypeFor<SkRegion>() { return NativeType::SkRegion; }
template<> inline NativeType nativeTypeFor<SkColorSpace>() { return NativeType::SkColorSpace; }
template<> inline NativeType nativeTypeFor<SkTypeface>() { return NativeType::SkTypeface; }
template<> inline NativeType nativeTypeFor<SkFontMgr>() { return NativeType::SkFontMgr; }
template<> inline NativeType nativeTypeFor<SkFontStyleSet>() { return NativeType::SkFontStyleSet; }
template<> inline NativeType nativeTypeFor<SkData>() { return NativeType::SkData; }
template<> inline NativeType nativeTypeFor<SkString>() { return NativeType::SkString; }
template<> inline NativeType nativeTypeFor<SkWStream>() { return NativeType::SkWStream; }
template<> inline NativeType nativeTypeFor<SkSVGDOM>() { return NativeType::SkSVGDOM; }
template<> inline NativeType nativeTypeFor<SkSVGSVG>() { return NativeType::SkSVGSVG; }
template<> inline NativeType nativeTypeFor<SkPoint>() { return NativeType::SkPoint; }
template<> inline NativeType nativeTypeFor<SkIPoint>() { return NativeType::SkIPoint; }
template<> inline NativeType nativeTypeFor<SkRSXform>() { return NativeType::SkRSXform; }
template<> inline NativeType nativeTypeFor<SkTextBlobBuilder>() { return NativeType::SkTextBlobBuilder; }
// Paragraph types
template<> inline NativeType nativeTypeFor<skia::textlayout::Paragraph>() { return NativeType::SkParagraph; }
template<> inline NativeType nativeTypeFor<skia::textlayout::ParagraphImpl>() { return NativeType::SkParagraphImpl; }
template<> inline NativeType nativeTypeFor<skia::textlayout::ParagraphBuilder>() { return NativeType::SkParagraphBuilder; }
template<> inline NativeType nativeTypeFor<skia::textlayout::ParagraphStyle>() { return NativeType::SkParagraphStyle; }
template<> inline NativeType nativeTypeFor<skia::textlayout::StrutStyle>() { return NativeType::SkStrutStyle; }
template<> inline NativeType nativeTypeFor<skia::textlayout::TextStyle>() { return NativeType::SkTextStyle; }
template<> inline NativeType nativeTypeFor<skia::textlayout::FontCollection>() { return NativeType::SkFontCollection; }
template<> inline NativeType nativeTypeFor<skia::textlayout::TypefaceFontProvider>() { return NativeType::SkTypefaceFontProvider; }
template<> inline NativeType nativeTypeFor<skia::textlayout::TypefaceFontStyleSet>() { return NativeType::SkTypefaceFontStyleSet; }
template<> inline NativeType nativeTypeFor<skia::textlayout::LineMetrics>() { return NativeType::SkLineMetrics; }
template<> inline NativeType nativeTypeFor<skia::textlayout::TextBox>() { return NativeType::SkTextBox; }
template<> inline NativeType nativeTypeFor<skia::textlayout::ParagraphCache>() { return NativeType::SkParagraphCache; }
// Other graphics types
template<> inline NativeType nativeTypeFor<SkCodec>() { return NativeType::SkCodec; }
template<> inline NativeType nativeTypeFor<SkCodec::FrameInfo>() { return NativeType::SkCodecFrameInfo; }
template<> inline NativeType nativeTypeFor<SkPixmap>() { return NativeType::SkPixmap; }
template<> inline NativeType nativeTypeFor<SkRRect>() { return NativeType::SkRRect; }
template<> inline NativeType nativeTypeFor<SkMatrix>() { return NativeType::SkMatrix; }
template<> inline NativeType nativeTypeFor<SkVertices>() { return NativeType::SkVertices; }
template<> inline NativeType nativeTypeFor<SkYUVAPixmapInfo>() { return NativeType::SkYUVAPixmapInfo; }
template<> inline NativeType nativeTypeFor<GrDirectContext>() { return NativeType::GrDirectContext; }
template<> inline NativeType nativeTypeFor<GrBackendRenderTarget>() { return NativeType::GrBackendRenderTarget; }
template<> inline NativeType nativeTypeFor<GrRecordingContext>() { return NativeType::GrRecordingContext; }
template<> inline NativeType nativeTypeFor<GrMTLHandle>() { return NativeType::GrMTLHandle; }
template<> inline NativeType nativeTypeFor<GrGLInterface>() { return NativeType::GrGLInterface; }
template<> inline NativeType nativeTypeFor<IDXGIAdapter1>() { return NativeType::IDXGIAdapter1; }
template<> inline NativeType nativeTypeFor<ID3D12Device>() { return NativeType::ID3D12Device; }
template<> inline NativeType nativeTypeFor<ID3D12CommandQueue>() { return NativeType::ID3D12CommandQueue; }
template<> inline NativeType nativeTypeFor<RedrawerPeerBase>() { return NativeType::RedrawerPeerBase; }
template<> inline NativeType nativeTypeFor<RedrawerData>() { return NativeType::RedrawerData; }
template<> inline NativeType nativeTypeFor<TextBlobIter>() { return NativeType::TextBlobIter; }
template<> inline NativeType nativeTypeFor<SkPathIter>() { return NativeType::SkPathIter; }
template<> inline NativeType nativeTypeFor<std::vector<KNativePointer>>() { return NativeType::StdVectorPointer; }
template<> inline NativeType nativeTypeFor<std::vector<KStringPtr>>() { return NativeType::StdVectorString; }
template<> inline NativeType nativeTypeFor<std::vector<SkString>>() { return NativeType::StdVectorSkString; }

template<> inline NativeType nativeTypeFor<GraphicsNativeRenderer>() { return NativeType::GraphicsNativeRenderer; }
template<> inline NativeType nativeTypeFor<SkoalaNativeModule>() { return NativeType::SkoalaNativeModule; }
template<> inline NativeType nativeTypeFor<AccessibilityTreeHost>() { return NativeType::AccessibilityTreeHost; }
template<> inline NativeType nativeTypeFor<SkFlattenable>() { return NativeType::SkFlattenable; }
template<> inline NativeType nativeTypeFor<SkRuntimeEffect>() { return NativeType::SkRuntimeEffect; }
template<> inline NativeType nativeTypeFor<SkRuntimeEffect::Result>() { return NativeType::SkRuntimeEffectResult; }
template<> inline NativeType nativeTypeFor<SkRuntimeShaderBuilder>() { return NativeType::SkRuntimeShaderBuilder; }
template<> inline NativeType nativeTypeFor<std::vector<SkCodec::FrameInfo>>() { return NativeType::StdVectorFrameInfo; }
template<> inline NativeType nativeTypeFor<float>() { return NativeType::FloatPtr; }
template<> inline NativeType nativeTypeFor<void>() { return NativeType::VoidPtr; }
template<> inline NativeType nativeTypeFor<KByte>() { return NativeType::BytePtr; }

// Check if a registered type is compatible with an expected type (handles inheritance)
inline bool isCompatibleType(int registeredInt, int expectedInt) {
    if (registeredInt == expectedInt) return true;
    auto registered = static_cast<NativeType>(registeredInt);
    auto expected = static_cast<NativeType>(expectedInt);

    // SkTypefaceFontProvider is derived from SkFontMgr
    if (registered == NativeType::SkTypefaceFontProvider && expected == NativeType::SkFontMgr) return true;
    // SkTypefaceFontStyleSet is derived from SkFontStyleSet
    if (registered == NativeType::SkTypefaceFontStyleSet && expected == NativeType::SkFontStyleSet) return true;
    // SkFlattenable is base class for many Skia objects
    if (expected == NativeType::SkFlattenable) {
        switch (registered) {
            case NativeType::SkShader:
            case NativeType::SkColorFilter:
            case NativeType::SkImageFilter:
            case NativeType::SkMaskFilter:
            case NativeType::SkPathEffect:
            case NativeType::SkBlender:
            case NativeType::SkRuntimeEffect:
                return true;
            default:
                break;
        }
    }
    return false;
}

#endif // GRAPHICS_TYPE_IDS_H
