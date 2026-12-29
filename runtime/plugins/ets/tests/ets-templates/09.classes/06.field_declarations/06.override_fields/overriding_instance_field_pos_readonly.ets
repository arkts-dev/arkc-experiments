/*---
Copyright (c) 2026 Huawei Device Co., Ltd.
Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
---*/

{% for c in cases %}

/*---
desc: A derived constructor passes the initial value of a readonly field to the base class.
---*/

class Base {
  readonly field: {{c.check_type}}
  constructor(value: {{c.check_type}}) { this.field = value }
  constructor() { this({{c.base_value}}) }
}

class A extends Base {
  constructor() { super({{c.override_value}}) }
}

function get_field(a: Base): {{c.check_type}} {
  return a.field
}

function main(): void {
  let a: A = new A()
  arktest.assertTrue(a.field instanceof {{c.check_type}})
  arktest.assertEQ(a.field, {{c.override_value}})
  arktest.assertEQ(get_field(a), {{c.override_value}})
}

{% endfor %}
