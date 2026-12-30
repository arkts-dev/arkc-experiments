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

module init_module_expression

function initModule(): int {
    return 7;
}

class Counter {
    n: int = 0
}

function count(initModule: Counter) {
    initModule.n++;
}

function increment(initModule: int): int {
    initModule++;
    return initModule;
}

function main() {
    const counter = new Counter();
    count(counter);
    arktest.assertEQ(counter.n, 1);
    arktest.assertEQ(increment(41), 42);
    initModule().toString();
    let result = initModule();
    arktest.assertEQ(result, 7);
    arktest.assertEQ(initModule(), 7);
}
