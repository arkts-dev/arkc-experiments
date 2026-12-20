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

interface StrictReader { read(f: (x: string) => string): Object }
interface OptionalReader { read(f: (x: string | undefined) => string): string }

// Only the discarded StrictReader candidate makes the assertion redundant.
function read(reader: StrictReader): string {
    if (reader instanceof OptionalReader) {
        return reader.read(x => x!);
    }
    return "";
}

function readReverse(reader: OptionalReader): string {
    if (reader instanceof StrictReader) {
        return reader.read(x => x!);
    }
    return "";
}

function strict(reader: StrictReader): Object {
    return reader.read(x => x!);
}

/* @@? 35:29 Warning Warning W0015: Operand of the ensure-not-nullish expression is always non-nullish. */
