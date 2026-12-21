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

module typed_labelled_exits

function exitThroughFinally(leave: boolean): int {
    let count = 0
    done: while (true) {
        again: for (let i = 0;; ++i) {
            try {
                if (i < 2) {
                    continue again
                }
                if (leave) {
                    break done
                }
                return 7
            } finally {
                ++count
            }
        }
    }
    return count
}

function returnFromLoop(x: int): int {
    while (true) {
        if (x != 0) {
            return x
        }
        throw new Error("zero")
    }
}

function main(): void {
    arktest.assertEQ(exitThroughFinally(true), 3)
    arktest.assertEQ(exitThroughFinally(false), 7)
    arktest.assertEQ(returnFromLoop(10), 10)
}
