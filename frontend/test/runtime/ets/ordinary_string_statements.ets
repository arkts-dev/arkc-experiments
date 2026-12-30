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

// A leading string expression does not select a different language mode.
function first(...values: int[]): int {
    "use strict"
    return values[0]
}

function increment(value: int = 1): int {
    "use strict"
    return value + 1
}

class Box {
    value: int
    constructor(...values: int[]) {
        "use strict"
        this.value = values[0]
    }

    add(...values: int[]): int {
        "ordinary"
        "use strict"
        return this.value + values[0]
    }
}

function main(): void {
    let read = (...values: int[]): int => {
        "use strict".length
        "use strict"
        return first(...values)
    }
    arktest.assertEQ(read(5), 5)
    arktest.assertEQ(new Box(3).add(4), 7)
    arktest.assertEQ(increment(), 2)
}
