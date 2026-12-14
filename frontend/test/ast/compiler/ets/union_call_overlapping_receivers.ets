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

interface ReadWide { read(key: Object): string }
interface ReadNarrow { read(key: string): int }

function read(x: ReadWide | ReadNarrow, key: string): string | int {
    return /* @@ call */x.read(key);
}

/* @@@ call Error Semantic error ESE1010340: Cannot resolve access to 'read' for receiver type 'ReadWide|ReadNarrow'. */

interface AbstractFirst { name(): string }
interface AbstractSecond { name(): string }

// A class may inherit different defaults for the two entries even though
// their abstract declarations have identical signatures.
function name(x: AbstractFirst | AbstractSecond): string {
    return /* @@ name */x.name();
}

/* @@@ name Error Semantic error ESE1010340: Cannot resolve access to 'name' for receiver type 'AbstractFirst|AbstractSecond'. */

interface StringReader { read(key: string): int }
class OverloadedReader {
    read(key: string): int { return 1; }
    read(key: Object): int { return 2; }
}

// A subclass can implement StringReader with these inherited methods. The
// class view selects read(string); the interface call can reach read(Object).
function fromClassOrInterface(x: StringReader | OverloadedReader): int {
    return /* @@ class_overlap */x.read("a");
}

/* @@@ class_overlap Error Semantic error ESE1010340: Cannot resolve access to 'read' for receiver type 'StringReader|OverloadedReader'. */

/* @@@ call Warning Warning W6529: Narrow the union receiver before calling this method. */
/* @@@ name Warning Warning W6529: Narrow the union receiver before calling this method. */
/* @@@ class_overlap Warning Warning W6529: Narrow the union receiver before calling this method. */
