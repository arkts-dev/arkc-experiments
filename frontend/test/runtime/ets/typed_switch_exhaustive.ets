/**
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

module typed_switch_exhaustive

enum Letter { A = "a", B = "b" }

function exhaustive(value: Letter): int {
    switch (value) {
        case Letter.A: return 10;
        case Letter.B: return 20;
    }
}

function byFlag(value: boolean): int {
    switch (value) {
        case false: return 1;
        case true: return 2;
    }
}

function exhaustWithBreak(value: boolean, stop: boolean): int {
    switch (value) {
        case false: return 100;
        case true:
            if (stop) { break; }
            return 200;
    }
    return 300;
}

function captureSwitch(offset: int): (flag: boolean) => int {
    return (flag: boolean): int => {
        switch (flag) {
            case false: return offset + 1;
            case true: return offset + 2;
        }
    };
}

function main(): void {
    const read = captureSwitch(40);
    arktest.assertEQ(read(false), 41);
    arktest.assertEQ(read(true), 42);
    arktest.assertEQ(exhaustive(Letter.A), 10);
    arktest.assertEQ(exhaustive(Letter.B), 20);
    arktest.assertEQ(byFlag(false), 1);
    arktest.assertEQ(byFlag(true), 2);
    arktest.assertEQ(exhaustWithBreak(false, true), 100);
    arktest.assertEQ(exhaustWithBreak(true, false), 200);
    arktest.assertEQ(exhaustWithBreak(true, true), 300);
}
