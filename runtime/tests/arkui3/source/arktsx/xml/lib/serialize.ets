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

import { XmlElement } from "./element"

/**
 * Serializes an element tree back to XML. Structural round trip only:
 * whitespace-only text runs are not preserved and CDATA content is re-escaped.
 * With `indentStep` > 0 the output is pretty-printed — one element per line,
 * indented `indentStep` spaces per depth (text-bearing elements stay on one
 * line); with the default 0 the output is flat.
 */
export function xmlToString(element: XmlElement, indentStep: int = 0): string {
    return indentStep > 0 ? element.serializePretty(indentStep) : element.serialize()
}
