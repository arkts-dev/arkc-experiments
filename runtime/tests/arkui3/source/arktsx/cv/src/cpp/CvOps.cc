/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "cv-interop.h"
#include <algorithm>
#include <climits>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <new>
#include <stdexcept>
#include <vector>

// RGBA -> 8-bit grayscale. Same luminance weights as graphics.Extension.rgbaToBinaryGrid.
void impl_CvOps_Grayscale(KNativePointer rgbaData, KInt width, KInt height, KNativePointer outGray) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(rgbaData);
    uint8_t* dst = reinterpret_cast<uint8_t*>(outGray);
    if (!src || !dst || width <= 0 || height <= 0) return;
    const size_t pixelCount = static_cast<size_t>(width) * static_cast<size_t>(height);
    for (size_t i = 0; i < pixelCount; i++) {
        const int r = src[i * 4 + 0];
        const int g = src[i * 4 + 1];
        const int b = src[i * 4 + 2];
        dst[i] = static_cast<uint8_t>((r * 77 + g * 150 + b * 29) >> 8);
    }
}
KOALA_INTEROP_DIRECT_V4(CvOps_Grayscale, KNativePointer, KInt, KInt, KNativePointer)

// Nearest-neighbor RGBA resize.
void impl_CvOps_ResizeRgba(KNativePointer srcData, KInt srcWidth, KInt srcHeight,
                           KNativePointer dstData, KInt dstWidth, KInt dstHeight) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(srcData);
    uint8_t* dst = reinterpret_cast<uint8_t*>(dstData);
    if (!src || !dst || srcWidth <= 0 || srcHeight <= 0 || dstWidth <= 0 || dstHeight <= 0) return;
    for (int dy = 0; dy < dstHeight; dy++) {
        const int sy = dy * srcHeight / dstHeight;
        for (int dx = 0; dx < dstWidth; dx++) {
            const int sx = dx * srcWidth / dstWidth;
            const int soff = (sy * srcWidth + sx) * 4;
            const int doff = (dy * dstWidth + dx) * 4;
            dst[doff + 0] = src[soff + 0];
            dst[doff + 1] = src[soff + 1];
            dst[doff + 2] = src[soff + 2];
            dst[doff + 3] = src[soff + 3];
        }
    }
}
KOALA_INTEROP_DIRECT_V6(CvOps_ResizeRgba, KNativePointer, KInt, KInt, KNativePointer, KInt, KInt)

// RGBA -> planar RGB float32 in [-1,1] (MobileNet preprocess_input). Three
// full planes: R, then G, then B. Avoids 3 × width × height native interop
// round-trips from ArkTS writeFloat32 calls.
void impl_CvOps_RgbaToPlanarFloat(KNativePointer rgbaData, KInt width, KInt height, KNativePointer dstData) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(rgbaData);
    float* dst = reinterpret_cast<float*>(dstData);
    if (!src || !dst || width <= 0 || height <= 0) return;
    const size_t plane = static_cast<size_t>(width) * static_cast<size_t>(height);
    for (size_t i = 0; i < plane; i++) {
        dst[i]             = (static_cast<float>(src[i * 4 + 0]) / 127.5f) - 1.0f;
        dst[plane + i]     = (static_cast<float>(src[i * 4 + 1]) / 127.5f) - 1.0f;
        dst[2 * plane + i] = (static_cast<float>(src[i * 4 + 2]) / 127.5f) - 1.0f;
    }
}
KOALA_INTEROP_DIRECT_V4(CvOps_RgbaToPlanarFloat, KNativePointer, KInt, KInt, KNativePointer)

// Crop a sub-rectangle of an RGBA image. dstData pre-allocated width*height*4 bytes.
void impl_CvOps_CropRgba(KNativePointer srcData, KInt srcWidth, KInt srcHeight, KInt x, KInt y,
                         KInt width, KInt height, KNativePointer dstData) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(srcData);
    uint8_t* dst = reinterpret_cast<uint8_t*>(dstData);
    if (!src || !dst || srcWidth <= 0 || srcHeight <= 0 || width <= 0 || height <= 0) return;
    if (x < 0 || y < 0 || width > srcWidth - x || height > srcHeight - y) return;
    const int rowBytes = width * 4;
    for (int row = 0; row < height; row++) {
        const uint8_t* s = src + ((y + row) * srcWidth + x) * 4;
        memcpy(dst + row * rowBytes, s, rowBytes);
    }
}
KOALA_INTEROP_DIRECT_V8(CvOps_CropRgba, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KNativePointer)

// Find the pupil within a square eye crop: two passes over the region — first
// the minimum luminance (sum of RGB), then the centroid of all pixels within a
// small margin of that minimum. The pupil is the only large dark region, so the
// centroid lands on it and rejects single-pixel noise (eyelashes, reflections).
void impl_CvOps_FindPupil(KNativePointer rgbaData, KInt width, KInt height,
                          KInt eyeX, KInt eyeY, KInt radius, KNativePointer outPupil) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(rgbaData);
    float* out = reinterpret_cast<float*>(outPupil);
    if (!src || !out || width <= 0 || height <= 0 || radius <= 0) return;

    const int cx = static_cast<int>(eyeX);
    const int cy = static_cast<int>(eyeY);
    const int x0 = std::max(0, cx - static_cast<int>(radius));
    const int y0 = std::max(0, cy - static_cast<int>(radius));
    const int x1 = std::min(static_cast<int>(width), cx + static_cast<int>(radius));
    const int y1 = std::min(static_cast<int>(height), cy + static_cast<int>(radius));

    int minLum = 765;
    for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
            const uint8_t* p = src + (y * static_cast<int>(width) + x) * 4;
            const int lum = static_cast<int>(p[0]) + static_cast<int>(p[1]) + static_cast<int>(p[2]);
            if (lum < minLum) minLum = lum;
        }
    }

    const int threshold = minLum + 60;
    double sx = 0.0;
    double sy = 0.0;
    int count = 0;
    for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
            const uint8_t* p = src + (y * static_cast<int>(width) + x) * 4;
            const int lum = static_cast<int>(p[0]) + static_cast<int>(p[1]) + static_cast<int>(p[2]);
            if (lum <= threshold) {
                sx += static_cast<double>(x);
                sy += static_cast<double>(y);
                count++;
            }
        }
    }

    if (count > 0) {
        out[0] = static_cast<float>(sx / static_cast<double>(count));
        out[1] = static_cast<float>(sy / static_cast<double>(count));
    } else {
        out[0] = static_cast<float>(cx);
        out[1] = static_cast<float>(cy);
    }
}
KOALA_INTEROP_DIRECT_V7(CvOps_FindPupil, KNativePointer, KInt, KInt, KInt, KInt, KInt, KNativePointer)

// Otsu threshold over 8-bit grayscale: compute the threshold maximizing
// between-class variance and write a binary mask (1 = foreground/minority
// class). Returns the threshold.
KInt impl_CvOps_OtsuThreshold(KNativePointer grayData, KInt width, KInt height, KNativePointer outMask, KFloat bias) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(grayData);
    uint8_t* mask = reinterpret_cast<uint8_t*>(outMask);
    if (!src || !mask || width <= 0 || height <= 0) return 0;
    const size_t pixelCount = static_cast<size_t>(width) * static_cast<size_t>(height);

    int histogram[256] = {0};
    for (size_t i = 0; i < pixelCount; i++) histogram[src[i]]++;

    long long sum = 0;
    for (int i = 0; i < 256; i++) sum += static_cast<long long>(i) * histogram[i];
    long long sumB = 0;
    long long weightB = 0;
    int threshold = 0;
    long long darkCount = 0;
    double bestBetween = -1.0;
    for (int t = 0; t < 256; t++) {
        weightB += histogram[t];
        if (weightB == 0) continue;
        const long long weightF = static_cast<long long>(pixelCount) - weightB;
        if (weightF == 0) break;
        sumB += static_cast<long long>(t) * histogram[t];
        const double meanB = static_cast<double>(sumB) / weightB;
        const double meanF = static_cast<double>(sum - sumB) / weightF;
        const double between = static_cast<double>(weightB) * weightF * (meanB - meanF) * (meanB - meanF);
        if (between >= bestBetween) {
            bestBetween = between;
            threshold = t;
            // Pixels strictly below t = weight at or below t minus histogram[t] itself.
            darkCount = weightB - histogram[t];
        }
    }

    const bool darkIsForeground = darkCount * 2 < static_cast<long long>(pixelCount);
    // Bias widens the foreground band so lighter cell rims are captured, not
    // just the dark nuclei/centers: >1 raises the dark-foreground threshold,
    // <1 lowers the bright-foreground threshold; 1.0 is plain Otsu.
    // Non-finite bias falls back to plain Otsu.
    const double biasFactor = (bias > 0.0 && std::isfinite(bias)) ? static_cast<double>(bias) : 1.0;
    // Clamp in double before the int conversion: threshold * biasFactor can
    // exceed the int range for a large bias, and converting an out-of-range
    // double to int is undefined behavior.
    const int darkThreshold = static_cast<int>(std::min(threshold * biasFactor, 255.0));
    const int brightThreshold = static_cast<int>(std::max(std::min(threshold / biasFactor, 255.0), 0.0));
    for (size_t i = 0; i < pixelCount; i++) {
        const bool isForeground = darkIsForeground ? (src[i] < darkThreshold) : (src[i] > brightThreshold);
        mask[i] = isForeground ? 1 : 0;
    }
    return threshold;
}
KOALA_INTEROP_DIRECT_5(CvOps_OtsuThreshold, KInt, KNativePointer, KInt, KInt, KNativePointer, KFloat)

// Darkness projection profiles over 8-bit grayscale. Writes height row sums and
// width column sums (int32). Darkness = 255 - gray, so dark grid lines form
// strong isolated peaks.
void impl_CvOps_ProjectProfiles(KNativePointer grayData, KInt width, KInt height,
                                KNativePointer outRowSums, KNativePointer outColSums) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(grayData);
    int32_t* rowSums = reinterpret_cast<int32_t*>(outRowSums);
    int32_t* colSums = reinterpret_cast<int32_t*>(outColSums);
    if (!src || !rowSums || !colSums || width <= 0 || height <= 0) return;
    // Both outputs receive direct int32 writes; reject misaligned buffers.
    if (reinterpret_cast<uintptr_t>(rowSums) & 3) return;
    if (reinterpret_cast<uintptr_t>(colSums) & 3) return;
    for (int x = 0; x < width; x++) colSums[x] = 0;
    // Sums saturate at INT32_MAX: row sums accumulate in int64 and clamp on
    // write; column sums (darkness <= 255) clamp on add.
    for (int y = 0; y < height; y++) {
        const uint8_t* row = src + static_cast<size_t>(y) * width;
        long long rowSum = 0;
        for (int x = 0; x < width; x++) {
            const int darkness = 255 - static_cast<int>(row[x]);
            rowSum += darkness;
            colSums[x] = colSums[x] > INT32_MAX - darkness ? INT32_MAX : colSums[x] + darkness;
        }
        rowSums[y] = rowSum > INT32_MAX ? INT32_MAX : static_cast<int32_t>(rowSum);
    }
}
KOALA_INTEROP_DIRECT_V5(CvOps_ProjectProfiles, KNativePointer, KInt, KInt, KNativePointer, KNativePointer)

// Longest contiguous foreground run per column and per row over a binary mask
// (1 = foreground). Grid lines are long runs; cells are short runs. Computed
// in a single row-major sweep — sequential mask reads with per-column
// vertical-run state — instead of a stride-w column pass that would defeat
// cache and TLB prefetching at camera-frame widths.
void impl_CvOps_LongestRunProfile(KNativePointer maskData, KInt width, KInt height,
                                  KNativePointer outColRuns, KNativePointer outRowRuns) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(maskData);
    int32_t* colRuns = reinterpret_cast<int32_t*>(outColRuns);
    int32_t* rowRuns = reinterpret_cast<int32_t*>(outRowRuns);
    if (!src || !colRuns || !rowRuns || width <= 0 || height <= 0) return;
    // Both outputs receive direct int32 writes; reject misaligned buffers.
    if (reinterpret_cast<uintptr_t>(colRuns) & 3) return;
    if (reinterpret_cast<uintptr_t>(rowRuns) & 3) return;
    // Per-column state: current vertical run ending at this row, and the best
    // vertical run seen. Plain scope-local buffers — no cross-call retention.
    // Width-scaled (8 bytes per column), tiny next to the frame itself; on
    // allocation failure the outputs are zeroed rather than letting the
    // exception cross the interop boundary.
    std::vector<int> run;
    std::vector<int> best;
    try {
        run = std::vector<int>(static_cast<size_t>(width), 0);
        best = std::vector<int>(static_cast<size_t>(width), 0);
    } catch (const std::bad_alloc&) {
        memset(reinterpret_cast<void*>(colRuns), 0, static_cast<size_t>(width) * sizeof(int32_t));
        memset(reinterpret_cast<void*>(rowRuns), 0, static_cast<size_t>(height) * sizeof(int32_t));
        return;
    }
    for (int y = 0; y < height; y++) {
        const uint8_t* row = src + static_cast<size_t>(y) * width;
        int rowRun = 0;
        int rowBest = 0;
        for (int x = 0; x < width; x++) {
            if (row[x]) {
                rowRun++;
                if (rowRun > rowBest) rowBest = rowRun;
                run[x]++;
                if (run[x] > best[x]) best[x] = run[x];
            } else {
                rowRun = 0;
                run[x] = 0;
            }
        }
        rowRuns[y] = rowBest;
    }
    for (int x = 0; x < width; x++) {
        colRuns[x] = best[x];
    }
}
KOALA_INTEROP_DIRECT_V5(CvOps_LongestRunProfile, KNativePointer, KInt, KInt, KNativePointer, KNativePointer)

// Remove grid lines (long horizontal/vertical foreground runs) from a binary
// mask so cells intersecting the ruling are separated, not merged into it and
// lost. A pixel is "grid" if it lies in a horizontal or vertical run of length
// >= kernelSize; those pixels are cleared from the output.
//
// Single row-major sweep (the traversal longestRunProfile uses) — a
// stride-width column walk would defeat cache and TLB prefetching at
// camera-frame widths. dst is written during the sweep itself (mask copy);
// each run is cleared retroactively once its length is known, so the only
// stride-width writes land on actual grid lines (a tiny pixel fraction) and
// no frame-sized temporary buffer is needed. Every output byte is written on
// every call.
void impl_CvOps_RemoveGrid(KNativePointer maskData, KInt width, KInt height, KInt kernelSize, KNativePointer outCellsMask) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(maskData);
    uint8_t* dst = reinterpret_cast<uint8_t*>(outCellsMask);
    if (!src || !dst || width <= 0 || height <= 0 || kernelSize <= 0) return;
    const size_t total = static_cast<size_t>(width) * static_cast<size_t>(height);

    // Per-column vertical-run state: current run length and the row it starts
    // at. Width-scaled (8 bytes per column), tiny next to the frame itself; on
    // allocation failure the output is zeroed rather than letting the
    // exception cross the interop boundary.
    std::vector<int> columnRun;
    std::vector<int> columnStart;
    try {
        columnRun = std::vector<int>(static_cast<size_t>(width), 0);
        columnStart = std::vector<int>(static_cast<size_t>(width), 0);
    } catch (const std::bad_alloc&) {
        memset(dst, 0, total);
        return;
    }

    for (int y = 0; y < height; y++) {
        const uint8_t* row = src + static_cast<size_t>(y) * width;
        uint8_t* dstRow = dst + static_cast<size_t>(y) * width;
        int rowRun = 0;
        for (int x = 0; x < width; x++) {
            if (row[x]) {
                if (columnRun[x] == 0) columnStart[x] = y;
                columnRun[x]++;
                rowRun++;
                dstRow[x] = 1;
            } else {
                if (rowRun >= kernelSize) {
                    for (int i = x - rowRun; i < x; i++) dstRow[i] = 0;
                }
                rowRun = 0;
                if (columnRun[x] >= kernelSize) {
                    for (int r = columnStart[x]; r < y; r++) dst[static_cast<size_t>(r) * width + x] = 0;
                }
                columnRun[x] = 0;
            }
        }
        // Row tail: a run reaching the right edge closes here.
        if (rowRun >= kernelSize) {
            for (int i = width - rowRun; i < width; i++) dstRow[i] = 0;
        }
    }
    // Column tails: runs reaching the bottom edge close here.
    for (int x = 0; x < width; x++) {
        if (columnRun[x] >= kernelSize) {
            for (int r = columnStart[x]; r < height; r++) dst[static_cast<size_t>(r) * width + x] = 0;
        }
    }
}
KOALA_INTEROP_DIRECT_V5(CvOps_RemoveGrid, KNativePointer, KInt, KInt, KInt, KNativePointer)

// 1-D sliding percentile filter over a strided array (a row, or a column held
// inside a strip). dst receives the `percentile`-th percentile of each
// (2*radius+1)-centered window, clamped at the edges. A high percentile
// (e.g. 80) captures the bright background even when dense dark cells occupy
// most of the window, whereas the median (50) lands on the cells themselves.
static void slidingPercentile(const uint8_t* src, uint8_t* dst, int count, int radius, int percentile, int stride) {
    int histogram[256] = {0};
    int low = 0, high = -1;
    for (int i = 0; i < count; i++) {
        const int newLow = std::max(0, i - radius);
        const int newHigh = std::min(count - 1, i + radius);
        while (high < newHigh) histogram[src[static_cast<size_t>(++high) * stride]]++;
        while (low > newLow) histogram[src[static_cast<size_t>(--low) * stride]]++;
        while (high > newHigh) histogram[src[static_cast<size_t>(high--) * stride]]--;
        while (low < newLow) histogram[src[static_cast<size_t>(low++) * stride]]--;
        const int target = ((high - low + 1) * percentile + 99) / 100;
        int cumulative = 0, value = 0;
        for (int v = 0; v < 256; v++) {
            cumulative += histogram[v];
            if (cumulative >= target) { value = v; break; }
        }
        dst[static_cast<size_t>(i) * stride] = static_cast<uint8_t>(value);
    }
}

// Flat-field correction: estimate the illumination background with a separable
// sliding percentile filter (80th percentile, window 2*radius+1) and subtract
// it, re-centering on the background's global mean. The high percentile
// ignores dense dark cells, so it captures the illumination gradient
// (vignetting) without darkening the background.
void impl_CvOps_FlatField(KNativePointer grayData, KInt width, KInt height, KInt radius, KNativePointer outCorrected) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(grayData);
    uint8_t* dst = reinterpret_cast<uint8_t*>(outCorrected);
    if (!src || !dst || width <= 0 || height <= 0 || radius <= 0) return;
    const size_t total = static_cast<size_t>(width) * static_cast<size_t>(height);

    // One frame-sized buffer: after the horizontal pass it holds the row
    // percentiles; the vertical pass then rewrites it in place strip by
    // strip, so no second frame-sized allocation is needed. The strip buffers
    // gather columns into cache-friendly contiguous slabs. On allocation
    // failure the output is zeroed rather than letting the exception cross
    // the interop boundary.
    const int maxStripColumns = 64;
    std::vector<uint8_t> background;
    std::vector<uint8_t> strip;
    std::vector<uint8_t> stripOut;
    try {
        background = std::vector<uint8_t>(total);
        strip = std::vector<uint8_t>(static_cast<size_t>(maxStripColumns) * height);
        stripOut = std::vector<uint8_t>(static_cast<size_t>(maxStripColumns) * height);
    } catch (const std::bad_alloc&) {
        memset(dst, 0, total);
        return;
    }

    // Horizontal percentile: each row is contiguous.
    for (int y = 0; y < height; y++) {
        slidingPercentile(src + static_cast<size_t>(y) * width,
                          background.data() + static_cast<size_t>(y) * width,
                          width, radius, 80, 1);
    }
    // Vertical percentile in column strips: the gather/scatter copies are
    // short row-major memcpys, and each strip's columns sit a strip-width
    // stride apart — no stride-width walk over the whole frame.
    for (int x0 = 0; x0 < width; x0 += maxStripColumns) {
        const int stripColumns = std::min(maxStripColumns, width - x0);
        for (int y = 0; y < height; y++) {
            memcpy(strip.data() + static_cast<size_t>(y) * stripColumns,
                   background.data() + static_cast<size_t>(y) * width + x0,
                   static_cast<size_t>(stripColumns));
        }
        for (int x = 0; x < stripColumns; x++) {
            slidingPercentile(strip.data() + x, stripOut.data() + x, height, radius, 80, stripColumns);
        }
        for (int y = 0; y < height; y++) {
            memcpy(background.data() + static_cast<size_t>(y) * width + x0,
                   stripOut.data() + static_cast<size_t>(y) * stripColumns,
                   static_cast<size_t>(stripColumns));
        }
    }

    long long totalSum = 0;
    for (size_t i = 0; i < total; i++) totalSum += background[i];
    const int mean = static_cast<int>(totalSum / static_cast<long long>(total));

    for (size_t i = 0; i < total; i++) {
        int value = static_cast<int>(src[i]) - static_cast<int>(background[i]) + mean;
        if (value < 0) value = 0;
        if (value > 255) value = 255;
        dst[i] = static_cast<uint8_t>(value);
    }
}
KOALA_INTEROP_DIRECT_V5(CvOps_FlatField, KNativePointer, KInt, KInt, KInt, KNativePointer)

// Crop a sub-rectangle of an 8-bit grayscale image. dstData pre-allocated
// width*height bytes.
void impl_CvOps_CropGray(KNativePointer srcData, KInt srcWidth, KInt srcHeight, KInt x, KInt y,
                         KInt width, KInt height, KNativePointer dstData) {
    const uint8_t* src = reinterpret_cast<const uint8_t*>(srcData);
    uint8_t* dst = reinterpret_cast<uint8_t*>(dstData);
    if (!src || !dst || srcWidth <= 0 || srcHeight <= 0 || width <= 0 || height <= 0) return;
    if (x < 0 || y < 0 || width > srcWidth - x || height > srcHeight - y) return;
    for (int row = 0; row < height; row++) {
        memcpy(dst + static_cast<size_t>(row) * width,
               src + (static_cast<size_t>(y + row) * srcWidth + x),
               static_cast<size_t>(width));
    }
}
KOALA_INTEROP_DIRECT_V8(CvOps_CropGray, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KNativePointer)

// Gradient-flow dynamics (Cellpose): Euler-integrate a 2D flow field. flowY /
// flowX are float32 width*height each (background must already be zeroed); pY /
// pX are float32 `count` each holding the seed pixel (y, x) coordinates, updated
// in place (clamped to the frame) after `niter` steps of bilinear interpolation
// of the flow. Returns count, or 0 on invalid input.
KInt impl_CvOps_FollowFlows(KNativePointer flowYData, KNativePointer flowXData, KInt width, KInt height,
                            KNativePointer pYData, KNativePointer pXData, KInt count, KInt niter) {
    const float* flowY = reinterpret_cast<const float*>(flowYData);
    const float* flowX = reinterpret_cast<const float*>(flowXData);
    float* pY = reinterpret_cast<float*>(pYData);
    float* pX = reinterpret_cast<float*>(pXData);
    if (!flowY || !flowX || !pY || !pX || width <= 0 || height <= 0 || count <= 0 || niter <= 0) return 0;

    const float wMax = static_cast<float>(width - 1);
    const float hMax = static_cast<float>(height - 1);
    for (int t = 0; t < niter; t++) {
        for (int i = 0; i < count; i++) {
            const float y = pY[i];
            const float x = pX[i];
            const int yf = static_cast<int>(std::floor(y));
            const int xf = static_cast<int>(std::floor(x));
            const float fy = y - static_cast<float>(yf);
            const float fx = x - static_cast<float>(xf);
            const int yi = yf < 0 ? 0 : (yf >= height ? height - 1 : yf);
            const int xi = xf < 0 ? 0 : (xf >= width ? width - 1 : xf);
            const int yi1 = yi + 1 >= height ? height - 1 : yi + 1;
            const int xi1 = xi + 1 >= width ? width - 1 : xi + 1;
            const float w00 = (1.0f - fy) * (1.0f - fx);
            const float w10 = fy * (1.0f - fx);
            const float w01 = (1.0f - fy) * fx;
            const float w11 = fy * fx;
            const int b00 = yi * width + xi;
            const int b10 = yi1 * width + xi;
            const int b01 = yi * width + xi1;
            const int b11 = yi1 * width + xi1;
            const float dy = flowY[b00] * w00 + flowY[b10] * w10 + flowY[b01] * w01 + flowY[b11] * w11;
            const float dx = flowX[b00] * w00 + flowX[b10] * w10 + flowX[b01] * w01 + flowX[b11] * w11;
            float ny = y + dy;
            float nx = x + dx;
            if (ny < 0.0f) ny = 0.0f;
            if (ny > hMax) ny = hMax;
            if (nx < 0.0f) nx = 0.0f;
            if (nx > wMax) nx = wMax;
            pY[i] = ny;
            pX[i] = nx;
        }
    }
    return count;
}
KOALA_INTEROP_DIRECT_8(CvOps_FollowFlows, KInt, KNativePointer, KNativePointer, KInt, KInt, KNativePointer, KNativePointer, KInt, KInt)

// Cellpose flow-consistency QC (remove_bad_flow_masks / metrics.flow_error):
// for each mask, reconstruct the "center-pointing" flow by diffusing a unit
// source from the mask center over the mask pixels and taking the density
// gradient (unit-normalized), then measure the mean squared difference against
// the network's predicted scaled flow (dP/5). Masks whose mean flow error
// exceeds `threshold` are zeroed in place; labels are left with gaps (the
// downstream min-area filter and centroid pass tolerate non-contiguous labels).
//
// Faithful port of cellpose.dynamics.masks_to_flows_cpu + metrics.flow_error:
//   - center = mask pixel closest to the mask centroid
//   - diffusion over the bounding box padded by one pixel on each side, only the
//     mask pixels are updated (background stays 0 = the sink); niter = 2*(ly+lx)
//   - Jacobi update (all stencil reads from the previous iteration)
//   - gradient = central difference at each mask pixel, unit-normalized per pixel
//   - flow_error[v] = mean over mask pixels of
//       (muY - flowY)^2 + (muX - flowX)^2
//   - remove v if flow_error[v] > threshold (default 0.4)
//
// Cost and calling contract: the Jacobi diffusion is niter × maskPixels per
// mask, which is seconds for large masks — this is a one-shot still-image QC
// pass, not a per-frame op, and it runs synchronously on the calling thread.
KInt impl_CvOps_RemoveBadFlowMasks(KNativePointer maskData, KNativePointer flowYData, KNativePointer flowXData,
                                   KInt width, KInt height, KFloat threshold) {
    int32_t* mask = reinterpret_cast<int32_t*>(maskData);
    const float* flowY = reinterpret_cast<const float*>(flowYData);
    const float* flowX = reinterpret_cast<const float*>(flowXData);
    if (!mask || !flowY || !flowX || width <= 0 || height <= 0) return 0;
    const size_t n = static_cast<size_t>(width) * static_cast<size_t>(height);

    int maxLabel = 0;
    for (size_t i = 0; i < n; i++) {
        if (mask[i] > maxLabel) maxLabel = mask[i];
    }
    if (maxLabel <= 0) return 0;
    // A label map cannot contain a label id greater than its pixel count
    // (every present label owns at least one pixel). Garbage input — e.g. an
    // uninitialized mask buffer — would otherwise size seven maxLabel+1
    // vectors from an untrusted int32: tens of GB at 2^30, which overcommit
    // turns a clean bad_alloc into an OOM kill.
    if (static_cast<long long>(maxLabel) > static_cast<long long>(n)) return 0;

    // Per-mask stats (count, centroid, bounding box) in a single sweep.
    std::vector<int> count;
    std::vector<long long> sumY, sumX;
    std::vector<int> minY, minX, maxY, maxX;
    try {
        count.assign(static_cast<size_t>(maxLabel) + 1, 0);
        sumY.assign(static_cast<size_t>(maxLabel) + 1, 0);
        sumX.assign(static_cast<size_t>(maxLabel) + 1, 0);
        minY.assign(static_cast<size_t>(maxLabel) + 1, INT_MAX);
        minX.assign(static_cast<size_t>(maxLabel) + 1, INT_MAX);
        maxY.assign(static_cast<size_t>(maxLabel) + 1, INT_MIN);
        maxX.assign(static_cast<size_t>(maxLabel) + 1, INT_MIN);
    } catch (const std::bad_alloc&) {
        return 0;
    } catch (const std::length_error&) {
        return 0;
    }
    for (size_t i = 0; i < n; i++) {
        const int v = mask[i];
        if (v <= 0) continue;
        const int y = static_cast<int>(i / static_cast<size_t>(width));
        const int x = static_cast<int>(i % static_cast<size_t>(width));
        count[v]++;
        sumY[v] += y;
        sumX[v] += x;
        if (y < minY[v]) minY[v] = y;
        if (y > maxY[v]) maxY[v] = y;
        if (x < minX[v]) minX[v] = x;
        if (x > maxX[v]) maxX[v] = x;
    }

    std::vector<char> remove;
    std::vector<double> current, next;
    std::vector<int> padOff, origOff;  // per-mask pixel lists, reused
    try {
        remove.assign(static_cast<size_t>(maxLabel) + 1, 0);
    } catch (const std::bad_alloc&) {
        return 0;
    } catch (const std::length_error&) {
        return 0;
    }

    int removed = 0;
    // An allocation failure mid-loop (a huge bounding box under memory
    // pressure) keeps the verdicts already computed and leaves the remaining
    // masks unjudged rather than aborting the process.
    try {
    for (int v = 1; v <= maxLabel; v++) {
        const int pixelCount = count[v];
        if (pixelCount <= 0) continue;

        // Center = mask pixel closest to the centroid (in image coords).
        const double meanY = static_cast<double>(sumY[v]) / static_cast<double>(pixelCount);
        const double meanX = static_cast<double>(sumX[v]) / static_cast<double>(pixelCount);
        int medY = minY[v];
        int medX = minX[v];
        double bestD = -1.0;

        // Padded bounding box dimensions and the pixel list.
        const int ly = maxY[v] - minY[v] + 1 + 2;
        const int lx = maxX[v] - minX[v] + 1 + 2;
        const size_t boxSize = static_cast<size_t>(ly) * static_cast<size_t>(lx);

        padOff.clear();
        origOff.clear();
        padOff.reserve(static_cast<size_t>(pixelCount));
        origOff.reserve(static_cast<size_t>(pixelCount));
        for (int y = minY[v]; y <= maxY[v]; y++) {
            const size_t rowBase = static_cast<size_t>(y) * static_cast<size_t>(width);
            for (int x = minX[v]; x <= maxX[v]; x++) {
                if (mask[rowBase + static_cast<size_t>(x)] != v) continue;
                const int py = y - minY[v] + 1;  // padded, 1..ly-2
                const int px = x - minX[v] + 1;
                padOff.push_back(py * lx + px);
                origOff.push_back(static_cast<int>(rowBase + static_cast<size_t>(x)));
                const double dy = static_cast<double>(y) - meanY;
                const double dx = static_cast<double>(x) - meanX;
                const double d = dy * dy + dx * dx;
                if (bestD < 0.0 || d < bestD) {
                    bestD = d;
                    medY = y;
                    medX = x;
                }
            }
        }

        if (current.size() < boxSize) {
            current.resize(boxSize);
            next.resize(boxSize);
        }
        std::fill(current.begin(), current.begin() + static_cast<std::ptrdiff_t>(boxSize), 0.0);
        std::fill(next.begin(), next.begin() + static_cast<std::ptrdiff_t>(boxSize), 0.0);

        const int centerOff = (medY - minY[v] + 1) * lx + (medX - minX[v] + 1);
        const int niter = 2 * (ly + lx);
        const size_t npix = padOff.size();
        for (int t = 0; t < niter; t++) {
            current[static_cast<size_t>(centerOff)] += 1.0;
            for (size_t p = 0; p < npix; p++) {
                const size_t c = static_cast<size_t>(padOff[p]);
                // Mask pixels are never on the box border (padded 1..ly-2), so
                // the 8 neighbors are always in bounds.
                const double s = current[c] + current[c - 1] + current[c + 1] + current[c - lx] + current[c + lx]
                               + current[c - lx - 1] + current[c - lx + 1] + current[c + lx - 1] + current[c + lx + 1];
                next[c] = s / 9.0;
            }
            current.swap(next);
        }

        // Gradient + unit-normalize + squared error vs the network flow.
        double errSum = 0.0;
        for (size_t p = 0; p < npix; p++) {
            const size_t c = static_cast<size_t>(padOff[p]);
            double dy = current[c + lx] - current[c - lx];
            double dx = current[c + 1] - current[c - 1];
            const double mag = std::sqrt(dy * dy + dx * dx);
            dy /= 1e-60 + mag;
            dx /= 1e-60 + mag;
            const int oi = origOff[p];
            const double eY = dy - static_cast<double>(flowY[oi]);
            const double eX = dx - static_cast<double>(flowX[oi]);
            errSum += eY * eY + eX * eX;
        }
        const double error = errSum / static_cast<double>(pixelCount);
        if (error > static_cast<double>(threshold)) {
            remove[v] = 1;
            removed++;
        }
    }
    } catch (const std::bad_alloc&) {
    } catch (const std::length_error&) {
    }

    // Zero out the bad masks in place.
    for (size_t i = 0; i < n; i++) {
        const int v = mask[i];
        if (v > 0 && v <= maxLabel && remove[static_cast<size_t>(v)]) {
            mask[i] = 0;
        }
    }
    return removed;
}
KOALA_INTEROP_DIRECT_6(CvOps_RemoveBadFlowMasks, KInt, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KFloat)
