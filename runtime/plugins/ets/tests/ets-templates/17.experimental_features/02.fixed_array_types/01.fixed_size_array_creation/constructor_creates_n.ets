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

{% for c in cases %}

/*---
{% if c.exp_out is defined %}
desc: Invalid constructor for creating an instance of FixedArray
tags: [compile-only, negative]
expected_out: "{{c.exp_out | replace('\"', '\\\"')}}"
{% elif c.check is defined %}
desc: An explicit initial value fills every element of the FixedArray.
{% else %}
desc: Negative FixedArray size throws at allocation.
{% endif %}
---*/

abstract class MyAbstractClass {}

interface IInterface {}

class IImpl implements IInterface {}

function main() {
{% if c.exp_out is defined %}
    let a = new {{c.decl}}
{% elif c.check is defined %}
    let a = new {{c.decl}}
    {{c.check}}
{% else %}
    arktest.expectThrow(() => { new {{c.decl}} }, e => e instanceof NegativeArraySizeError)
{% endif %}
}

{% endfor %}
