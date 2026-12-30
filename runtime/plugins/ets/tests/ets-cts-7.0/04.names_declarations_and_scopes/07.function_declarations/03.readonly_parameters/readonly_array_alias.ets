/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

{% for array in ["Array<int>", "Array<TN>", "TN[]"] %}
/*---
desc: A readonly parameter can use an alias for {{array}}.
test_suffix: "read_{{loop.index}}"
---*/

type TN = int
type TA = {{array}}
function foo(value: readonly TA): int {
    return value.length
}

function main(): void {
    let a: TA = [1, 2]
    arktest.assertEQ(foo(a), 2)
}

/*---
desc: A readonly parameter cannot mutate the array through an alias for {{array}}.
tags: [compile-only, negative]
test_suffix: "write_{{loop.index}}"
expected_out: "Semantic error ESE0058: Cannot assign to an element of a readonly array or tuple."
---*/

type TN = int
type TA = {{array}}
function foo(value: readonly TA): void {
    value[0] = 3
}
{% endfor %}
