/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

/**
 * Per-call translation knobs. `from` is an ISO-639-1 code or "auto"; `to` is an
 * ISO-639-1 code. Optional fields refine the prompt but are otherwise optional.
 */
export class TranslateRequest {
    text: string = ""
    from: string = "auto"
    to: string = "en"
    glossary?: string[]
    style: string = ""
    context?: string
}

/**
 * Translated text. `detectedLanguage` is filled only when the request used
 * `from: "auto"`.
 */
export class TranslateResult {
    text: string = ""
    detectedLanguage: string = ""
    model: string = ""
}
