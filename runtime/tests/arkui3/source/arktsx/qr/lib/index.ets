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

// QR Code encoder and decoder module

// Shared types
export { Ecc, Mode, QR_DEBUG } from "./shared/qrcode-shared"

// Encoder
export { QrCode } from "./qrcode-encoder"
export { QrSegment } from "./qrsegment"

// Decoder
export { QrDecoder } from "./decoder/qrcode-decoder"
export { QrDecoderResult, DecodedSegment } from "./decoder/qrcode-decoder-result"

// Decoder error type
export { QrDecodeError } from "./decoder/qrcode-decoder-error"

// Scanner (locate and decode QR from camera-style binary grid)
export { scanFromBinaryGrid, scanFromRgba, scanFromYuv, scanFromRgbaWithHints, scanFromYuvWithHints, QrScanner, PerspectiveTransform } from "./scanner/scanner-facade"
export { DecodeHints, FORMAT_QR_CODE, FORMAT_DATA_MATRIX, FORMAT_AZTEC, FORMAT_PDF_417, FORMAT_ALL, Interrupter } from "./scanner/decode-hints"

// Shared bit-matrix types
export { BitMatrix, BitArray } from "./shared/bit-matrix"

// Decoder internals (for testing)
export { decodeFormatInfo } from "./decoder/format-version"
export { buildIsFunctionMap, unmaskGrid } from "./decoder/unmask"
export { ExtractResult } from "./decoder/data-extract"
export { FinderPatternResult, FinderPattern, FinderPatternInfo, findFinderPatterns, orderFinderPatterns, selectBestThree, scoreTriple, getCandidateTriples } from "./scanner/finder-pattern"
export { gfMultiply, gfPow, gfInverse, reedSolomonComputeDivisor, reedSolomonComputeRemainder, computeSyndromes, correctErrors } from "./decoder/reed-solomon"
