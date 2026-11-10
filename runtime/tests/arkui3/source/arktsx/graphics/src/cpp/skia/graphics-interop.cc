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
#include "src/core/SkUTF.h"
#include "include/core/SkImageInfo.h"
#include "TextStyle.h"
#include "RunRecordClone.h"

#include "graphics-interop.h"
#include "graphics-interop-utils.h"

#include <algorithm>

#include <stdio.h>
#include <stdlib.h>

namespace graphics {

    namespace SamplingMode {
        SkSamplingOptions unpackFromFloatArray(KFloat* array) {
            float tag = array[0];
            if (tag > 0.5) {
                return SkSamplingOptions(SkCubicResampler {array[1], array[2]});
            } else {
                SkFilterMode filter = static_cast<SkFilterMode>(std::lround(array[1]));
                SkMipmapMode mipmap = static_cast<SkMipmapMode>(std::lround(array[2]));
                return SkSamplingOptions(filter, mipmap);
            }

        }
    }

    namespace FontFeature {
        std::vector<SkShaper::Feature> fromIntArray(KInt* array, KInt featuresLen) {
            std::vector<SkShaper::Feature> features(featuresLen);
            for (int i = 0; i < featuresLen; ++i) {
                int j = i * 4;
                features[i] = {
                    static_cast<SkFourByteTag>(array[j]),
                    static_cast<uint32_t>(array[j + 1]),
                    static_cast<size_t>(array[j + 2]),
                    static_cast<size_t>(array[j + 3])
                };
            }
            return features;
        }

        void writeToIntArray(const std::vector<skia::textlayout::FontFeature> &features, int* resultArr) {
            for (size_t i = 0; i < features.size(); ++i) {
                size_t j = i * 2;
                resultArr[j] = graphics::FontFeature::FourByteTag::fromString(features[i].fName);
                resultArr[j + 1] = features[i].fValue;;
            }
        }

        namespace FourByteTag {
            int fromString(SkString str) {
                int code1 = (int)str[0];
                int code2 = (int)str[1];
                int code3 = (int)str[2];
                int code4 = (int)str[3];
                return ((code1 & 0xFF) << 24) | ((code2 & 0xFF) << 16) | ((code3 & 0xFF) << 8) | (code4 & 0xFF);
            }
        }
    }
}

void TODO(const char* message) {
    printf("TODO: %s\n", message);
    fflush(stdout);
    abort();
}

void SKOALA_ASSERT(bool condition, const char* message){
    if (!condition) {
        printf("ASSERTION FAILED: %s\n", message);
        fflush(stdout);
        abort();
    }
}

std::unique_ptr<SkMatrix> graphicsMatrix(KFloat* matrixArray) {
    if (matrixArray == nullptr)
        return std::unique_ptr<SkMatrix>(nullptr);
    else {
        KFloat* m = matrixArray;
        std::unique_ptr<SkMatrix> ptr = std::make_unique<SkMatrix>();
        ptr->setAll(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8]);
        return ptr;
    }
}

std::unique_ptr<SkM44> graphicsM44(KFloat* matrixArray) {
    if (matrixArray == nullptr)
        return std::unique_ptr<SkM44>(nullptr);
    else {
        KFloat* m = matrixArray;
        SkM44* ptr = new SkM44(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], m[10], m[11], m[12], m[13], m[14], m[15]);
        return std::unique_ptr<SkM44>(ptr);
    }
}

SkString graphicsString(const KStringPtr& s) {
    if (s.isNull()) {
        return SkString();
    } else {
        return SkString(s.c_str());
    }
}

std::vector<SkString> skoalaStringVector(KStringList strArray) {
    if (strArray.strings == nullptr || strArray.strings->size() == 0) {
        return std::vector<SkString>(0);
    }
    int arraySize = strArray.strings->size();
    std::vector<SkString> res;
    res.reserve(arraySize);
    for (int i = 0; i < arraySize; ++i) {
        res.emplace_back(strArray.strings->at(i).c_str(), strArray.strings->at(i).length());
    }
    return res;
}

namespace graphics {
    namespace Rect {
        void copyToInterop(const SkRect& rect, KFloat* ltrb) {
            if (ltrb != nullptr) {
                ltrb[0] = rect.left();
                ltrb[1] = rect.top();
                ltrb[2] = rect.right();
                ltrb[3] = rect.bottom();
            }
        }
    }
    namespace RRect {
        void copyToInterop(const SkRRect& rect, KFloat* ltrb) {
            if (ltrb != nullptr) {
                ltrb[0] = rect.rect().left();
                ltrb[1] = rect.rect().top();
                ltrb[2] = rect.rect().right();
                ltrb[3] = rect.rect().bottom();

                ltrb[4] = rect.radii(SkRRect::kUpperLeft_Corner).x();
                ltrb[5] = rect.radii(SkRRect::kUpperLeft_Corner).y();
                ltrb[6] = rect.radii(SkRRect::kUpperRight_Corner).x();
                ltrb[7] = rect.radii(SkRRect::kUpperRight_Corner).y();
                ltrb[8] = rect.radii(SkRRect::kLowerRight_Corner).x();
                ltrb[9] = rect.radii(SkRRect::kLowerRight_Corner).y();
                ltrb[10] = rect.radii(SkRRect::kLowerLeft_Corner).x();
                ltrb[11] = rect.radii(SkRRect::kLowerLeft_Corner).y();
            }
        }
    }

    namespace Point {
        void copyToInterop(const SkPoint& point, KFloat* xy) {
            if (xy != nullptr) {
                xy[0] = point.x();
                xy[1] = point.y();
            }
        }
    }

    namespace RRect {
        SkRRect toSkRRect(KFloat left, KFloat top, KFloat right, KFloat bottom, KFloat* radii, KInt radiiSize) {
            SkRect rect {left, top, right, bottom};
            SkRRect rrect = SkRRect::MakeEmpty();
            switch (radiiSize) {
                case 1:
                    rrect.setRectXY(rect, radii[0], radii[0]);
                    break;
                case 2:
                    rrect.setRectXY(rect, radii[0], radii[1]);
                    break;
                case 4: {
                    SkVector vradii[4] = {{radii[0], radii[0]}, {radii[1], radii[1]}, {radii[2], radii[2]}, {radii[3], radii[3]}};
                    rrect.setRectRadii(rect, vradii);
                    break;
                }
                case 8: {
                    SkVector vradii[4] = {{radii[0], radii[1]}, {radii[2], radii[3]}, {radii[4], radii[5]}, {radii[6], radii[7]}};
                    rrect.setRectRadii(rect, vradii);
                    break;
                }
            }
            return rrect;
        }
    }
    namespace FontStyle {
        SkFontStyle fromManaged(const KInt style[3]) {
            return SkFontStyle(style[0], style[1], static_cast<SkFontStyle::Slant>(style[2]));
        }

        void toManaged(const SkFontStyle& fs, KInt outStyle[3]) {
            outStyle[0] = fs.weight();
            outStyle[1] = fs.width();
            outStyle[2] = static_cast<int>(fs.slant());
        }
    }

    namespace TextIndent {
        skia::textlayout::TextIndex fromManaged(const KFloat indent[2]) {
            skia::textlayout::TextIndex textIndent;
            return static_cast<skia::textlayout::TextIndex>(static_cast<size_t>(indent[0]));
            
            
        }

        void toManaged(skia::textlayout::TextIndex indent, KFloat outIndent[2]) {
            outIndent[0] = static_cast<KFloat>(indent);
            outIndent[1] = 0;
        }
    }

    namespace ImageInfo {
        void writeImageInfoForInterop(SkImageInfo imageInfo, KInt* outImageInfo) {
            SkColorSpace* colorSpace = imageInfo.refColorSpace().release();
            uintptr_t colorSpaceNativePtr = reinterpret_cast<uintptr_t>(colorSpace);
            graphics_register_ptr(colorSpace);
            outImageInfo[0] = static_cast<int>(imageInfo.colorType());
            outImageInfo[1] = static_cast<int>(imageInfo.alphaType());
            outImageInfo[2] = (colorSpaceNativePtr >> 0x00) & 0xFFFFFFFF;
            outImageInfo[3] = (colorSpaceNativePtr >> 0x20) & 0xFFFFFFFF;
            outImageInfo[4] = imageInfo.width();
            outImageInfo[5] = imageInfo.height();
        }

        SkImageInfo readImageInfoForInterop(const KInt* imageInfoInts) {
            if (imageInfoInts == nullptr) {
                return SkImageInfo::MakeUnknown();
            }
            SkColorType colorType = static_cast<SkColorType>(imageInfoInts[0]);
            SkAlphaType alphaType = static_cast<SkAlphaType>(imageInfoInts[1]);
            uintptr_t colorSpacePtr = (static_cast<uintptr_t>(imageInfoInts[2]) & 0xFFFFFFFF) |
                                      ((static_cast<uintptr_t>(imageInfoInts[3]) & 0xFFFFFFFF) << 0x20);
            auto colorSpace = sk_ref_sp<SkColorSpace>(reinterpret_cast<SkColorSpace*>(colorSpacePtr));
            int width = imageInfoInts[4];
            int height = imageInfoInts[5];
            return SkImageInfo::Make(width, height, colorType, alphaType, colorSpace);
        }
    }

    namespace SurfaceProps {
        std::unique_ptr<SkSurfaceProps> toSkSurfaceProps(KInt surfacePropsInts[2]) {
            if (surfacePropsInts == nullptr) {
                return std::unique_ptr<SkSurfaceProps>(nullptr);
            }
            int flags = surfacePropsInts[0];
            SkPixelGeometry geom = static_cast<SkPixelGeometry>(surfacePropsInts[1]);
            return std::make_unique<SkSurfaceProps>(flags, geom);
        }
    }

    namespace IRect {
        std::unique_ptr<SkIRect> toSkIRect(const KInt rectInts[4]) {
            if (rectInts == nullptr)
                return std::unique_ptr<SkIRect>(nullptr);
            else {
                return std::unique_ptr<SkIRect>(new SkIRect{
                    rectInts[0], rectInts[1], rectInts[2], rectInts[3]
                });
            }
        }

        SkIRect make(const KInt coords[4]) {
            return SkIRect::MakeLTRB(coords[0], coords[1], coords[2], coords[3]);
        }

        void toArray(const SkIRect& rect, KInt outRect[]) {
            outRect[0] = rect.left();
            outRect[1] = rect.top();
            outRect[2] = rect.right();
            outRect[3] = rect.bottom();
        }
    }

    namespace AnimationFrameInfo {
        static void copyToInteropAtIndex(const SkCodec::FrameInfo& info, KInt* repr, size_t index) {
            repr += (index * 11);
            repr[0] = info.fRequiredFrame;
            repr[1] = info.fDuration;
            repr[2] = static_cast<KInt>(info.fFullyReceived);
            repr[3] = static_cast<KInt>(info.fAlphaType);
            repr[4] = static_cast<KInt>(info.fHasAlphaWithinBounds);
            repr[5] = static_cast<KInt>(info.fDisposalMethod);
            repr[6] = static_cast<KInt>(info.fBlend);
            repr[7] = info.fFrameRect.left();
            repr[8] = info.fFrameRect.top();
            repr[9] = info.fFrameRect.right();
            repr[10] = info.fFrameRect.bottom();
        }

        void copyToInterop(const SkCodec::FrameInfo& info, KInt* repr) {
            copyToInteropAtIndex(info, repr, 0);
        }

        void copyToInterop(const std::vector<SkCodec::FrameInfo>& infos, KInt* repr) {
            size_t i = 0;
            for (const auto& info : infos) {
                copyToInteropAtIndex(info, repr, i++);
            }
        }

    }

    namespace paragraph {
        using namespace skia::textlayout;

        KReturnArray<KNativePointer> returnLineMetrics(const std::vector<LineMetrics> &lineMetrics) {
            // std::cout << "Returning LineMetrics array of size: " << lineMetrics.size() << std::endl;
            size_t size = lineMetrics.size();
            KNativePointer* returnBuffer = new KNativePointer[size + 1];
            returnBuffer[0] = reinterpret_cast<KNativePointer>(size);
            for (size_t i = 0; i < size; ++i) {
                auto* t = new LineMetrics(lineMetrics[i]);
                returnBuffer[i + 1] = graphics_register_ptr(t);
            }
            return KReturnArray<KNativePointer> {
                returnBuffer,
                size + 1,
                [](KNativePointer* ptr) {
                    if (ptr != nullptr) {
                        size_t size = reinterpret_cast<size_t>(ptr[0]);
                        // std::cout << "Deleting array of size: " << size << std::endl;
                        // for (size_t i = 0; i < size; ++i) {
                        //     std::cout << "Deleting element " << i << std::endl;
                        //     delete reinterpret_cast<LineMetrics*>(ptr[i + 1]);
                        // }
                        // delete[] ptr;
                    }
                }
            };
        }

        KReturnArray<KFloat> returnTextBoxes(const std::vector<TextBox> &textBoxes) {
            // std::cout << "Returning TextBox array of size: " << textBoxes.size() << std::endl;
            size_t size = textBoxes.size();
            KFloat* returnBuffer = new KFloat[size * 5 + 1];
            returnBuffer[0] = static_cast<KFloat>(size);
            for (size_t i = 0; i < size; ++i) {
                const TextBox& box = textBoxes[i];
                size_t baseIndex = i * 5 + 1;
                returnBuffer[baseIndex + 0] = box.rect.fLeft;
                returnBuffer[baseIndex + 1] = box.rect.fTop;
                returnBuffer[baseIndex + 2] = box.rect.fRight;
                returnBuffer[baseIndex + 3] = box.rect.fBottom;
                returnBuffer[baseIndex + 4] = static_cast<KFloat>(box.direction);
            }
            return KReturnArray<KFloat> {
                returnBuffer,
                size * 5 + 1,
                [](KFloat* ptr) {
                    if (ptr != nullptr) {
                        delete[] ptr;
                    }
                }
            };
        }
    }

    namespace paragraph_builder {
        namespace placeholder_style {
            using namespace skia::textlayout;

            PlaceholderStyle make(const KFloat styleBuf[5]) {
                auto width = styleBuf[0];
                auto height = styleBuf[1];
                auto alignment = static_cast<PlaceholderAlignment>(static_cast<int>(styleBuf[2]));
                auto baseline = static_cast<TextBaseline>(static_cast<int>(styleBuf[3]));
                auto offset = styleBuf[4];
                return PlaceholderStyle(
                    width,
                    height,
                    alignment,
                    baseline,
                    offset
                );
            }
        } // end namespace placeholder_style
    } // end namespace paragraph_builder

    namespace svg {
        namespace SVGLength {
            void copyToInterop(const SkSVGLength& length, KInt* result) {
                result[0] = rawBits(length.value());
                result[1] = static_cast<KInt>(length.unit());
            }
        }

        namespace SVGPreserveAspectRatio {
            void copyToInterop(const SkSVGPreserveAspectRatio& aspectRatio, KInt* result) {
                result[0] = static_cast<KInt>(aspectRatio.fAlign);
                result[1] = static_cast<KInt>(aspectRatio.fScale);
            }
        }
    }


    namespace skrect {
        void serializeAs4Floats(const SkRect& rect, float* result) {
            result[0] = rect.fLeft;
            result[1] = rect.fTop;
            result[2] = rect.fRight;
            result[3] = rect.fBottom;
        }

        std::unique_ptr<SkRect> toSkRect(float* topLeftRightBottom) {
            if (topLeftRightBottom == nullptr) {
                return std::unique_ptr<SkRect>(nullptr);
            } else {
                SkRect* rect = new SkRect();
                rect->setLTRB(
                    topLeftRightBottom[0], topLeftRightBottom[1],
                    topLeftRightBottom[2], topLeftRightBottom[3]
                );
                return std::unique_ptr<SkRect>(rect);
            }
        }

        SkRect make(const KFloat coords[4]) {
            return SkRect::MakeLTRB(coords[0], coords[1], coords[2], coords[3]);
        }
    }

        namespace textblob {
            std::unique_ptr<SkRect> getBlockBounds(SkTextBlob* instance) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;

                auto bounds = new SkRect();
                SkFontMetrics metrics;

                while (iter.next(&run)) {
                    // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    if (runRecord->positioning() != 2) // kFull_Positioning
                        return std::unique_ptr<SkRect>(nullptr);

                    SkScalar* posBuffer = runRecord->posBuffer();
                    const SkFont& font = runRecord->fFont;
                    font.getMetrics(&metrics);

                    SkScalar lastLeft = posBuffer[(run.fGlyphCount - 1) * 2];
                    SkScalar lastWidth;
                    if (run.fGlyphCount > 1 && SkScalarNearlyEqual(posBuffer[(run.fGlyphCount - 2) * 2], lastLeft))
                        lastWidth = 0;
                    else
                        font.getWidths(SkSpan<const SkGlyphID>{&run.fGlyphIndices[run.fGlyphCount - 1], 1}, SkSpan<SkScalar>{&lastWidth, 1});

                    auto runBounds = SkRect::MakeLTRB(posBuffer[0], posBuffer[1] + metrics.fAscent, lastLeft + lastWidth, posBuffer[1] + metrics.fDescent);
                    bounds->join(runBounds);
                }

                return std::unique_ptr<SkRect>(bounds);
            }

            std::unique_ptr<SkRect> getTightBounds(SkTextBlob* instance) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                auto bounds = new SkRect();
                SkRect tmpBounds;
                while (iter.next(&run)) {
                    // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    if (runRecord->positioning() != 2) // kFull_Positioning
                        return std::unique_ptr<SkRect>(nullptr);

                    runRecord->fFont.measureText(runRecord->glyphBuffer(), run.fGlyphCount * sizeof(uint16_t), SkTextEncoding::kGlyphID, &tmpBounds, nullptr);
                    SkScalar* posBuffer = runRecord->posBuffer();
                    tmpBounds.offset(posBuffer[0], posBuffer[1]);
                    bounds->join(tmpBounds);
                }
                return std::unique_ptr<SkRect>(bounds);
            }

            int getPositionsLength(SkTextBlob* instance) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                int count = 0;
                while (iter.next(&run)) {
                    // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    unsigned scalarsPerGlyph = RunRecordClone::ScalarsPerGlyph(runRecord->positioning());
                    count += run.fGlyphCount * scalarsPerGlyph;
                }
                return count;
            }

            void getPositions(SkTextBlob* instance, float* resultArray) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                size_t stored = 0;

                while (iter.next(&run)) {
                    // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    unsigned scalarsPerGlyph = RunRecordClone::ScalarsPerGlyph(runRecord->positioning());
                    memcpy(&resultArray[stored], runRecord->posBuffer(), run.fGlyphCount * scalarsPerGlyph * sizeof(SkScalar));
                    stored += run.fGlyphCount * scalarsPerGlyph;
                }
            }

            void getGlyphs(SkTextBlob* instance, unsigned short* resultArray) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;

                size_t stored = 0;
                while (iter.next(&run)) {
                    memcpy(&resultArray[stored], run.fGlyphIndices, run.fGlyphCount * sizeof(uint16_t));
                    stored += run.fGlyphCount;
                }
            }

            int getGlyphsLength(SkTextBlob* instance) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                int stored = 0;
                while (iter.next(&run)) {
                    stored += run.fGlyphCount;
                }
                return stored;
            }

            bool getFirstBaseline(SkTextBlob* instance, float result[1]) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                if (iter.next(&run)) {
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    if (runRecord->positioning() != 2) // kFull_Positioning
                        return false;
                    result[0] = runRecord->posBuffer()[1];
                    return true;
                }
                return false;
            }

            bool getLastBaseline(SkTextBlob* instance, float result[1]) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                SkScalar baseline = 0;
                while (iter.next(&run)) {
                    // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    if (runRecord->positioning() != 2) // kFull_Positioning
                        return false;

                    baseline = std::max(baseline, runRecord->posBuffer()[1]);
                }
                result[0] = baseline;
                return true;
            }

            int getClustersLength(SkTextBlob* instance) {
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                size_t count = 0;
                while (iter.next(&run)) {
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    if (!runRecord->isExtended())
                        return 0;
                    count += run.fGlyphCount;
                }
                return count;
            }

            bool getClusters(SkTextBlob* instance, int* clusters) { // implementation was taken from skoala
                SkTextBlob::Iter iter(*instance);
                SkTextBlob::Iter::Run run;
                size_t stored = 0;
                // uint32_t cluster8 = 0;
                uint32_t runStart16 = 0;

                while (iter.next(&run)) {
                    // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
                    auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
                    if (!runRecord->isExtended()) {
                        return false;
                    }

                    graphics::UtfIndicesConverter conv(runRecord->textBuffer(), runRecord->textSize());
                    uint32_t* clusterBuffer = runRecord->clusterBuffer();
                    for (int i = 0; i < run.fGlyphCount; ++i)
                        clusters[stored + i] = runStart16 + conv.from8To16(clusterBuffer[i]);
                    runStart16 += conv.from8To16(runRecord->textSize());
                    // memcpy(&clusters[stored], runRecord->clusterBuffer(), run.fGlyphCount * sizeof(uint32_t));

                    stored += run.fGlyphCount;
                }
                return true;
            }
        }

        namespace finalizers {
            void deleteString(void* instance) {
                graphics_unregister_ptr<SkString>(reinterpret_cast<SkString*>(instance));
                delete reinterpret_cast<SkString*>(instance);
            }
        }

        UtfIndicesConverter::UtfIndicesConverter(const char* chars8, size_t len8)
            : fStart8(chars8), fPtr8(chars8), fEnd8(chars8 + len8), fPos16(0) {}

        UtfIndicesConverter::UtfIndicesConverter(const SkString& str)
            : graphics::UtfIndicesConverter::UtfIndicesConverter(str.c_str(), str.size())
        {}

        size_t UtfIndicesConverter::from16To8(uint32_t i16) {
            if (i16 >= fPos16) {
                // if new i16 >= last fPos16, continue from where we started
            } else {
                fPtr8 = fStart8;
                fPos16 = 0;
            }

            while (fPtr8 < fEnd8 && fPos16 < i16) {
                SkUnichar u = SkUTF::NextUTF8(&fPtr8, fEnd8);
                fPos16 += (uint32_t) SkUTF::ToUTF16(u);
            }

            return fPtr8 - fStart8;
        }

        uint32_t UtfIndicesConverter::from8To16(size_t i8) {
            if (i8 >= (size_t) (fPtr8 - fStart8)) {
                // if new i8 >= last fPtr8, continue from where we started
            } else {
                fPtr8 = fStart8;
                fPos16 = 0;
            }

            while (fPtr8 < fEnd8 && (size_t) (fPtr8 - fStart8) < i8) {
                SkUnichar u = SkUTF::NextUTF8(&fPtr8, fEnd8);
                fPos16 += (uint32_t) SkUTF::ToUTF16(u);
            }

            return fPos16;
        }
}  // namespace graphics

// Callback support

#ifdef __EMSCRIPTEN__

void disposeCallback(KNativePointer cb) {
    EM_ASM({ releaseCallback($0) }, cb);
}

KBoolean callBooleanCallback(KNativePointer cb) {
    int value = EM_ASM_INT({
        return callCallback($0) ? 1 : 0;
    }, cb);
    return static_cast<KBoolean>(value);
}

KInt callIntCallback(KNativePointer cb) {
    int value = EM_ASM_INT({
        return callCallback($0);
    }, cb);
    return static_cast<KInt>(value);
}

KNativePointer callNativePointerCallback(KNativePointer cb) {
    int value = EM_ASM_INT({
        return callCallback($0);
    }, cb);
    return reinterpret_cast<KNativePointer>(value);
}

void callVoidCallback(KNativePointer cb) {
    EM_ASM({
        callCallback($0);
    }, cb);
}

#else // __EMSCRIPTEN__

thread_local InteropVMContext RedrawerPeerBase::vmContext = nullptr;

static GraphicsDisposeCallback disposeCallbackImpl = nullptr;
static GraphicsCallBooleanCallback callBooleanCallbackImpl = nullptr;
static GraphicsCallVoidCallback callVoidCallbackImpl = nullptr;
static GraphicsCallIntCallback callIntCallbackImpl = nullptr;
static GraphicsCallNativePointerCallback callNativePointerCallbackImpl = nullptr;

void initCallbacks(GraphicsCallBooleanCallback callBoolean, GraphicsCallIntCallback callInt, GraphicsCallNativePointerCallback callNativePointer, GraphicsCallVoidCallback callVoid, GraphicsDisposeCallback dispose) {
    callBooleanCallbackImpl = callBoolean;
    callIntCallbackImpl = callInt;
    callNativePointerCallbackImpl = callNativePointer;
    callVoidCallbackImpl = callVoid;
    disposeCallbackImpl = dispose;
}

void impl_initCallbacks(KNativePointer callBoolean, KNativePointer callInt, KNativePointer callNativePointer, KNativePointer callVoid, KNativePointer dispose) {
    callBooleanCallbackImpl = reinterpret_cast<GraphicsCallBooleanCallback>(callBoolean);
    callIntCallbackImpl = reinterpret_cast<GraphicsCallIntCallback>(callInt);
    callNativePointerCallbackImpl = reinterpret_cast<GraphicsCallNativePointerCallback>(callNativePointer);
    callVoidCallbackImpl = reinterpret_cast<GraphicsCallVoidCallback>(callVoid);
    disposeCallbackImpl = reinterpret_cast<GraphicsDisposeCallback>(dispose);
}
KOALA_INTEROP_V5(initCallbacks, KNativePointer, KNativePointer, KNativePointer, KNativePointer, KNativePointer)

void disposeCallback(KNativePointer cb) {
    disposeCallbackImpl(cb);
}

KBoolean callBooleanCallback(KNativePointer cb) {
    return callBooleanCallbackImpl(cb);
}

KInt callIntCallback(KNativePointer cb) {
    return callIntCallbackImpl(cb);
}

KNativePointer callNativePointerCallback(KNativePointer cb) {
    return callNativePointerCallbackImpl(cb);
}

void callVoidCallback(KNativePointer cb) {
    return callVoidCallbackImpl(cb);
}

#endif // __EMSCRIPTEN__

KNativePointer impl_getInteropProfile() {
#if KOALA_INTEROP_PROFILER
    return graphics_register_ptr(new SkString(InteropProfiler::instance()->report()));
#else
    return nullptr;
#endif
}
KOALA_INTEROP_0(getInteropProfile, KNativePointer)

void impl_resetInteropProfile() {
#if KOALA_INTEROP_PROFILER
    InteropProfiler::instance()->reset();
#endif
}
KOALA_INTEROP_V0(resetInteropProfile)


