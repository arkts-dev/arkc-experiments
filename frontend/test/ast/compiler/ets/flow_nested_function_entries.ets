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

class Item {}
function /* @@ missing */missing(flag: boolean): Item {
    while (true) {
        if (flag) { break; }
        const callback = (): void => {};
    }
}
function diagnostic(): void {
    if (false) {
        const invalid = /* @@ empty */(): Item => {};
    }
}
function tail(): void {
    return;
    /* @@ tail */const invalid = /* @@ tailBody */(): Item => {};
}
function main(): void {}

/* @@@ missing Error Semantic error ESE0103: Function with non-void/undefined return type must return a value. */
/* @@@ empty Error Semantic error ESE57199: Lambda with a non-void return type must return a value. */

/* @@@ tail Warning Warning W0026: Unreachable statement. */
/* @@@ tailBody Error Semantic error ESE57199: Lambda with a non-void return type must return a value. */

/* @@? 24:16 Warning Warning W0026: Unreachable statement. */
