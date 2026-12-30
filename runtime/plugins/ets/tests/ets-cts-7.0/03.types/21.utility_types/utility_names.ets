/*---
Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

{% for name in ["Partial", "Readonly", "Required", "Awaited", "NonNullable", "Record", "ReturnType"] %}
/*---
desc: A type alias can shadow {{name}}.
test_suffix: "alias_{{name}}"
---*/
type {{name}} = String

function main(): void {
    let value: {{name}} = "text"
    arktest.assertEQ(value, "text")
}

/*---
desc: An interface can shadow {{name}}.
test_suffix: "interface_{{name}}"
---*/
interface {{name}} {}
class Impl implements {{name}} {}

function main(): void {
    let value: {{name}} = new Impl()
    arktest.assertTrue(value instanceof {{name}})
}

/*---
desc: A class can shadow {{name}}.
test_suffix: "class_{{name}}"
---*/
class {{name}} {}

function main(): void {
    let value: {{name}} = new {{name}}()
    arktest.assertTrue(value instanceof {{name}})
}

/*---
desc: An enum can shadow {{name}}.
test_suffix: "enum_{{name}}"
---*/
enum {{name}} { Red, Green, Blue }

function main(): void {
    let value: {{name}} = {{name}}.Green
    arktest.assertEQ(value, {{name}}.Green)
}
{% endfor %}
