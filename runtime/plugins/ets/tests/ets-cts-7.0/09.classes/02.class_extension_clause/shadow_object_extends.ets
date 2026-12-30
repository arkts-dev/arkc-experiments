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

{% for modifier in ["", "final "] %}
/*---
test_suffix: "{{loop.index}}"
desc: A local class named Object can extend another class.
---*/

class A {}
{{modifier}}class Object extends A {}

function main(): void {
    let local: object = new Object()
    arktest.assertTrue(local instanceof A)
    arktest.assertFalse(new object() instanceof A)
}

{% endfor %}
