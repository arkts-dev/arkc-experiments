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


module escaped_identifiers;

class Counter {
    \u0067et: int = 2;
    set: int = 3;
}

function read(from: Counter): int {
    let class\u0058 = from.g\u0065t;
    let in\u0074erest = from.set;
    let \u03B1 = 5;
    return classX * interest + α;
}

function main() {
    arktest.assertEQ(read(new Counter()), 11);
}
