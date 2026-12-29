#!/usr/bin/env python3
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Verify diagnostics which depend on driver options, source paths or output state."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile


compiler, config, work = map(Path, sys.argv[1:])


def compile_source(path, source, *options, succeeds=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("module sample\n" + source + "\n", encoding="utf-8")
    abc = path.with_suffix(".abc")
    result = subprocess.run([compiler, "--extension=ets", f"--arktsconfig={config}", "--opt-level=0",
                             *options, f"--output={abc}", path], capture_output=True, text=True, timeout=30)
    text = result.stdout + result.stderr
    assert result.returncode == (0 if succeeds else 1), (path, text, result.returncode)
    assert abc.exists() == succeeds, (path, text)
    assert "*ERROR_TYPE*" not in text, (path, text)
    return text


def codes(output):
    return re.findall(r"\b(?:ESY|ESE|EAC|WP|EP|F|W)[0-9]{4,}\b", output)


def check_mandatory(root, expected, sdk_path, source, line=-1):
    # Matching SDK paths and numeric suppression used to turn these into warnings.
    ordinary = "sample.d.ets" if sdk_path.endswith(".d.ets") else "sample.ets"
    for variant, name in (("normal", ordinary), ("sdk", sdk_path), ("directive", ordinary)):
        path = root / expected / variant / name
        if expected == "ESE685267":
            path.parent.mkdir(parents=True)
            for module in ("a", "b"):
                (path.parent / f"{module}.ets").write_text(f"module {module}\nexport class C {{}}\n")
        lines = source.splitlines()
        if variant == "directive":
            lines.insert(line, f'// @SuppressWarnings("W{expected[3:]}")')
        output = compile_source(path, "\n".join(lines))
        assert codes(output) == [expected], (variant, output)


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    ambient = "api/@ohos.app.ability.AbilityConstant.d.ets"
    check_mandatory(root, "ESE1111", ambient, "let x")
    check_mandatory(root, "ESE125125", ambient, "let x: int = 3")
    check_mandatory(root, "ESE71336", "test/xts/sample.ets", "export function f() { return 1 }")
    check_mandatory(root, "ESE1236581", "test/xts/acts/sample.ets",
                    "class Hidden {}\nexport function f(x: Hidden): void {}", 0)
    check_mandatory(root, "ESY0440", "api/@ohos.arkui.UIContext.d.ets", "const enum E { A, B }")
    check_mandatory(root, "ESE685267", "koala_projects/arkoala-arkts/arkui-preprocessed/arkui/index.ets",
                    'export * from "./a"\nexport * from "./b"')
    check_mandatory(root, "ESE52491", "ohos-sdk/1/ets/static/api/sample.ets",
                    'class A { x: int = 0 }\nclass B extends A {\nx: string = "s"\n}', 2)

    output = compile_source(root / "override.ets", """class A { x: int = 0 }
class B extends A {
    // @SuppressWarnings("W1049305")
    x: double
}""")
    assert codes(output) == ["ESE52491"], output

    check_mandatory(root, "ESE1049305", "test/xts/acts/override.ets",
                    "class A { x: int = 0 }\nclass B extends A {\nx: int\n}", 2)
    output = compile_source(root / "shadow.ets", """class A { x: int = 0 }
class B extends A {
    x: int
    constructor() { let x = 1; x = 2 }
}""")
    assert codes(output) == ["ESE1049305"], output

    output = compile_source(root / "constructors.ets", """class A {
    x: string
    constructor() {}
    constructor(y: int) {}
}""")
    assert codes(output) == ["ESE0280"], output

    helpers = """class A {
    x: string
    static y: string
    constructor() { this.init() }
    private init(): void { this.x = "ok" }
    static { A.initY() }
    static initY(): void { A.y = "ok" }
}"""
    normal = compile_source(root / "helpers.ets", helpers, succeeds=True)
    strict = compile_source(root / "strict/helpers.ets", helpers, "--warnings-as-errors")
    assert normal == strict and codes(normal) == ["W0280", "W0280"], (normal, strict)

    output = compile_source(root / "partial.ets", """class A {
    x: string
    constructor(b: boolean) { if (b) { this.x = "ok" } }
}""", succeeds=True)
    assert codes(output) == ["W0280"], output

    output = compile_source(root / "after_call.ets", """class A {
    x: string
    constructor() {
        this.init()
        let s: string = this.x
        this.x = s
    }
    private init(): void { this.x = "ok" }
}""", succeeds=True)
    assert codes(output) == ["W0375"], output

    output = compile_source(root / "direct_reads.ets", """class Item {}
class A {
    x!: Item
    static y: string
    constructor() { let a = this.x }
    static { let b = A.y; A.y = "ok" }
}
function f(): string { let v: string; return v }""")
    assert [code for code in codes(output) if code.startswith("ESE")] == ["ESE0375"] * 3, output

    output = compile_source(root / "wrong_receiver.ets", """class A {
    readonly x: int = 0
    constructor(a: A) { a.x = 2 }
}""")
    assert codes(output) == ["ESE4002"], output

    source = """function f(x: Object, c: boolean): int {
    let y = x!
    if (c) { return 1 }
}"""
    normal = compile_source(root / "flow.ets", source)
    strict = compile_source(root / "flow.ets", source, "--warnings-as-errors")
    assert normal == strict and codes(strict) == ["ESE0104", "W0015"], (normal, strict)

    cast = "function f(x: Object): Array<int> { return x as Array<int> }"
    warning = compile_source(root / "cast.ets", cast, "--ets-warnings:diagnostic-format=build-system", succeeds=True)
    assert "WARNING: Warning W369037" in warning and "ERROR:" not in warning, warning
    failed = compile_source(root / "werror.ets", cast, "--warnings-as-errors")
    assert codes(failed) == ["W369037"], failed

    duplicate = compile_source(root / "duplicate.ets", "let x = { __proto__: 1, __proto__: 2 }")
    assert "ESY119997" in codes(duplicate) and "ESY0000" not in duplicate, duplicate

    output = compile_source(root / "unwritable.ets", "export function f(): void {}",
                            "--generate-decl:enabled", f"--generate-decl:path={root}")
    assert codes(output) == ["F0002"], output

    for name, declaration in (("absent", ""), ("hidden", "private static $_invoke(): int { return 1 }")):
        source = "class A { " + declaration + " }\nfunction f(): void { A() }"
        output = compile_source(root / f"{name}.ets", source)
        assert codes(output) == ["ESE0002"] and "$_invoke" not in output, output

    output = compile_source(root / "bad_base.ets", "class X implements Missing<Array<Oops>> {}")
    assert codes(output) == ["ESE0371", "ESE0371"] and "'Missing'" in output and "'Oops'" in output, output

    output = compile_source(root / "recovery.ets", """function f(x: Array<Missing>): void {
    let strings: Array<string> = x
    let a: int = "bad"
    let b: int = "bad"
}""")
    assert codes(output) == ["ESE0371", "ESE0318", "ESE0318"], output

    output = compile_source(root / "callback.ets", """function consume(f: () => int): void {}
function g(): void {
    consume(() => missing())
    let a: int = "bad"
}""")
    assert codes(output) == ["ESE0143", "ESE0318"], output

    output = compile_source(root / "arguments.ets", """function f(a: int, b: int): void {}
function g(): void {
    f("bad", missing())
    f(true, 1)
    f(0, 1, missing())
}""")
    assert codes(output) == ["ESE0046", "ESE0143", "ESE0046", "ESE0124", "ESE0143"], output

    output = compile_source(root / "arity.ets", """function optional(a: int, b?: int): void {}
function rest(a: int, b: int, ...c: int[]): void {}
function g(): void {
    optional(1, 2, 3)
    rest()
}""")
    assert codes(output) == ["ESE0124", "ESE0124"], output
    assert "Expected 1 to 2 arguments, got 3" in output and "Expected at least 2 arguments, got 0" in output, output

    output = compile_source(root / "extensions.ets", """class A {
    pick(value: int): void {}
}
function pick(this: A, value: string): void {}
function other(this: A, value: string): void {}
function g(a: A): void {
    a.pick(true)
    a.other(true)
    other(a, true)
    a.other()
}""")
    assert codes(output) == ["ESE0046", "ESE0046", "ESE0046", "ESE0124"], output
    assert output.count("at index 1") == 2 and output.count("at index 2") == 1, output
    assert "Expected 1 argument, got 0" in output, output

    output = compile_source(root / "enum_collision.ets", "enum Enum { A = 1 }")
    assert codes(output) == ["ESE0349"], output
    compile_source(root / "local_enum.ets", "namespace N { export enum Enum { A = 1 } }", succeeds=True)

    output = compile_source(root / "dimensions.ets", """function test(): void {
    let bad = new int["size"](0)
    let other = Array.create<int>("size", missing())
}""")
    assert codes(output) == ["ESE0046", "ESE0046", "ESE0143"], output

    output = compile_source(root / "tuple.ets", """enum Index { First = 0 }
function test(pair: [int, string], i: int): void {
    let a: int = pair[-1]
    let b: int = pair[2]
    let c: int = pair[0.5]
    let d: int = pair[Index.First]
    let e: int = pair[i]
    let f: int = pair[1 / 0]
    let g: int = pair[missing]
    let h: string = pair[0 + 1]
}""")
    assert codes(output) == ["ESE0198", "ESE0198", "ESE0200", "ESE0199", "ESE0199", "ESE0199", "ESE0143"], output
