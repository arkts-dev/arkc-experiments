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

#ifndef GRAPHICS_INTEROP_H
#define GRAPHICS_INTEROP_H

#include <assert.h>
#include <bit>
#include <memory>
#include <string>
#include <iostream>

#ifdef KOALA_WINDOWS
#include <windows.h>
// Hackaround.
#undef interface
#endif

#include "SkCodec.h"
#include "SkFontMetrics.h"
#include "SkFontStyle.h"
#include "SkImageInfo.h"
#include "SkMatrix.h"
#include "SkM44.h"
#include "SkPaint.h"
#include "SkRefCnt.h"
#include "SkRect.h"
#include "SkRRect.h"
#include "SkScalar.h"
#include "SkString.h"
#include "SkSurfaceProps.h"
#include "SkSVGTypes.h"
#include "TextStyle.h"
#include "SkFont.h"
#include "SkShaper.h"
#include "SkLoadICU.h"
#include "unicode/ubrk.h"
#include "Metrics.h"
#include "ParagraphStyle.h"

#include "koala-types.h"
#include "GraphicsCursor.h"

#include "SkTypeface.h"
#include "SerializerBase.h"
#include "common-interop.h"

sk_sp<SkTypeface> getDefaultTypeface();
#include "interop-logging.h"
#include "graphics-interop-utils.h"

#include "redrawer-peer-base.h"
#include "adhocs.h"

namespace graphics {
    inline void packTwoInts(KInt a, KInt b, KInt* packed) {
        packed[0] = a;
        packed[1] = b;
    }

    inline void packIPoint(SkIPoint p, KInt* packed) {
        packTwoInts(p.fX, p.fY, packed);
    }

    inline void packISize(SkISize p, KInt* packed) {
        packTwoInts(p.fWidth, p.fHeight, packed);
    }

    inline KUInt unpackUInt(const KByte* bytes) {
        return (bytes[0] | (bytes[1] << 8) | (bytes[2] << 16) | (bytes[3] << 24));
    }

    namespace SamplingMode {
        SkSamplingOptions unpackFromFloatArray(KFloat* samplingModePtr);
    }

    namespace Rect {
        void copyToInterop(const SkRect& rect, KFloat* pointer);
    }

    namespace RRect {
        void copyToInterop(const SkRRect& rect, KFloat* pointer);
    }

    namespace Point {
        void copyToInterop(const SkPoint& point, KFloat* pointer);
    }

    namespace RRect {
        SkRRect toSkRRect(KFloat left, KFloat top, KFloat right, KFloat bottom, KFloat* jradii, KInt size);
    }

    namespace FontStyle {
        SkFontStyle fromManaged(const KInt style[3]);
        void toManaged(const SkFontStyle& fs, KInt outStyle[3]);
    }

    namespace TextIndent {
        skia::textlayout::TextIndex fromManaged(const KFloat indent[2]);
        void toManaged(skia::textlayout::TextIndex indent, KFloat outIndent[2]);
    }

    namespace ImageInfo {
       void writeImageInfoForInterop(SkImageInfo imageInfo, KInt* outImageInfo);
       SkImageInfo readImageInfoForInterop(const KInt* imageInfoInts);
    }

    namespace SurfaceProps {
        std::unique_ptr<SkSurfaceProps> toSkSurfaceProps(KInt surfacePropsInts[2]);
    }

    namespace IRect {
        std::unique_ptr<SkIRect> toSkIRect(const KInt rectInts[4]);
        SkIRect make(const KInt coords[4]);
        void toArray(const SkIRect&, KInt outArrayLength4[]);
    }

    namespace FontFeature {
        // every feature is encoded as 4 ints
        std::vector<SkShaper::Feature> fromIntArray(KInt* array, KInt featuresLen);

        // caller needs to ensure the resultArr size is sufficient (every feature is encoded as 2 ints)
        void writeToIntArray(const std::vector<skia::textlayout::FontFeature> &features, int* resultArr);

        namespace FourByteTag {
            int fromString(SkString str);
        }
    }

    namespace AnimationFrameInfo {
        void copyToInterop(const SkCodec::FrameInfo& info, KInt* dst);
        void copyToInterop(const std::vector<SkCodec::FrameInfo>& infos, KInt* dst);
    }

    namespace paragraph {
        using namespace skia::textlayout;

        KReturnArray<KNativePointer> returnLineMetrics(const std::vector<LineMetrics> &lineMetrics);

        KReturnArray<KFloat> returnTextBoxes(const std::vector<TextBox> &textBoxes);
    }

    namespace paragraph_builder {
        namespace placeholder_style {
            skia::textlayout::PlaceholderStyle make(const KFloat styleBuf[5]);
        }
    }

    namespace svg {
        namespace SVGLength {
            void copyToInterop(const SkSVGLength& length, KInt* dst);
        }

        namespace SVGPreserveAspectRatio {
            void copyToInterop(const SkSVGPreserveAspectRatio& aspectRatio, KInt* dst);
        }
    }

      namespace skrect {
        void serializeAs4Floats(const SkRect& rect, float* result);
        std::unique_ptr<SkRect> toSkRect(float* topLeftRightBottom);
        SkRect make(const KFloat coords[4]);
    }

    namespace textblob {
        std::unique_ptr<SkRect> getBlockBounds(SkTextBlob* instance);
        std::unique_ptr<SkRect> getTightBounds(SkTextBlob* instance);
        int getPositionsLength(SkTextBlob* instance);
        void getPositions(SkTextBlob* instance, float* resultArray);
        void getGlyphs(SkTextBlob* instance, unsigned short* resultArray);
        int getGlyphsLength(SkTextBlob* instance);
        bool getFirstBaseline(SkTextBlob* instance, float result[1]);
        bool getLastBaseline(SkTextBlob* instance, float result[1]);
        int getClustersLength(SkTextBlob* instance);
        bool getClusters(SkTextBlob* instance, int* clusters);
    }

    namespace finalizers {
        void deleteString(void* instance);
    }

    class UtfIndicesConverter {
    public:
        UtfIndicesConverter(const char* chars8, size_t len8);
        UtfIndicesConverter(const SkString& s);

        const char* fStart8;
        const char* fPtr8;
        const char* fEnd8;
        uint32_t fPos16;

        size_t from16To8(uint32_t i16);
        uint32_t from8To16(size_t i8);
    };
} // namespace graphics

std::unique_ptr<SkMatrix> graphicsMatrix(KFloat* matrixArray);
std::unique_ptr<SkM44> graphicsM44(KFloat* matrixArray);
std::vector<SkString> skoalaStringVector(KStringList strArray);

template <typename T>
inline T interopToPtr(KNativePointer ptr) {
    return reinterpret_cast<T>(ptr);
}

template <typename T>
KNativePointer ptrToInterop(T* ptr) {
    return ptr;
}

// Skia-specific: rawBits overload for double
static inline KLong rawBits(KDouble d) {
    union { KDouble d; KLong l; } u;
    u.d = d;
    return u.l;
}

void ExitApplicationFunction(void* engine, int code);

#endif /* GRAPHICS_INTEROP_H */
