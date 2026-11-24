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

function whileResult() {
    while (true) { return "while"; }
    return 1;
}
function doResult() {
    do { return "do"; } while (false);
    return 1;
}
function forResult() {
    for (;;) { return "for"; }
    return 1;
}
function skipped() {
    while (false) { return 1; }
    for (; false;) { return 2; }
    return "skipped";
}
class Marker {}
function infinite(): never { while (new Marker()) {} }
function known(): never { if (true) { throw new Error("stop"); } }
function main() {
    const a: () => string = whileResult;
    const b: () => string = doResult;
    const c: () => string = forResult;
    const d: () => string = skipped;
    arktest.assertEQ(a(), "while");
    arktest.assertEQ(b(), "do");
    arktest.assertEQ(c(), "for");
    arktest.assertEQ(d(), "skipped");
    let caught = false;
    try { known(); } catch (error) { caught = true; }
    arktest.assertTrue(caught);
}
