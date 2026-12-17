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

// Top-level QR code decoder.
// Takes a boolean[][] grid (dark=true, light=false) and decodes the content.
// WARNING: mutates the input grid (applies XOR mask in-place).

import { MIN_VERSION, MAX_VERSION, Ecc, QR_DEBUG } from "../shared/qrcode-shared"
import { FinderPatternResult } from "../scanner/finder-pattern"
import { decodeFormatInfo, decodeVersionInfo, FormatInfo, decodeFormatInfoCandidates } from "./format-version"
import { buildIsFunctionMap, unmaskGrid } from "./unmask"
import { extractAndCorrect } from "./data-extract"
import { decodeSegments, concatenateSegments, extractBytes } from "./data-decode"
import { QrDecoderResult, DecodedSegment } from "./qrcode-decoder-result"
import { QrDecodeError } from "./qrcode-decoder-error"
import { DirectBuffer } from "arktsx.io"

export class QrDecoder {
    // Decode a QR code from a boolean grid (grid[y][x]=true means dark).
    // WARNING: the input grid is mutated (unmasked in-place).
    public static decode(grid: boolean[][]): QrDecoderResult {
        const size: int = grid.length;
        if (size != grid[0].length)
            throw new QrDecodeError("extract", "Grid must be square, got " + size.toString() + "x" + grid[0].length.toString());

        // Step 1: Determine version from grid size
        let version: int = Math.floor((size - 17) / 4).toInt();
        if (version < MIN_VERSION || version > MAX_VERSION)
            throw new QrDecodeError("extract", "Invalid QR code size: " + size.toString());

        // Step 2: Decode format info
        const isFunction: boolean[][] = buildIsFunctionMap(size, version);

        // Step 3: Verify version info (for version 7+)
        if (version >= 7) {
            const versionInfo: int = decodeVersionInfo(grid);
            if (versionInfo != -1 && versionInfo != version)
                throw new QrDecodeError("version-info", "Version mismatch: grid size says " + version.toString() +
                    ", version info says " + versionInfo.toString());
        }

        // Try to decode format info. If it fails (distance > 3), brute-force all 32 combos.
        let formatInfo: FormatInfo;
        try {
            const patterns: FinderPatternResult[] = [
                new FinderPatternResult(3.0, 3.0, 1.0),
                new FinderPatternResult(size - 4.0, 3.0, 1.0),
                new FinderPatternResult(3.0, size - 4.0, 1.0),
            ];
            formatInfo = decodeFormatInfo(grid, patterns);
        } catch (_e) {
            if (QR_DEBUG) { console.log("[QR-DECODE] format info decode failed, trying all 32 ECL×mask combinations") }
            return QrDecoder.tryAllCombinations(grid, version, Ecc.LOW, -1, isFunction)
        }

        // Step 4: Unmask (mutates grid)
        unmaskGrid(grid, formatInfo.maskPattern, isFunction);

        // Step 5: Extract and error-correct data codewords
        try {
            const extractResult = extractAndCorrect(grid, version, formatInfo.ecl, isFunction);

            // Step 6: Decode data segments
            const segments: DecodedSegment[] = decodeSegments(extractResult.data, version);
            const text: string = concatenateSegments(segments);
            const bytes: DirectBuffer = extractBytes(segments);

            return new QrDecoderResult(
                text,
                bytes,
                version,
                formatInfo.ecl,
                formatInfo.maskPattern,
                segments,
                extractResult.errorsCorrected
            );
        } catch (e) {
            unmaskGrid(grid, formatInfo.maskPattern, isFunction);
            // Try alternate masks with the same format info first
            try {
                return QrDecoder.tryAlternateMasks(grid, version, formatInfo.ecl, formatInfo.maskPattern, isFunction)
            } catch (e2) {
                // Try mirrored orientation
                try {
                    return QrDecoder.tryMirrored(grid, version)
                } catch (e3) {
                    // Last resort: brute-force all 32 ECL×mask combinations
                    return QrDecoder.tryAllCombinations(grid, version, formatInfo.ecl, formatInfo.maskPattern, isFunction)
                }
            }
        }
    }

    // Mirror the grid and retry decode. Does NOT re-enter the mirror fallback
    // to avoid infinite recursion. Restores the grid on failure so fallbacks
    // still see the original orientation.
    private static tryMirrored(grid: boolean[][], version: int): QrDecoderResult {
        const size: int = grid.length;
        // Transpose across diagonal
        for (let y: int = 0; y < size; y++) {
            for (let x: int = y + 1; x < size; x++) {
                if (grid[y][x] !== grid[x][y]) {
                    grid[y][x] = !grid[y][x];
                    grid[x][y] = !grid[x][y];
                }
            }
        }
        const isFunction: boolean[][] = buildIsFunctionMap(size, version);
        const patterns: FinderPatternResult[] = [
            new FinderPatternResult(3.0, 3.0, 1.0),
            new FinderPatternResult(size - 4.0, 3.0, 1.0),
            new FinderPatternResult(3.0, size - 4.0, 1.0),
        ];
        let succeeded: boolean = false;
        try {
            let formatInfo: FormatInfo;
            try {
                formatInfo = decodeFormatInfo(grid, patterns);
            } catch (_e) {
                // If format info decode fails on mirrored grid, try all combos
                // with the mirrored grid and mirrored function pattern.
                // If this also fails, the exception propagates and the finally
                // block restores the grid (succeeded is still false).
                return QrDecoder.tryAllCombinations(grid, version, Ecc.LOW, -1, isFunction);
            }
            unmaskGrid(grid, formatInfo.maskPattern, isFunction);
            try {
                const extractResult = extractAndCorrect(grid, version, formatInfo.ecl, isFunction);
                const segments: DecodedSegment[] = decodeSegments(extractResult.data, version);
                const text: string = concatenateSegments(segments);
                const bytes: DirectBuffer = extractBytes(segments);
                succeeded = true;
                return new QrDecoderResult(text, bytes, version, formatInfo.ecl, formatInfo.maskPattern, segments, extractResult.errorsCorrected);
            } catch (_e) {
                unmaskGrid(grid, formatInfo.maskPattern, isFunction);
                // tryAllCombinations may throw — succeeded stays false so
                // the finally block restores the grid for outer fallbacks.
                return QrDecoder.tryAllCombinations(grid, version, formatInfo.ecl, formatInfo.maskPattern, isFunction);
            }
        } finally {
            if (!succeeded) {
                // Restore grid to original orientation for fallback strategies
                for (let y: int = 0; y < size; y++) {
                    for (let x: int = y + 1; x < size; x++) {
                        if (grid[y][x] !== grid[x][y]) {
                            grid[y][x] = !grid[y][x];
                            grid[x][y] = !grid[x][y];
                        }
                    }
                }
            }
        }
    }

    // Try all possible ECL×mask combinations (4 ECL × 8 masks = 32).
    // Used when format info decoding is unreliable (e.g., JPEG artifacts corrupt
    // the format info area, causing large Hamming distance from any valid codeword).
    private static tryAllCombinations(grid: boolean[][], version: int,
        primaryEcl: Ecc, primaryMask: int, isFunction: boolean[][]): QrDecoderResult {
        const eclLevels: Ecc[] = [Ecc.LOW, Ecc.MEDIUM, Ecc.QUARTILE, Ecc.HIGH]
        let lastError: Throwable = new Error("all ECL×mask combinations failed")
        for (let ei: int = 0; ei < eclLevels.length; ei++) {
            const ecl: Ecc = eclLevels[ei]
            for (let mask: int = 0; mask < 8; mask++) {
                // Skip the primary (already tried in main decode + alternateMasks)
                if (primaryMask >= 0 && ecl === primaryEcl && mask === primaryMask) continue
                unmaskGrid(grid, mask, isFunction)
                try {
                    const extractResult = extractAndCorrect(grid, version, ecl, isFunction)
                    const segments: DecodedSegment[] = decodeSegments(extractResult.data, version)
                    const text: string = concatenateSegments(segments)
                    if (text.length > 0) {
                        const bytes: DirectBuffer = extractBytes(segments)
                        return new QrDecoderResult(text, bytes, version, ecl, mask, segments, extractResult.errorsCorrected)
                    }
                } catch (e) {
                    lastError = e
                } finally {
                    unmaskGrid(grid, mask, isFunction)
                }
            }
        }
        throw lastError
    }

    // Try all mask patterns (except the original) as fallback when the primary decode fails.
    private static tryAlternateMasks(grid: boolean[][], version: int, ecl: Ecc,
        originalMask: int, isFunction: boolean[][]): QrDecoderResult {
        let lastError: Throwable = new Error("all alternate masks failed")
        for (let mask: int = 0; mask < 8; mask++) {
            if (mask == originalMask) continue
            unmaskGrid(grid, mask, isFunction)
            try {
                const extractResult = extractAndCorrect(grid, version, ecl, isFunction)
                const segments: DecodedSegment[] = decodeSegments(extractResult.data, version)
                const text: string = concatenateSegments(segments)
                const bytes: DirectBuffer = extractBytes(segments)
                return new QrDecoderResult(text, bytes, version, ecl, mask, segments, extractResult.errorsCorrected)
            } catch (e) {
                lastError = e
            } finally {
                unmaskGrid(grid, mask, isFunction)
            }
        }
        throw lastError
    }
}
