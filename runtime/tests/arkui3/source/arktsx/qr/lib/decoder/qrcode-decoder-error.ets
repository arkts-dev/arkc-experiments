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

// Structured error type for QR code decoding failures.
// The stage field identifies which pipeline step failed, enabling
// the scanner's retry logic to make informed decisions.

export class QrDecodeError extends Error {
    public readonly stage: string   // "format-info", "version-info", "unmask", "extract", "rs", "decode"
    public readonly detail: string

    public constructor(stage: string, detail: string) {
        super("QR decode failed at " + stage + ": " + detail)
        this.stage = stage
        this.detail = detail
    }
}
