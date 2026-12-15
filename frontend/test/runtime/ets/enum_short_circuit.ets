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

enum Mode { Off = 0 }

let calls = 0;

function next(): Mode {
    calls++;
    return Mode.Off;
}

function check(mode: Mode): void {
    const first = mode || next();
    arktest.assertEQ(calls, 0);
    arktest.assertTrue(first instanceof Mode);
    const second = mode && next();
    arktest.assertEQ(calls, 1);
    arktest.assertTrue(second instanceof Mode);
}

function main() {
    check(Mode.Off);
}
