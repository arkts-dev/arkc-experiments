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

#include "SkImageInfo.h"

#include "common-interop.h"

KBoolean impl_Extension_ColorType_IsAlwaysOpaque(KInt value) {
    return SkColorTypeIsAlwaysOpaque(static_cast<SkColorType>(value));
}
KOALA_INTEROP_DIRECT_1(Extension_ColorType_IsAlwaysOpaque, KBoolean, KInt)

KInt impl_Extension_ColorType_GetN32() {
    return SkColorType::kN32_SkColorType;
}
KOALA_INTEROP_DIRECT_0(Extension_ColorType_GetN32, KInt)

void impl_Extension_RgbaToBinaryGrid(
    KNativePointer rgbaData, KInt width, KInt height,
    KNativePointer outGrid, KInt gridWidth, KInt gridHeight, KInt threshold)
{
    if (!rgbaData || !outGrid || width <= 0 || height <= 0 || gridWidth <= 0 || gridHeight <= 0) return;
    const uint8_t* rgba = reinterpret_cast<const uint8_t*>(rgbaData);
    uint8_t* grid = reinterpret_cast<uint8_t*>(outGrid);
    for (int gy = 0; gy < gridHeight; gy++) {
        int sy = gy * height / gridHeight;
        if (sy >= height) sy = height - 1;
        for (int gx = 0; gx < gridWidth; gx++) {
            int sx = gx * width / gridWidth;
            if (sx >= width) sx = width - 1;
            const uint8_t* px = rgba + (sy * width + sx) * 4;
            int gray = (px[0] * 77 + px[1] * 150 + px[2] * 29) >> 8;
            grid[gy * gridWidth + gx] = gray < threshold ? 1 : 0;
        }
    }
}
KOALA_INTEROP_DIRECT_V7(Extension_RgbaToBinaryGrid, KNativePointer, KInt, KInt, KNativePointer, KInt, KInt, KInt)

// Downsample factor for QR scanning
#define QR_DS 4
// Minimum finder pattern width in modules
#define QR_MIN_FP 3

KBoolean impl_Extension_HasQrPattern(KNativePointer rgbaData, KInt width, KInt height, KInt threshold) {
    if (!rgbaData || width <= 0 || height <= 0) return false;
    const uint8_t* rgba = reinterpret_cast<const uint8_t*>(rgbaData);
    int gw = width / QR_DS;
    int gh = height / QR_DS;
    if (gw < 21 || gh < 21) return false; // QR version 1 is 21x21

    // Build binary grid on heap to avoid stack overflow with large images
    int gridSize = gw * gh;
    if (gridSize > 262144) return false; // cap at 512x512 grid
    std::vector<uint8_t> gridBuf(gridSize);
    uint8_t* grid = gridBuf.data();

    for (int gy = 0; gy < gh; gy++) {
        int sy = gy * QR_DS;
        for (int gx = 0; gx < gw; gx++) {
            int sx = gx * QR_DS;
            const uint8_t* px = rgba + (sy * width + sx) * 4;
            int gray = (px[0] * 77 + px[1] * 150 + px[2] * 29) >> 8;
            grid[gy * gw + gx] = gray < threshold ? 1 : 0;
        }
    }

    // Scan rows for finder pattern: 1:1:3:1:1 dark/light ratio
    // A finder pattern is D(1) L(1) D(3) L(1) D(1)
    int finderHits = 0;
    for (int y = 0; y < gh; y++) {
        const uint8_t* row = grid + y * gw;
        int x = 0;
        while (x < gw) {
            // Skip light modules
            if (row[x] == 0) { x++; continue; }
            // Start of dark run
            int d1 = 0;
            while (x < gw && row[x] == 1) { d1++; x++; }
            // Light run
            int l1 = 0;
            while (x < gw && row[x] == 0) { l1++; x++; }
            // Dark run (should be ~3x first)
            int d2 = 0;
            while (x < gw && row[x] == 1) { d2++; x++; }
            // Light run
            int l2 = 0;
            while (x < gw && row[x] == 0) { l2++; x++; }
            // Final dark run
            int d3 = 0;
            while (x < gw && row[x] == 1) { d3++; x++; }

            // Check 1:1:3:1:1 ratio with tolerance (allow 50% variance)
            if (d1 >= QR_MIN_FP && d2 >= QR_MIN_FP && d3 >= QR_MIN_FP &&
                l1 >= QR_MIN_FP / 2 && l2 >= QR_MIN_FP / 2) {
                int unit = (d1 + l1 + d2 + l2 + d3) / 7;
                if (unit >= 1) {
                    float ratio1 = (float)d1 / unit;
                    float ratio2 = (float)l1 / unit;
                    float ratio3 = (float)d2 / unit;
                    float ratio4 = (float)l2 / unit;
                    float ratio5 = (float)d3 / unit;
                    // Expected: 1, 1, 3, 1, 1 with 50% tolerance
                    if (ratio1 >= 0.5f && ratio1 <= 1.5f &&
                        ratio2 >= 0.5f && ratio2 <= 1.5f &&
                        ratio3 >= 2.0f && ratio3 <= 4.5f &&
                        ratio4 >= 0.5f && ratio4 <= 1.5f &&
                        ratio5 >= 0.5f && ratio5 <= 1.5f) {
                        finderHits++;
                        if (finderHits >= 2) return true; // At least 2 finder pattern hits
                    }
                }
            }
        }
    }

    // Also scan columns for additional confidence
    for (int x = 0; x < gw; x++) {
        int y = 0;
        while (y < gh) {
            if (grid[y * gw + x] == 0) { y++; continue; }
            int d1 = 0;
            while (y < gh && grid[y * gw + x] == 1) { d1++; y++; }
            int l1 = 0;
            while (y < gh && grid[y * gw + x] == 0) { l1++; y++; }
            int d2 = 0;
            while (y < gh && grid[y * gw + x] == 1) { d2++; y++; }
            int l2 = 0;
            while (y < gh && grid[y * gw + x] == 0) { l2++; y++; }
            int d3 = 0;
            while (y < gh && grid[y * gw + x] == 1) { d3++; y++; }

            if (d1 >= QR_MIN_FP && d2 >= QR_MIN_FP && d3 >= QR_MIN_FP &&
                l1 >= QR_MIN_FP / 2 && l2 >= QR_MIN_FP / 2) {
                int unit = (d1 + l1 + d2 + l2 + d3) / 7;
                if (unit >= 1) {
                    float ratio1 = (float)d1 / unit;
                    float ratio2 = (float)l1 / unit;
                    float ratio3 = (float)d2 / unit;
                    float ratio4 = (float)l2 / unit;
                    float ratio5 = (float)d3 / unit;
                    if (ratio1 >= 0.5f && ratio1 <= 1.5f &&
                        ratio2 >= 0.5f && ratio2 <= 1.5f &&
                        ratio3 >= 2.0f && ratio3 <= 4.5f &&
                        ratio4 >= 0.5f && ratio4 <= 1.5f &&
                        ratio5 >= 0.5f && ratio5 <= 1.5f) {
                        return true;
                    }
                }
            }
        }
    }

    return false;
}
KOALA_INTEROP_DIRECT_4(Extension_HasQrPattern, KBoolean, KNativePointer, KInt, KInt, KInt)
