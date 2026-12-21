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

module typed_switch_targets

function targets(): int {
    let trace = 0;
    outer: for (let i = 0; i < 5; ++i) {
        switch (i) {
            case 0:
                trace = trace * 10 + 1;
                continue outer;
            case 1:
                for (let j = 0; j < 2; ++j) {
                    switch (j) {
                        case 0: continue;
                        default: break;
                    }
                    trace = trace * 10 + 2;
                    break;
                }
                break;
            case 2:
                trace = trace * 10 + 3;
                break outer;
            default:
                return -1;
        }
        trace = trace * 10 + 4;
    }
    return trace;
}

function sharedScope(value: int): int {
    let result = 0;
    switch (value) {
        // @SuppressWarnings("W0020")
        case 0:
            let shared = 17;
            result = shared;
        case 1:
            shared = 4;
            return result + shared;
    }
    return -1;
}

function labelledSwitch(): int {
    let value = 0;
    done: switch (value) {
        case 0:
            while (value < 1) {
                ++value;
                break done;
            }
            return -1;
        default:
            return -2;
    }
    return value;
}

function main(): void {
    arktest.assertEQ(targets(), 1243);
    arktest.assertEQ(labelledSwitch(), 1);
    arktest.assertEQ(sharedScope(0), 21);
    arktest.assertEQ(sharedScope(1), 4);
    arktest.assertEQ(sharedScope(2), -1);
}
