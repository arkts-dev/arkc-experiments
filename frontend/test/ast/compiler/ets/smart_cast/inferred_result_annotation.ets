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

function /* @@ reader */makeReader(s: string) {
    if (s === "stop") { throw new Error(); }
    return () => s;
}

interface A { a(): int }
interface B { b(): int }
class Evidence<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
function wrap<T>(x: T): Evidence<T> { return new Evidence<T>(x); }

function /* @@ intersection */wrapBoth(x: Object) {
    if (x instanceof A && x instanceof B) {
        return wrap(x);
    }
    throw new Error();
}

/* @@@ reader Error Semantic error ESE547006: Add a return type annotation. The inferred type '(() => (String - "stop"))' cannot be written in source. */
/* @@@ intersection Error Semantic error ESE547006: Add a return type annotation. The inferred type 'Evidence<(A & B)>' cannot be written in source. */
