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

let trace: int = 0;
let caught: int = 0;
function touch(): void { trace++; }
function result() {
    try { return 2.5; }
    catch (error) { caught++; }
    finally { if (touch() == undefined) { return "ok"; } }
}
function directResult() {
    try { return 2.5; }
    catch (error) { caught++; }
    finally { if (touch()) { return 2.5; } else { return "ok"; } }
}
function identityNil<T extends undefined>(value: T): T {
    try { return value; } finally { trace++; }
}
function identityInt<T extends int>(value: T): T {
    try { return value; } finally { trace++; }
}
function main() {
    arktest.assertEQ(result(), "ok");
    arktest.assertEQ(directResult(), "ok");
    arktest.assertEQ(identityNil(undefined), undefined);
    arktest.assertEQ(identityInt(3), 3);
    arktest.assertEQ(trace, 4);
    arktest.assertEQ(caught, 0);
}
