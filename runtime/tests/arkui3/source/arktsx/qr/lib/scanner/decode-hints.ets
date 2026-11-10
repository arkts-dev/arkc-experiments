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

// Decode hints for configuring scanner behavior.
// Decode hints for controlling scanner behavior.

// Barcode format bitmask constants for possibleFormats field.
export const FORMAT_QR_CODE: int = 1
export const FORMAT_DATA_MATRIX: int = 2
export const FORMAT_AZTEC: int = 4
export const FORMAT_PDF_417: int = 8
export const FORMAT_ALL: int = 0xFF

// Interrupter interface: implement shallStop() to signal the scanner to bail early.
// Set on QrScanner.interrupter before calling scan methods.
export interface Interrupter {
    shallStop(): boolean
}

export class DecodeHints {
    // If true, spend more time trying to decode (try harder).
    // Enables additional strategies: rotation retry, inversion retry,
    // more threshold candidates, more triple candidates.
    tryHarder: boolean = false

    // Bitmask of barcode formats to try (FORMAT_QR_CODE | FORMAT_DATA_MATRIX | ...).
    // Zero means try all formats.
    possibleFormats: int = FORMAT_QR_CODE

    // Requested character set for decoding (e.g. "UTF-8", "Shift_JIS").
    // Empty string means auto-detect from QR mode indicators.
    characterSet: string = ""

    // If true, also try decoding with inverted image (dark <-> light).
    // Some QR codes are printed white-on-black. When tryHarder is true
    // this is enabled automatically; set this explicitly to control it.
    alsoInverted: boolean = false

    // Maximum number of finder-pattern triples to try before giving up.
    // Default 4, increase for tryHarder.
    maxTriples: int = 4

    // Maximum number of rotation attempts: 0 = no rotation, 4 = all 4 rotations.
    // Default 1 (0 degrees only). When tryHarder is true, set to 4.
    maxRotations: int = 1

    // Number of threshold offsets to try around the Otsu threshold.
    // Each offset adds one full pass of finder-pattern detection.
    // Default 6 (±10,±20,±30). Set to 0 for single-threshold mode (fastest).
    thresholdSpread: int = 6

    // Whether to attempt upscaling for small images (<500px shortest side).
    // Upscaling improves decode accuracy for small QR codes but is slow.
    // Default true. Set false for faster scanning at the cost of accuracy.
    allowUpscale: boolean = true

    // Upscale multiplier: 2 or 4. Default 4 for maximum accuracy.
    // Use 2 for faster scanning with slightly less accuracy on small QR codes.
    upscaleFactor: int = 4
}
