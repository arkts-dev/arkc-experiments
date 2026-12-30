/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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


/*---
desc: Contextual words are ordinary names outside their grammar productions.
---*/

{% for word in keywords %}
{% set n = loop.index %}
{% set forms = [word, word | upper, word | capitalize] %}
{% for name in forms %}
let {{name}} = 0
{{name}} = {{loop.index}}
{% endfor %}

class Mutable{{n}} {
    {% for name in forms %}
    {{name}} = {{loop.index}}
    {% endfor %}
}

class ReadOnly{{n}} {
    {% for name in forms %}
    readonly {{name}} = {{loop.index}}
    {% endfor %}
}

interface I{{n}} {
    {% for name in forms %}
    test{{loop.index}}({{name}}: string): string
    {% endfor %}
}

class Impl{{n}} implements I{{n}} {
    {% for name in forms %}
    test{{loop.index}}({{name}}: string): string { return {{name}} }
    {% endfor %}
}

abstract class Base{{n}} {
    {% for name in forms %}
    readonly {{name}} = {{loop.index}}
    abstract test{{loop.index}}({{name}}: string): string
    {% endfor %}
}

class Derived{{n}} extends Base{{n}} {
    {% for name in forms %}
    test{{loop.index}}({{name}}: string): string { return {{name}} }
    {% endfor %}
}

function locals{{n}}(): void {
    {% for name in forms %}
    let {{name}}: boolean = true
    let count{{loop.index}}: number = 0
    for (let {{name}}: number = 1; {{name}} < 2; {{name}}++) {
        count{{loop.index}} += {{name}}
    }
    arktest.assertEQ(count{{loop.index}}, 1)
    let first{{loop.index}} = ""
    for (let {{name}} of "Test") {
        first{{loop.index}} += {{name}}
        break
    }
    arktest.assertEQ(first{{loop.index}}, "T")
    arktest.assertTrue({{name}})
    {% endfor %}
}
{% endfor %}

function main(): int {
    let suite = new arktest.ArkTestsuite("Contextual names")
    {% for word in keywords %}
    {% set n = loop.index %}
    suite.addTest("{{word}}", () => {
        let mutable = new Mutable{{n}}()
        let fixed = new ReadOnly{{n}}()
        let impl: I{{n}} = new Impl{{n}}()
        let derived = new Derived{{n}}()
        {% for name in [word, word | upper, word | capitalize] %}
        arktest.assertEQ({{name}}, {{loop.index}})
        mutable.{{name}} = 4
        arktest.assertEQ(mutable.{{name}}, 4)
        arktest.assertEQ(fixed.{{name}}, {{loop.index}})
        arktest.assertEQ(impl.test{{loop.index}}("test"), "test")
        arktest.assertEQ(derived.test{{loop.index}}("test"), "test")
        arktest.assertEQ(derived.{{name}}, {{loop.index}})
        {% endfor %}
        locals{{n}}()
    })
    {% endfor %}
    return suite.run()
}
