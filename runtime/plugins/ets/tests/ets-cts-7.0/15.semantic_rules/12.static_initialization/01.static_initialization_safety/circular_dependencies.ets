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

{% for c in cases %}
/*---
{% if c.direct is defined %}
desc: A static block reads its own uninitialized field before the first assignment.
tags: [negative, compile-only]
expected_out: "Semantic error ESE0375: Property 'b' is used before being assigned."
{% else %}
desc: An initialization cycle between classes throws at runtime.
tags: [no-warmup]
{% endif %}
---*/

{{c.decl}}

{% if c.direct is not defined %}
let res: boolean = false

function main() {
  try {
    A.a
  } catch(e) {
    arktest.assertTrue(e instanceof NullPointerError)
    res = true
  }
  arktest.assertTrue(res)
}
{% endif %}
{% endfor %}
