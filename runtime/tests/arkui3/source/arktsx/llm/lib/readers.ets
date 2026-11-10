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

import { Reader } from "arktsx.io"

// SSEReader implements Reader<string> and sits on top of JSONSSEReader,
// extracting content strings from JSON objects.
export class SSEReader implements Reader<string> {
    private source: Reader<jsonx.JsonElement>  // JSONSSEReader providing parsed JSON

    constructor(source: Reader<jsonx.JsonElement>) {
        this.source = source
    }

    async read(): Promise<string | undefined> {
        while (true) {
            const element = await this.source.read()
            if (element === undefined) {
                return Promise.resolve(undefined)
            }

            // Extract content from JSON structure
            const choicesElem = element.tryGetElement("choices")
            if (choicesElem !== undefined && choicesElem.jsonType === jsonx.JsonType.JsonArray) {
                const choicesArray = choicesElem.asArray()
                if (choicesArray.length > 0) {
                    const firstChoice = choicesArray[0]
                    if (firstChoice.jsonType === jsonx.JsonType.JsonObject) {
                        // Check for finish_reason - if non-null, stream is done
                        const finishReasonElem = firstChoice.tryGetElement("finish_reason")
                        if (finishReasonElem !== undefined && finishReasonElem.jsonType !== jsonx.JsonType.JsonNull) {
                            // finish_reason is not null (e.g., "stop", "length", etc.)
                            return Promise.resolve(undefined)
                        }

                        // Extract content from delta
                        const deltaElem = firstChoice.tryGetElement("delta")
                        if (deltaElem !== undefined && deltaElem.jsonType === jsonx.JsonType.JsonObject) {
                            const deltaContent = deltaElem.tryGetElement("content")
                            if (deltaContent !== undefined && deltaContent.jsonType === jsonx.JsonType.JsonString) {
                                const extracted = deltaContent.asString()
                                return Promise.resolve(extracted)
                            }
                        }
                    }
                }
            }

            // JSON doesn't contain content - skip and try next
        }
    }

    close(): void {
        this.source.close()
    }
}
