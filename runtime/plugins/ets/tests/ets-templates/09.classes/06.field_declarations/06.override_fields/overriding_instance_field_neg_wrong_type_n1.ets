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

{% set names = {"number":"Double", "int":"Int", "string":"String", "char":"Char", "bigint":"BigInt", "float":"Float", "Object|undefined":"Object|undefined"} %}
{% for c in cases %}

/*---
desc: >-
    The type of the overriding field is to be the same as that of the
    overridden field. Otherwise, a compile-time error occurs
tags: [compile-only, negative]
expected_out: "Semantic error ESE52491: Field 'field' in 'A' has type '{{names.get(c.override_type, c.override_type)}}'. The inherited field in 'Base' has type '{{names.get(c.base_type, c.base_type)}}'."
---*/

class Base {
  protected field: {{c.base_type}} = {{c.base_value}}
}

class A extends Base {
  protected field: {{c.override_type}} = {{c.override_value}}
}

function main(): void {
}

{% endfor %}
