/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not this file except in compliance with the License.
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

#ifndef ARKTSX_VIDEO_YUV_TO_RGBA_H
#define ARKTSX_VIDEO_YUV_TO_RGBA_H

// YUV planar → RGBA_8888 conversion shared by the decoder backends
// (Video Stage 1). Header-only, no third-party code — libyuv is BSD-licensed
// and therefore excluded from this module.
//
// Output layout matches Skia's kRGBA_8888_SkColorType / GL_RGBA +
// GL_UNSIGNED_BYTE: bytes in memory are R, G, B, A.
//
// Precision notes (deliberate, deterministic — decode goldens depend on it):
//   * 10/12-bit samples are normalized with >> (bitdepth - 8).
//   * Chroma for 4:2:0 uses the (x>>1, y>>1) nearest position; 4:2:2 uses
//     (x>>1, y); 4:4:4 is 1:1.
//   * Integer fixed-point coefficients (classic libyuv/fourcc.org forms),
//     round-to-nearest via +128 >> 8, clamped to [0, 255].
//
// The pixel loops are structured for auto-vectorization (no third-party
// SIMD): plane rows and the output carry __restrict so the compiler can
// prove non-aliasing, the bit-depth / mono / range variants are hoisted out
// of the loop into per-row template instantiations, and each pixel is
// emitted as a single uint32 store.

#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
#error "yuv-to-rgba assembles RGBA pixels as uint32; requires a little-endian target"
#endif

#include <cstdint>
#include <cstring>
#include <string>

namespace video {

enum class YuvLayout : int32_t { MONO_400 = 0, YUV_420 = 1, YUV_422 = 2, YUV_444 = 3 };

enum class YuvMatrix : int32_t { BT_601 = 0, BT_709 = 1 };

struct YuvFrameView {
    const uint8_t* plane[3] = {nullptr, nullptr, nullptr};
    int stride[3] = {0, 0, 0}; // bytes per row (planes are 2 bytes/px when bitdepth > 8)
    int width = 0;             // displayed luma width
    int height = 0;            // displayed luma height
    int bitdepth = 8;          // 8, 10 or 12
    YuvLayout layout = YuvLayout::YUV_420;
    YuvMatrix matrix = YuvMatrix::BT_601;
    bool fullRange = false;
};

namespace yuv_detail {

// Per-matrix integer coefficients, all scaled so that (coeff * value + 128) >> 8
// is the rounded product. Values from the standard BT.601/BT.709 conversion
// tables (see fourcc.org / libyuv).
struct MatrixCoeffs {
    int32_t yScale; // applied to (Y - yOffset)
    int32_t vr, ug, vg, ub; // limited range
    int32_t fvr, fug, fvg, fub; // full range (applied to (C - 128))
    int32_t yOffset;
};

constexpr MatrixCoeffs kMatrix601 = {
    298, 409, -100, -208, 516,
    359, -88, -183, 453,
    16,
};

constexpr MatrixCoeffs kMatrix709 = {
    298, 459, -55, -136, 541,
    403, -120, -48, 475,
    16,
};

inline int32_t clamp8(int32_t v) {
    return v < 0 ? 0 : (v > 255 ? 255 : v);
}

inline uint8_t rgbWord(int32_t scaled) {
    // (value + 128) >> 8 with value already including the +128 rounding bias.
    return static_cast<uint8_t>(clamp8(scaled >> 8));
}

// One RGBA pixel in memory order R, G, B, A (little-endian uint32 assembly).
inline uint32_t rgbaPixel(int32_t r, int32_t g, int32_t b) {
    return static_cast<uint32_t>(rgbWord(r)) |
        (static_cast<uint32_t>(rgbWord(g)) << 8) |
        (static_cast<uint32_t>(rgbWord(b)) << 16) |
        0xFF000000u;
}

// One color pixel; kFull selects the full-range coefficient set. Expressions
// are exactly the scalar forms this converter has always used — the decode
// goldens pin their bit-exact output.
template <bool kFull>
inline uint32_t colorPixel(int32_t yv, int32_t u, int32_t v, const MatrixCoeffs& m, int32_t yOffset) {
    if (kFull) {
        // Y is already [0, 255]; chroma terms use the full-range set.
        // yScale is 298 with a /256 bias for limited range; for full
        // range the luma pass-through is exactly Y (scale 256/256).
        return rgbaPixel(yv * 256 + m.fvr * v + 128,
                         yv * 256 + m.fug * u + m.fvg * v + 128,
                         yv * 256 + m.fub * u + 128);
    }
    const int32_t c = (yv - yOffset) * m.yScale;
    return rgbaPixel(c + m.vr * v + 128,
                     c + m.ug * u + m.vg * v + 128,
                     c + m.ub * u + 128);
}

// One row of a monochrome frame. Limited-range gray still needs the luma scale.
template <bool kHighBitdepth>
inline void monoRow(const uint8_t* __restrict rowBytes, uint32_t* __restrict out, int width, int shift,
                    int32_t yOffset, int32_t yScale) {
    if (kHighBitdepth) {
        const uint16_t* __restrict row = reinterpret_cast<const uint16_t*>(rowBytes);
        for (int x = 0; x < width; x++) {
            const int32_t c = (static_cast<int32_t>(row[x] >> shift) - yOffset) * yScale;
            out[x] = rgbaPixel(c + 128, c + 128, c + 128);
        }
    } else {
        const uint8_t* __restrict row = rowBytes;
        for (int x = 0; x < width; x++) {
            const int32_t c = (static_cast<int32_t>(row[x]) - yOffset) * yScale;
            out[x] = rgbaPixel(c + 128, c + 128, c + 128);
        }
    }
}

// One row of a color frame; chroma rows are pre-selected by the caller for
// this row's cy. hs is the horizontal subsampling shift (1 for 4:2:0/4:2:2,
// 0 for 4:4:4) — a uniform row property, not a per-pixel branch.
template <bool kFull, bool kHighBitdepth>
inline void colorRow(const uint8_t* __restrict yRowBytes, const uint8_t* __restrict uRowBytes,
                     const uint8_t* __restrict vRowBytes, uint32_t* __restrict out, int width, int hs,
                     int shift, const MatrixCoeffs& m, int32_t yOffset) {
    if (kHighBitdepth) {
        const uint16_t* __restrict yRow = reinterpret_cast<const uint16_t*>(yRowBytes);
        const uint16_t* __restrict uRow = reinterpret_cast<const uint16_t*>(uRowBytes);
        const uint16_t* __restrict vRow = reinterpret_cast<const uint16_t*>(vRowBytes);
        if (hs == 1) {
            for (int x = 0; x < width; x++) {
                out[x] = colorPixel<kFull>(static_cast<int32_t>(yRow[x] >> shift),
                                           static_cast<int32_t>(uRow[x >> 1] >> shift) - 128,
                                           static_cast<int32_t>(vRow[x >> 1] >> shift) - 128,
                                           m, yOffset);
            }
        } else {
            for (int x = 0; x < width; x++) {
                out[x] = colorPixel<kFull>(static_cast<int32_t>(yRow[x] >> shift),
                                           static_cast<int32_t>(uRow[x] >> shift) - 128,
                                           static_cast<int32_t>(vRow[x] >> shift) - 128,
                                           m, yOffset);
            }
        }
    } else {
        const uint8_t* __restrict yRow = yRowBytes;
        const uint8_t* __restrict uRow = uRowBytes;
        const uint8_t* __restrict vRow = vRowBytes;
        if (hs == 1) {
            for (int x = 0; x < width; x++) {
                out[x] = colorPixel<kFull>(static_cast<int32_t>(yRow[x]),
                                           static_cast<int32_t>(uRow[x >> 1]) - 128,
                                           static_cast<int32_t>(vRow[x >> 1]) - 128,
                                           m, yOffset);
            }
        } else {
            for (int x = 0; x < width; x++) {
                out[x] = colorPixel<kFull>(static_cast<int32_t>(yRow[x]),
                                           static_cast<int32_t>(uRow[x]) - 128,
                                           static_cast<int32_t>(vRow[x]) - 128,
                                           m, yOffset);
            }
        }
    }
}

} // namespace yuv_detail

// Convert `frame` into `rgba` (width * height * 4 bytes, R,G,B,A memory order).
// Returns false and sets *err when the view or capacity is invalid.
inline bool yuvToRgba(const YuvFrameView& frame, uint8_t* rgba, size_t capacity, std::string* err) {
    if (rgba == nullptr) {
        if (err) *err = "yuvToRgba: null output";
        return false;
    }
    if (frame.width <= 0 || frame.height <= 0) {
        if (err) *err = "yuvToRgba: bad dimensions";
        return false;
    }
    const size_t needed = static_cast<size_t>(frame.width) * static_cast<size_t>(frame.height) * 4;
    if (capacity < needed) {
        if (err) *err = "yuvToRgba: BUFFER_TOO_SMALL: need " + std::to_string(needed) +
                            " bytes, capacity " + std::to_string(capacity);
        return false;
    }
    if (frame.plane[0] == nullptr) {
        if (err) *err = "yuvToRgba: null luma plane";
        return false;
    }
    const bool mono = frame.layout == YuvLayout::MONO_400;
    if (!mono && (frame.plane[1] == nullptr || frame.plane[2] == nullptr)) {
        if (err) *err = "yuvToRgba: null chroma plane";
        return false;
    }
    if (frame.bitdepth != 8 && frame.bitdepth != 10 && frame.bitdepth != 12) {
        if (err) *err = "yuvToRgba: unsupported bitdepth " + std::to_string(frame.bitdepth);
        return false;
    }

    const yuv_detail::MatrixCoeffs& m =
        frame.matrix == YuvMatrix::BT_709 ? yuv_detail::kMatrix709 : yuv_detail::kMatrix601;
    const int32_t yOffset = frame.fullRange ? 0 : m.yOffset;

    // High bitdepth planes are arrays of little-endian uint16 samples;
    // `shift` normalizes them to 8-bit.
    const int shift = frame.bitdepth - 8;
    const bool highBitdepth = shift > 0;

    // Chroma position for a given luma pixel.
    const int hs = frame.layout == YuvLayout::YUV_444 ? 0 : 1; // horizontal subsampling
    const int vs = frame.layout == YuvLayout::YUV_420 ? 1 : 0; // vertical subsampling

    uint32_t* __restrict outBase = reinterpret_cast<uint32_t* __restrict>(rgba);
    for (int y = 0; y < frame.height; y++) {
        const int cy = y >> vs;
        const uint8_t* __restrict yRowBytes = frame.plane[0] + static_cast<size_t>(y) * frame.stride[0];
        uint32_t* __restrict outRow = outBase + static_cast<size_t>(y) * frame.width;
        if (mono) {
            if (highBitdepth) {
                yuv_detail::monoRow<true>(yRowBytes, outRow, frame.width, shift, yOffset, m.yScale);
            } else {
                yuv_detail::monoRow<false>(yRowBytes, outRow, frame.width, shift, yOffset, m.yScale);
            }
            continue;
        }
        const uint8_t* __restrict uRowBytes = frame.plane[1] + static_cast<size_t>(cy) * frame.stride[1];
        const uint8_t* __restrict vRowBytes = frame.plane[2] + static_cast<size_t>(cy) * frame.stride[2];
        if (frame.fullRange) {
            if (highBitdepth) {
                yuv_detail::colorRow<true, true>(yRowBytes, uRowBytes, vRowBytes, outRow, frame.width, hs, shift, m, yOffset);
            } else {
                yuv_detail::colorRow<true, false>(yRowBytes, uRowBytes, vRowBytes, outRow, frame.width, hs, shift, m, yOffset);
            }
        } else {
            if (highBitdepth) {
                yuv_detail::colorRow<false, true>(yRowBytes, uRowBytes, vRowBytes, outRow, frame.width, hs, shift, m, yOffset);
            } else {
                yuv_detail::colorRow<false, false>(yRowBytes, uRowBytes, vRowBytes, outRow, frame.width, hs, shift, m, yOffset);
            }
        }
    }
    return true;
}

} // namespace video

#endif // ARKTSX_VIDEO_YUV_TO_RGBA_H
