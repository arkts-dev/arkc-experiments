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
import json
import re
import subprocess
import sys
import tempfile


compiler, config, work = map(Path, sys.argv[1:])


def compile_source(path, source, *options, succeeds=False, module="sample"):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"module {module}\n{source}\n", encoding="utf-8")
    abc = path.with_suffix(".abc")
    result = subprocess.run([compiler, "--extension=ets", f"--arktsconfig={config}", "--opt-level=0",
                             *options, f"--output={abc}", path], capture_output=True, text=True, timeout=30)
    text = result.stdout + result.stderr
    assert result.returncode == (0 if succeeds else 1), (path, text, result.returncode)
    assert abc.exists() == succeeds, (path, text)
    assert "*ERROR_TYPE*" not in text and "*ERROR_LITERAL*" not in text, (path, text)
    return text


def codes(output):
    return re.findall(r"\b(?:ESY|ESE|EAC|WP|EP|F|W)[0-9]{4,}\b", output)


def check_invalid_arguments():
    for args, reason in [
        (["--unknown-option"], "Unknown option '--unknown-option'."),
        (["--thread=no"], "Invalid value 'no' for '--thread'. Expected an integer."),
        (["--thread=99999999999999999999"], "The value is out of range."),
        (["--thread:abc=0"], "Option '--thread' does not accept suboptions."),
        (["--extension=js"], "Invalid value 'js' for '--extension'. Expected 'ets'."),
        (["--ets-warnings:enable=ets-remove-async"], "Invalid value 'ets-remove-async' for '--ets-warnings:enable'."),
        (["--ets-warnings:disable=ets-remove-lambda"], "ets-remove-lambda"),
        (["--ets-warnings:enable=ets-prohibit-top-level-statements"], "ets-prohibit-top-level-statements"),
        (["--ets-warnings:enable=ets-boost-equality-statement"], "ets-boost-equality-statement"),
        (["--ets-warnings:enable=ets-implicit-boxing-unboxing"], "ets-implicit-boxing-unboxing"),
        (["--", "a.ets"], "--simultaneous"),
    ]:
        result = subprocess.run([compiler, *args], capture_output=True, text=True, timeout=30)
        output = result.stdout + result.stderr
        assert result.returncode == 1 and codes(output) == ["F142054"], output
        assert reason in output and "Usage: es2panda" not in output, output
        assert len(output.splitlines()) == 1 and output.rstrip().endswith("."), output


def check_config_errors(root):
    root.mkdir()
    project = root / "project.json"
    base = root / "base.json"
    project.write_text(json.dumps({"extends": str(base)}))

    def reject(expected, *options):
        result = subprocess.run([compiler, f"--arktsconfig={project}", *options],
                                cwd=root, capture_output=True, text=True, timeout=30)
        output = result.stdout + result.stderr
        assert result.returncode == 1 and codes(output) == [expected], output
        assert str(base) in output and str(project) not in output and ":0:0" not in output, output
        return output

    for source, expected in [
        ("{", "EAC0013"),
        (json.dumps({"include": "not an array"}), "EAC0010"),
        (json.dumps({"compilerOptions": {"paths": {"pkg": []}}}), "EAC0005"),
        (json.dumps({"compilerOptions": {"dependencies": {"pkg": {"language": 1}}}}), "EAC0006"),
    ]:
        base.write_text(source)
        assert f"[{base}]" in reject(expected)
        assert f"At File: {base}" in reject(expected, "--ets-warnings:diagnostic-format=build-system")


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


def check_imports(root):
    root.mkdir()
    for module in ("left", "right"):
        (root / f"{module}.ets").write_text(f"module {module}\nexport default class C {{}}\nexport class A {{}}\n")
        (root / f"{module}Alias.ets").write_text(
            f"module {module}Alias\nclass C {{}}\nexport {{ C as default }}\n")
        (root / f"{module}Forward.ets").write_text(
            f'module {module}Forward\nexport {{ default }} from "./{module}"\n')

    def check(source, expected=(), *options):
        output = compile_source(root / "test.ets", source, *options, succeeds=all(e.startswith("W") for e in expected))
        assert codes(output) == list(expected) and "Warning:" not in output, (source, output)
        return output

    (root / "lib.ets").write_text("module lib\nclass Hidden {}\nexport class C {}\n")
    for clause, error in (('X from "./lib"', "ESE0358"), ('{ Missing as X } from "./lib"', "ESE0356"),
                          ('{ Hidden as X } from "./lib"', "ESE0355"), ('{ X } from "./absent"', "F0019")):
        check(f'import {clause}\nlet x: X = new X()', [error])
        output = check(f'import {clause}\nfunction f(X: int): int {{ return X }}\nX()\nother()', [error, "ESE0143"])
        assert "Cannot resolve name 'other'." in output, output
    for specifier, error in (("{default}", "ESY0095"), ("{^}", "ESY0227"), ("{* as X}", "ESY0102"),
                             ("{A as }", "ESY0112"), ("{default as ^}", "ESY0112"), ("{A A}", "ESY0229"),
                             ("D { A }", "ESY0228"), ("D,", "ESY0229"), ("* as ~path", "ESY0112")):
        output = check(f'import {specifier} from "./left"\nlet y = other', [error, "ESE0143"])
        assert "Cannot resolve name 'other'." in output and "*ERROR_LITERAL*" not in output, output
    check('import m = require("mod")\nlet x = unknown', ["ESY0312", "ESE0143"])
    check('import A C, X as D} from "./left"\nlet x = unknown', ["ESY0228", "ESE0143"])
    check('let f = () => { import { A } from\n}', ["ESY0226", "ESY1024127"])
    check('import D, {} from "./left"', ["ESY10292"])
    check('import type D, {type A} from "./left"', ["ESY135857"])
    for suffix in ("", "Alias", "Forward"):
        check(f'import X from "./left{suffix}"\nimport {{ default as X }} from "./right{suffix}"', ["ESE0349"])
        check(f'import X from "./left{suffix}"\nclass X {{}}', ["ESE0349"])
    for suffix in ("", "Alias", "Forward"):
        check(f'import X from "./left{suffix}"\nimport {{ default as Y }} from "./right{suffix}"')
    check('import { A as X, A as Y } from "./left"')
    check('import X, { default as Y } from "./left"\nlet y: Y = new X()')
    check('import { default as X, default as Y } from "./left"')
    check('import { A as X, A as X } from "./left"', ["W125428"])
    check('import { A } from "./left"\nimport { A } from "./left"', ["W125428"])
    check('import { default as X, default as X } from "./left"', ["W125428"])
    repeated = 'import X from "./left"\nimport { default as X } from "./leftForward"'
    output = check(repeated, ["W125428"])
    assert "[test.ets:3:21]" in output, output
    check(repeated, [], "--ets-semantic-lint=false")
    suppressed = '// @SuppressWarnings("duplicate-import")\nimport { A, A } from "./left"'
    check(suppressed)
    check(suppressed, [], "--ets-semantic-lint=false", "--warnings-as-errors")
    check(suppressed.replace("duplicate-import", "W125428"), [], "--ets-semantic-lint=false", "--warnings-as-errors")
    check('// @SuppressWarnings("bad-name")\nclass C {}', ["W326047"], "--ets-semantic-lint=false")
    middle = "".join(f'import {{ A as B{i} }} from "./left"\n' for i in range(22))
    output = check(f'import {{ A }} from "./left"\n{middle}import {{ A }} from "./left"', ["W125428"])
    assert "[test.ets:25:10]" in output, output
    check('class C {}\nexport { C, C }', ["W0073"])
    check('class C {}\nexport { C, C as D }')
    check('export { A, A } from "./left"', ["W0073"])
    check('export { A, A as B } from "./left"')


def check_diagnostic_paths(root):
    for name in ("left", "right"):
        directory = root / name
        directory.mkdir(parents=True)
        (directory / "api.ets").write_text(f"module {name}\nexport class C {{ value: Missing }}\n")
    source = """import { C as A } from "./left/api"
import { C as B } from "./right/api"
let a = new A()
let b = new B()"""
    for options, prefix in [
        ([], str(root) + "/"),
        ([f"--ets-warnings:base-path={root}"], "["),
        (["--ets-warnings:diagnostic-format=build-system"], str(root) + "/"),
    ]:
        output = compile_source(root / "test.ets", source, *options)
        assert codes(output) == ["ESE0371", "ESE0371"], output
        for name in ("left", "right"):
            assert output.count(f"{prefix}{name}/api.ets:2:25") == 1, output


def check_export_bindings(root):
    root.mkdir()
    for module in ("left", "right"):
        (root / f"{module}.ets").write_text(f"module {module}\nexport class A {{}}\n")
    (root / "alias.ets").write_text('module alias\nexport { A as B } from "./left"\n')

    def check(name, source, expected=()):
        output = compile_source(root / f"{name}.ets", source, succeeds=all(e.startswith("W") for e in expected))
        assert codes(output) == list(expected), (source, output)
        return output

    local = 'import { A } from "./left"\nexport { A }'
    check("same", local + '\nexport { A } from "./left"', ["W0073"])
    check("different", local + '\nexport { A } from "./right"', ["ESE0362"])
    check("reverse", 'import { A } from "./left"\nexport { A } from "./right"\nexport { A }', ["ESE0362"])
    check("aliases", 'import { A as X, A as Y } from "./left"\nexport { X as A, Y as A }', ["W0073"])
    check("forward", local + '\nexport { B as A } from "./alias"', ["W0073"])
    check("differentNames", 'import { A } from "./left"\nexport { A as X, A as Y }')
    check("unknown", 'export { Unknown }', ["ESE293854"])
    check("missing", 'import { Unknown } from "./left"\nexport { Unknown }', ["ESE0356"])
    check("conflict", 'export class A {}\nexport { A } from "./left"', ["ESE0362"])
    ns = 'export * as Lib from "./left"'
    check("sameNS", ns + "\n" + ns, ["W0073"])
    check("otherNS", ns + '\nexport * as Lib from "./right"', ["ESE0362"])
    check("nested", 'namespace N { class C {} export { C } }\nlet value = new N.C()')
    check("direct", "export class C {}\nexport { C }", ["W0073"])
    check("nestedDirect", "namespace N { export class C {} export { C } }", ["W0073"])
    check("nestedConflict", "namespace N { export class C {} class D {} export { D as C } }", ["ESY328818"])
    check("nestedDefault", "namespace N { class C {} export { C as default } }", ["ESY328818"])
    check("nestedRename", "namespace N { export { default as C } }", ["ESY328818"])
    check("both", "export default class C {}\nexport { C }")
    check("bothList", "class C {}\nexport type { C, C as default }")
    check("distinct", 'export default class A {}\nexport { A } from "./left"')
    check("broken", 'export { A as , B as } from "./left"', ["ESY0112", "ESY0112"])
    for module in ("first", "second"):
        (root / f"{module}.ets").write_text(f"module {module}\n{ns}\n")
    check("star", 'export * from "./first"\nexport * from "./second"')
    (root / "annotation.ets").write_text("module annotation\nexport @interface Anno {}\n")
    check("annotationAlias", 'export { Anno as Other } from "./annotation"', ["ESE0357"])
    check("annotationName", 'export { Anno } from "./annotation"')
    check("noAlias", 'export { default as } from "./left"', ["ESY0112"])
    check("noAs", 'export { default X } from "./left"', ["ESY0095"])
    check("noTarget", "export { A as }", ["ESY0112"])
    check("noConstantAlias", "export { 1 }", ["ESY0095"])
    check("wrongConstantAlias", "export { 1 as Foo }", ["ESY0228"])
    check("twoDefaults", "class A {}\nexport { A as default, A as default }", ["ESY0005"])
    check("threeDefaults", "export default 1; export default 2; export default 3", ["ESE0374", "ESE0374"])
    missing = check("missingDefault", 'export { default } from "./left"', ["ESE0361"])
    assert "'default'" in missing and "gensym" not in missing, missing


def check_export_clients(root):
    def check(name, source, imports, missing=None):
        directory = root / name
        directory.mkdir(parents=True)
        (directory / "origin.ets").write_text("module origin\nexport default class C {}\nexport class A {}\n")
        declaration = directory / "api.d.ets"
        output = compile_source(directory / "lib.ets", source, "--generate-decl:enabled",
                                f"--generate-decl:path={declaration}", succeeds=True, module="lib")
        assert not codes(output), output
        assert "gensym" not in declaration.read_text(), declaration.read_text()
        for target in ("lib", "api"):
            client = directory / f"client_{target}.ets"
            output = compile_source(client, imports.replace("TARGET", target), succeeds=True)
            assert not codes(output), output
            if missing:
                output = compile_source(directory / f"missing_{target}.ets", f'import {{ D }} from "./{target}"')
                assert codes(output) == [missing], output

    both = 'import First, { D } from "./TARGET"\nlet a = new First()\nlet b = new D()'
    default = 'import First from "./TARGET"\nlet a = new First()'
    check("both", "export default class D {}\nexport { D }", both)
    check("mixed", "class D {}\nexport { D, D as default }", both)
    check("imported", 'import { A as D } from "./origin"\nexport default D', default, "ESE0356")
    check("local", "class D {}\nexport default D", default, "ESE0353")
    check("forward", 'export { default, A as D } from "./origin"', both)
    check("renamed", 'export { default as D } from "./origin"', 'import { D } from "./TARGET"\nlet a = new D()')
    check("constant", 'export default 5', 'import five from "./TARGET"\nlet n: int = five')
    for file, statement, expected in [
        ("impl.ets", "export default const: int", "ESY0224"),
        ("ordinary.d.ets", "export const: int", "ESY0224"),
        ("nested.d.ets", "namespace N { export default const: int }", "ESY0224"),
        ("init.d.ets", "export default const: int = 1", "ESY125125"),
        ("list.d.ets", "export default const: int, n: int", "ESE0374"),
        ("type.d.ets", "export default const: ;", "ESY0138"),
    ]:
        output = compile_source(root / file, statement)
        assert codes(output) == [expected] and "gensym" not in output, output
    check("different", 'export default function foo(): int { return 7 }\n'
          'let msg: string = "hello"\nexport { msg as foo }',
          'import f, { foo } from "./TARGET"\nlet text: string = foo\nlet action: int = f()')
    check("namespace", 'import * as Api from "./origin"\nexport { Api }',
          'import { Api } from "./TARGET"\nlet a = new Api.A()')
    check("namespaceAlias", 'import * as Other from "./origin"\nexport { Other as Api }',
          'import * as C from "./TARGET"\nlet a = new C.Api.A()')


def check_initializer_throws(root):
    def check(name, body, expected=()):
        source = "namespace NS { static { " + body + " } }"
        output = compile_source(root / f"{name}.ets", source, succeeds=all(e.startswith("W") for e in expected))
        assert codes(output) == list(expected), (body, output)

    check("closure", "let f = (): void => { throw new Error() }")
    check("catch", "try { try {} catch (e) { throw new Error() } } catch (x) {}")
    check("finally", "try { try {} finally { throw new Error() } } catch (x) {}", ["W0021"])
    check("direct", "throw new Error()", ["ESE293855"])
    check("rethrow", "try { throw new Error() } catch (e) { throw e }", ["ESE293855"])
    check("invalid", "throw 42", ["ESE0205"])
    check("missing", "throw missing", ["ESE0143"])


def check_alias_warnings(root):
    source = """type C = int
type Id<T> = T
type Pair<A, B> = int
type Nested<T> = Array<Id<T>>
type Bound<T, U extends T> = U
type Fallback<T, U = T> = U
"""
    output = compile_source(root / "alias.ets", source, "--ets-warnings", succeeds=True)
    assert codes(output) == ["W0009", "W0009"] and "'A'" in output and "'B'" in output, output
    output = compile_source(root / "off.ets", source, "--ets-warnings", "--ets-semantic-lint=false", succeeds=True)
    assert not codes(output), output
    suppressed = '// @SuppressWarnings("unused-alias-parameter")\ntype Alias<T> = int'
    for flags in ([], ["--ets-warnings"], ["--ets-warnings", "--ets-semantic-lint=false"]):
        output = compile_source(root / "suppressed.ets", suppressed, *flags, "--warnings-as-errors", succeeds=True)
        assert not codes(output), output
    output = compile_source(root / "bad.ets", "type C = Missing", "--ets-warnings")
    assert codes(output) == ["ESE0371"], output


def check_index_and_fragment_syntax(root):
    compile_source(root / "index.d.ets", """
interface I { [value: string]: int }
class C { [value: number]: string }
class Flags { [key: boolean]: string }
type Key = boolean
interface Lookup { [key: Key]: string }
interface Named { [key: std.core.String]: string }
""", succeeds=True)
    compile_source(root / "shadowed_index.d.ets", """
class void {}
interface Values { [value: int]: void }
""", succeeds=True)
    output = compile_source(root / "missing_key.d.ets", "interface I { [k: Missing]: string }")
    assert codes(output) == ["ESE0371"] and "[missing_key.d.ets:2:19]" in output, output
    output = compile_source(root / "duplicate.d.ets", """
class C {
    [index: number]: string
    [index: string]: string
}
""")
    assert codes(output) == ["ESY0326"] and "[duplicate.d.ets:5:5]" in output, output
    output = compile_source(root / "bodies.d.ets", """
class C { f(): void {} }
interface I { f(): void {} }
function g(): void {}
""")
    assert codes(output) == ["ESY0331"] * 3, output
    output = compile_source(root / "this.ets", """
class C<T> {
    f(v: Object): boolean { return v instanceof this }
    g(v: Object): boolean { return v instanceof this.field }
}
""")
    assert codes(output) == ["ESY0130", "ESY0130"], output
    for declaration in (
        "export overload read { one, two }",
        "overload read { one, two }",
        "class C { static overload read { one, two } }",
        "namespace N { overload read { one, two } }",
        "interface I { overload read { one, two } }",
    ):
        output = compile_source(root / "obsolete.ets", declaration + '\nlet later: int = "wrong"')
        assert codes(output) == ["ESY496052", "ESE0318"], output
    compile_source(root / "ordinary.ets", """
function overload(x: int): int { return x }
class C { overload: int = overload(0) }
""", succeeds=True)
    for bad in (
        "class C { @@[N1] }",
        "class C<@@E1> {}",
        "function f(@@[E1]): void {}",
        "function f(): void { f(@@[E1]); }",
        "interface I { @@[N1] }",
        "function f(): void { @@[S1] }",
    ):
        output = compile_source(root / "invalid.ets", bad + '\nlet later: int = "wrong"')
        assert "Unexpected token '@@'." in output and codes(output)[-1] == "ESE0318", (bad, output)
        assert "placeholder" not in output and "insert" not in output, (bad, output)


def check_invalid_declarations(root):
    for name in ("$_set(i: int, v: int)", "$_iterator()"):
        explicit = compile_source(root / "explicit.ets", f"class C {{ {name}: Missing {{ throw new Error() }} }}")
        inferred = compile_source(root / "inferred.ets", f"class C {{ {name} {{ return missing() }} }}")
        assert codes(explicit) == ["ESE0371"], explicit
        assert codes(inferred) == ["ESE0143"], inferred

    output = compile_source(root / "receiver.ets", "function f(this: Missing): void {}")
    assert codes(output) == ["ESE0371"], output
    output = compile_source(root / "rules.ets", """
enum Fruit { APPLE }
function f(this: Fruit): void {}
class C {
    $_set(i: int, v: int): int { return 1 }
    $_iterator(): int { return 1 }
}
""")
    assert codes(output) == ["ESE0082", "ESE0094", "ESE0096"], output
    output = compile_source(root / "abstract.ets", "class C { abstract read(): int }")
    assert codes(output) == ["ESE0019"] and "'read'" in output, output
    output = compile_source(root / "contract.ets", """
abstract class A { abstract read(): int }
class C extends A {}
""")
    assert codes(output) == ["ESE0190"], output


def check_modifiers(root):
    for line, col in (("async function f(): Promise<void>\nfunction g(): void", 1),
                      ("export async function f(): Promise<void>", 8),
                      ("class A { async f(): Promise<void>; g(): void }", 11)):
        output = compile_source(root / "ambient.d.ets", line)
        assert codes(output) == ["ESY0106"] and f"[ambient.d.ets:2:{col}]" in output, output
    for modifiers in ("async native static", "native async final"):
        output = compile_source(root / "modifiers.ets", f"class C {{ {modifiers} f(): Promise<void> }}")
        assert codes(output) == ["ESY0116"], output


def check_assignment_targets(root):
    output = compile_source(root / "top.ets", "function foo(x: int): void { this.x = x; }")
    assert codes(output) == ["ESE0203"], output
    for left, op in (("1", "="), ("a.n + 1", "="), ("a?.n", "+="), ("(a as A)", "="),
                     ("a.f()", "*="), ("{n: 1}", "="), ("{n}", "=")):
        output = compile_source(root / "bad.ets", f"""
class A {{ n: int = 0; f(): int {{ return 1 }} }}
function g(a: A, n: int): void {{ let x = {left} {op} missing }}
""")
        assert codes(output) == ["ESY0072", "ESE0143"] and "missing" in output, (left, output)
    output = compile_source(root / "both.ets", "function f():void { missing() = other() }")
    assert codes(output) == ["ESE0143", "ESY0072", "ESE0143"], output
    compile_source(root / "valid.ets", """
class A { n: int = 0 }
function f(a: A, n: int): void { [n] = [1]; n += 1; a.n = n }
""", succeeds=True)


def check_token_recovery(root):
    for statement, error in (
        ("type F = (x: int): int", "ESY0230"),
        ("type F = (x: int);", "ESY0230"),
        ("type F = (x: int) int", "ESY0230"),
        ("let a: int[ = [2, 3]", "ESY0230"),
        ("type F<T> = FixedArray<out T>", "ESY0098"),
        ("type F<T> = FixedArray<FixedArray<in T>>", "ESY0098"),
        ("class A<T> {} let a = new A<out int>()", "ESY0098"),
        ("class A<T> {} let a = new A<in int>()", "ESY0098"),
        ("type F<T> = FixedArray<Object T>", "ESY0230"),
        ("let x: FixedArray<...number>", "ESY0138"),
        ('enum B Red = "x", Green = "y" }', "ESY0230"),
        ("enum B: int Red = 1, Blue = 2 }", "ESY0230"),
        ("enum B ( Red = 1, Blue = 2 }", "ESY0230"),
        ("enum B { Red, Red }", "ESE0351"),
        ("let a: 8 as number = 8 as number", "ESY0138"),
        ("type A<T, K> = T[K]", "ESY49888"),
        ("type A<T> = T[0]", "ESY49888"),
        ('type A<T> = T["key"]', "ESY49888"),
        ("let a: int[] = [1 2, 3]", "ESY0229"),
        ("function f(a:int b:int):void {}", "ESY0229"),
        ("function f(x:int):void {} f(,1)", "ESY0227"),
        ("function f(x:int,y:int):void {} f(1,,2)", "ESY0227"),
        ("function f(x:int,y:int):void {} f(1 2)", "ESY0229"),
        ("let n = new Long(0xABCDEFGH)", "ESY0227"),
        ("function f(x:boolean):void {} f('x' instanceof 1)", "ESY0138"),
    ):
        output = compile_source(root / "bad.ets", statement + "\nfunction later():int { return unknown; }")
        assert codes(output) == [error, "ESE0143"] and "unknown" in output, (statement, output)
        if statement.endswith(": int"):
            assert "Expected '=>', got ':'." in output, output
    for declaration in ("class C<1,2> {}", "function f<1,2>():void {}", "interface I<1,2> {}",
                        "type Alias<1,2> = int"):
        output = compile_source(root / "params.ets", declaration)
        assert codes(output) == ["ESY0224", "ESY0224"] and "*ERROR_" not in output, output
    output = compile_source(root / "params.ets", "class C<1,T,T,2> { x: Missing; }")
    assert codes(output) == ["ESY0224", "ESE0182", "ESY0224", "ESE0371"], output
    assert "Duplicate type parameter 'T'." in output and "*ERROR_" not in output, output
    for members in ("3, 5, Z", "3 = 1, 5 = 2, Z", "= 1, = 2, Z", ", , Z"):
        output = compile_source(root / "enum.ets", f"enum E {{ {members} }}")
        assert codes(output) == ["ESY0224", "ESY0224"] and "*ERROR_" not in output, output
    compile_source(root / "ok.ets", """
class out {}
class A<T> {}
let a = new A<out>()
type F = (x: int) => int
function call(f: F, arg: int): int { return f(arg) }
function test(): int { return call((x: int) => x, 1,) }
""", succeeds=True)


def check_member_warnings(root):
    source = """
class Counter {
    get value(): int { return ++this.value; }
    set value(v: int) { this.value += v; }
    static get count(): int { return Counter.count; }
}
function wait<T extends Promise<int>>(p: T): int { return p.awaitSync(); }
interface I { name: string; }
function make(): I { return { "name": "one" }; }
"""
    output = compile_source(root / "warn.ets", source, succeeds=True)
    assert codes(output) == ["W0023", "W0024", "W0023", "W0067", "W98268"], output
    output = compile_source(root / "off.ets", source, "--ets-semantic-lint=false",
                            "--warnings-as-errors", succeeds=True)
    assert not codes(output), output
    compile_source(root / "valid.ets", """
class A {
    awaitSync(): int { return 1; }
    get value(): int { return this.awaitSync(); }
}
class B extends A {
    override get value(): int { return super.value + new A().value; }
}
function make(): Map<string, int> { return { "name": 1 }; }
""", "--warnings-as-errors", succeeds=True)

    suppressed = """
class A {}
class B extends A {}
class C {
    f(a: A): void {}
    // @SuppressWarnings("unreachable-overload")
    f(b: B): void {}
    // @SuppressWarnings("W0023")
    get x(): int { return this.x; }
    // @SuppressWarnings("recursive-setter")
    set x(v: int) { this.x = v; }
}
// @SuppressWarnings("await-sync")
function wait(p: Promise<int>): int { return p.awaitSync(); }
interface I { name: string; }
// @SuppressWarnings("string-property-name")
function make(): I { return { "name": "one" }; }
"""
    for mode in ("true", "false"):
        compile_source(root / "suppressed.ets", suppressed, f"--ets-semantic-lint={mode}",
                       "--warnings-as-errors", succeeds=True)


def check_failed_argument_type(root):
    for call, extra in (("f(a, 1)", []), ("f(a, missing)", ["ESE0143"]), ("f(a)", ["ESE0124"]),
                        ("unknown(a, 1)", ["ESE0143"])):
        output = compile_source(root / "failed.ets", f"""
function f<T>(x: T, y: T): void {{}}
function use(a: Missing): void {{ {call} }}
""")
        assert codes(output) == ["ESE0371", *extra], (call, output)
    output = compile_source(root / "invalid.ets", """
class A<T> {}
function g(x: A<int>): void {
    let dst: A<out int> = x
    arktest.assertEQ(dst, x)
}
""")
    assert codes(output) == ["ESY0098"], output


def check_overload_warnings(root):
    for earlier in ("private", "protected", "public"):
        for member in ("constructor", "f"):
            use = "new C(b)" if member == "constructor" else "new C().f(b)"
            source = f"""
class A {{}}
class B extends A {{}}
class C {{
    {earlier} {member}(a: A) {{}}
    public {member}(b: B) {{}}
}}
function test(b: B): void {{ {use} }}
"""
            flags = [] if earlier == "public" else ["--warnings-as-errors"]
            output = compile_source(root / "overloads.ets", source, *flags, succeeds=True)
            assert codes(output) == (["W2323"] if earlier == "public" else []), (source, output)
            output = compile_source(root / "off.ets", source, "--ets-semantic-lint=false", succeeds=True)
            assert not codes(output), output
    output = compile_source(root / "tuple.ets", """
class C {
    f(...values: int[]): void {}
    f(...values: [string]): void {}
}
""", succeeds=True)
    assert not codes(output), output


def check_operators(root):
    for result, body, expected in (("", "a.missing + 1", ["ESE0087"]),
                                   (": int", "a.missing + 1", ["ESE0087"]),
                                   ("", "1", ["W2323"])):
        output = compile_source(root / "overloads.ets", f"""
class A {{}}
class B extends A {{}}
class C {{
    f(a: A){result} {{ return {body} }}
    f(b: B) {{ return 2 }}
}}
""", succeeds=body == "1")
        assert codes(output) == expected, output

    for flags in (["--exit-after-phase=CheckerPhase"], []):
        def reject(statement, *expected):
            source = f"function f(u: int|string): void {{ {statement} }}"
            output = compile_source(root / "op.ets", source, *flags)
            assert codes(output) == list(expected), (statement, output)
            return output

        for statement in ('let a: int = 2; a **= false', 'let a: boolean = true; a **= 2',
                          'let a: string = "s"; a **= 2', 'let a: double = 4; a **= "s"'):
            reject(statement, "ESE295768")
        for statement in ('let a: boolean = missing * "s"', 'let a: int = missing + "s"',
                          'let a: string = 2 << missing', 'let a: string = false || missing',
                          'let a = missing + 2; a.foo()', 'let a: int = 2; (a *= missing).foo()',
                          'let a: int = 2; (a = missing).foo()'):
            reject(statement, "ESE0143")
        reject("let a: string = missing << other", "ESE0143", "ESE0143")
        reject("let a: string = missing << 2; let b: string = 3", "ESE0143", "ESE0318")
        output = reject("let a = u << 1", "ESE0105")
        assert "'<<'" in output and "Int|String" in output, output

    compile_source(root / "valid.ets", "function f(): void { let a: double = 3; a **= 2 }", succeeds=True)


def check_field_types(root):
    for modifier in ("", "override ", "readonly ", "protected ", "private "):
        output = compile_source(root / "redeclare.ets", f"""
class A<T> {{ public x: T; constructor(v: T) {{ this.x = v }} }}
class B extends A<int> {{ constructor() {{ super(1) }} }}
class C extends B {{ {modifier}x: int = 2 }}
""")
        assert codes(output) == ["ESE1357366"] and "inherited from 'A'" in output, output
    compile_source(root / "static.ets", """
class A { static x: int = 1 }
class B extends A { static x: int = 2 }
""", succeeds=True)
    compile_source(root / "private.ets", """
class A { private x: int = 1 }
class B extends A { x: int = 2 }
""", succeeds=True)
    output = compile_source(root / "rename.ets", "namespace N { class C {} export { C as X } }")
    assert codes(output) == ["ESY328818"], output
    output = compile_source(root / "nested.ets", "namespace N { namespace Inner {} class C {} export { C as X } }")
    assert codes(output) == ["ESY328818"], output
    compile_source(root / "names.ets", """
namespace N { class C {} export { C } }
let n = new N.C()
class K {}
export { K as X }
""", succeeds=True)

    for declaration, expected in (("int = 1", ["ESE0337"]), ('string = "s"', ["ESE0319", "ESE0337"])):
        output = compile_source(root / "readonly.ets", f"""
interface I {{ x: int }}
class C implements I {{ readonly x: {declaration} }}
""")
        assert codes(output) == expected, output
    output = compile_source(root / "inherited.ets", """
interface I { x: int }
class Base { readonly x: int = 1 }
class C extends Base implements I {}
""")
    assert codes(output) == ["ESE0337"], output
    for base, derived, code in (("int", "Missing", "ESE0371"), ("Missing", "int", "ESE0371"),
                                ("int", "string", "ESE0319")):
        output = compile_source(root / "property.ets", f"""
interface I {{ x: {base} }}
interface J extends I {{ x: {derived} }}
""")
        assert codes(output) == [code], output
    output = compile_source(root / "getter.ets", """
interface I { readonly x: int }
interface J extends I { readonly x: string }
""")
    assert codes(output) == ["ESE985118"], output

    for field_type, value in (("int", "1"), ("string", '"s"')):
        output = compile_source(root / "wrong.ets", f"""
interface I<T> {{ readonly x?: T }}
class C implements I<string> {{ readonly x: {field_type} = {value} }}
""")
        assert codes(output) == ["W1030304", "ESE0319"] and "String|undefined" in output, output
    compile_source(root / "right.ets", """
interface I<T> { readonly x?: T }
class C implements I<string> { readonly x: string | undefined = "s" }
""", succeeds=True)
    output = compile_source(root / "missing.ets", """
interface I { readonly x: Missing }
class C implements I { readonly x: string = "s" }
""")
    assert codes(output) == ["ESE0371"], output


def check_recovery_dumps(root):
    options = ["--dump-ast", "--dump-ets-src-before-phases=CheckerPhase"]
    for source, code, kind, comment in (("let x: int = new int[2]", "ESY63526", "ErrorIdentifier", "missing identifier"),
                                        ("let x: = 3", "ESY0138", "ErrorType", "missing type")):
        output = compile_source(root / "invalid.ets", f"function f(): void {{ {source} }}", *options)
        assert codes(output) == [code], output
        assert f'"{kind}"' in output and f"/* {comment} */" in output, output

    # A user string with the same spelling as a recovery marker must survive both dumps.
    source = root / "valid.ets"
    source.write_text('module sample\nfunction f(): void { let s: string = "*ERROR_LITERAL* *ERROR_TYPE*" }\n')
    result = subprocess.run([compiler, "--extension=ets", f"--arktsconfig={config}", *options,
                             f"--output={source.with_suffix('.abc')}", source], capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.count("*ERROR_LITERAL* *ERROR_TYPE*") == 2, result.stdout


def check_array_creation(root):
    compile_source(root / "valid.ets", "let xs: Array<int> = new int[2](0)", succeeds=True)
    for expr, code in (("new int[2]", "ESY63526"), ("new int[2][3]", "ESY97506"),
                       ("new int[2][3](0)", "ESY97506")):
        output = compile_source(root / "array.ets", f"let xs: Array<int> = {expr}\nlet y: int = missing")
        assert codes(output) == [code, "ESE0143"], output
        assert "missing" in output, output


def check_suggest_final(root):
    def check(source, expected):
        output = compile_source(root / "final.ets", source, "--ets-warnings:enable=ets-suggest-final",
                                succeeds=True)
        assert codes(output) == expected, output
        return output

    for source in (
        "export class API { f(): void {} }",
        "export default class API { f(): void {} }",
        "class API { f(): void {} }\nexport default API",
        "class API { f(): void {} }\nexport { API as Public }",
    ):
        check(source, [])
    check("class A { private f(): void {} static g(): void {} }", ["W0001"])
    check("""class A { f(): void {} }
final class B extends A { override f(): void {} }
class E { f(): void {} }""", ["W0001", "W0002"])
    check('// @SuppressWarnings("suggest-final-class", "suggest-final-method")\nclass A { f(): void {} }', [])
    check('// ETSNOLINT-NEXTLINE(ets-suggest-final)\nclass A {}', ["W0001"])
    output = check("""class Base<T> {
    f(x: T): void {}
    other(): void {}
}
final class Child extends Base<int> { override f(x: int): void {} }""", ["W0002"])
    assert "[final.ets:4:5]" in output, output
    check("""class A { f(): void {} }
type Parent = A
final class B extends Parent { override f(): void {} }""", [])


def check_verifier_diagnostics(root):
    # Before unboxing, methods still have overload sets as their types.
    source = "class A { run(x: int): int { return x } }\nfunction main(): void { new A().run(2) }"
    compile_source(root / "method.ets", source, "--ast-verifier:phases=each", succeeds=True)

    # A parameter's name, type and default each keep their own source range.
    # Check after every lowering, including generated lambda methods.
    source = """namespace Q { export class Item {} }
namespace Q { export function echo(x: Item): Item { return x } }
class Box { x: int = 3 }
interface I { read(s: string): int }
type A = int[]
function read(this: Box, n: int = 3): int { return n }
function sum(...xs: int[]): int {
    let values: A = xs
    let total: int = 0
    let id = (x: int): int => x
    for (let x: int of values) { total += id(x) }
    return total
}"""
    compile_source(root / "bindings.ets", source, "--ast-verifier:phases=each",
                   "--ast-verifier:errors=EveryChildInParentRange", succeeds=True)


def check_pattern_declarations(root):
    for declaration, expected in (
        ("let [a, b]: Missing = [1, 2]", ["ESE0371"]),
        ("let []: Missing = [1, 2]", ["ESE0371"]),
        ("let [a, b]: string[] = [1, 2]", ["ESE0227", "ESE0227"]),
        ("let [a, b]: int[] = 1", ["ESE0318"]),
        ("let [a, b]: [int] = [1]", ["ESE1181350"]),
        ("let [a, b]: int = 1", ["ESE324680"]),
        ("let [a, b]: int[] = missing()", ["ESE0143"]),
        ("let [a, a] = [1, 2]", ["ESE0351"]),
    ):
        for source in (declaration, f"function f(): void {{ {declaration} }}"):
            output = compile_source(root / "pattern.ets", source)
            assert codes(output) == expected, (source, output)
            assert "gensym" not in output, output

    cycle = compile_source(root / "cycle.ets", "let [a, b] = [a, 1]")
    assert codes(cycle) == ["ESE0308"] and "involving 'a'" in cycle, cycle

    source = """type Pair = [int, string]
let [a, b]: Pair = [1, "b"]
let [step, text]: [(n: int) => int, string] = [(n) => n + a, b]
function f(): int {
    let [c, d]: int[] = [step(a), 2]
    return c + d
}"""
    compile_source(root / "context.ets", source, "--ast-verifier:phases=each",
                   "--ast-verifier:errors=EveryChildInParentRange", succeeds=True)


def check_diagnostic_wording(root):
    def reject(name, source, code, message):
        output = compile_source(root / name, source)
        assert codes(output) == [code], (name, output)
        assert output.rstrip().endswith(f"{code}: {message}"), (name, output)

    output = compile_source(root / "keyword.ets", 'function undefined() { return 1 }\nlet independent: int = "wrong"')
    assert output.splitlines() == [
        "[keyword.ets:2:10] Syntax error ESY0316: The keyword 'undefined' cannot be used as an identifier.",
        "[keyword.ets:3:24] Semantic error ESE0318: Type 'String' is not assignable to type 'Int'.",
    ], output

    for modifiers in ("async native", "native async"):
        reject("modifiers.ets", f"{modifiers} function f(): Promise<void>;", "ESY0116",
               "A function or method cannot be both 'async' and 'native'.")
    reject("duplicate.ets", "native native function f(): int;", "ESY0115", "Duplicate modifier 'native'.")
    reject("bad_native.ets", "native class Bad {}", "ESY0203",
           "At the top level, 'native' applies only to functions, getters and setters.")
    reject("self_export.ets", 'export { x } from "./self_export"',
           "ESY175127", "A module cannot import, re-export or explicitly initialize itself.")
    reject("self_import.ets", 'import { x } from "./self_import"',
           "ESY175127", "A module cannot import, re-export or explicitly initialize itself.")
    reject("static.ets", "class A<T> { static { let x: A<T> = new A<T>() } }",
           "ESE170021", "A static member cannot use the enclosing type parameter 'T'.")
    reject("object.ets", "let x: Object = { a: 1 }",
           "ESE115343", "A nonempty object literal requires a more specific type than 'Object'.")
    reject("index.ets", 'let a = [1, 2]\nlet b = a["key"]',
           "ESE0046", "Index has type 'String'. Expected 'Int'.")
    reject("store.ets", 'let a = [1, 2]\na[0] = "x"',
           "ESE0046", "Assigned value has type 'String'. Expected 'Int'.")
    reject("fill.ets", 'let a = new int[1]("x")',
           "ESE0046", "Array initializer has type 'String'. Expected 'Int'.")
    reject("dimension.ets", 'let a = new int["x"](0)',
           "ESE0046", "Array length has type 'String'. Expected 'Int'.")
    compile_source(root / "provider.ets", "export default 1", succeeds=True, module="provider")
    reject("consumer.ets", 'import { default as local } from "./provider"\nfunction f() { local = 2 }',
           "ESE4001", "Cannot assign to constant 'local'.")
    for index, aliases in enumerate(("type A = A", "type A = B\ntype B = A")):
        reject(f"cyclic_base{index}.ets", aliases + "\nclass Derived extends A {}",
               "ESE0311", "A type alias cannot depend on itself.")
    reject("alias.ets", "type A<T> = T[]\nlet a: A<int, string> = []",
           "ESE0274", "Expected 1 type argument for this type alias, got 2.")
    reject("defaults.ets", "type B<T, U = int> = [T, U]\nlet b: B<int, int, int> = [1, 2]",
           "ESE0274", "Expected 1 to 2 type arguments for this type alias, got 3.")
    reject("argument.ets", "interface I {}\nfunction f(x: Object): void {}\nf(I)",
           "ESE0122", "Cannot pass a type name as an argument.")
    reject("member.ets", "interface I { bar():int; bar:int }",
           "ESE0351", "The name 'bar' is already declared in this scope.")
    reject("map.ets", "let m: Map<string, int> = { 'x': 'no' }",
           "ESE0046", "Map value has type 'String'. Expected 'Int'.")
    reject("constructor.ets", "let a = new Array<int>('5')",
           "ESE0046", "Argument 1 has type 'String'. Expected 'Int'.")
    reject("length.ets", "let a = new Array<int>('5', (i: int) => i)",
           "ESE0046", "Array length has type 'String'. Expected 'Int'.")
    reject("initializer.ets", "function f(x: int = , y: int = 0): int {return y}",
           "ESY0128", "Expected a default value after '='.")
    for i, body in enumerate(("42", "{ return 42 }", "value()", "{ return value() }")):
        reject(f"void{i}.ets", f"function value(): int {{ return 42 }}\nlet f = (): void => {body}",
               "ESE0091", "Cannot return a value of type 'Int' where 'undefined' is required.")
    for name, signature in (
        ("interface.ets", "interface I { f(x: int = 1): int }"),
        ("abstract.ets", "abstract class A { abstract f(x: int = 1): int }"),
        ("native.ets", "native function f(x: int = 1): int"),
        ("interface.d.ets", "interface I { f(x: int = missing()): int }"),
        ("default.d.ets", "interface I { default f(x: int = 1): int }"),
    ):
        reject(name, signature, "ESY0328", "Only a function or constructor implementation can specify default parameter values.")
    for i, clause in enumerate(("export default 42", "export default (x)", "export { (42) as default }",
                                "export default ((): int => 42)()")):
        reject(f"expression{i}.d.ets", f"const x: int; {clause}",
               "ESY0410", "A declaration file cannot export an expression as its default value.")
    for suffix in ("ets", "d.ets"):
        for separator in ("=", ":"):
            reject(f"annotation.{suffix}", f"@interface A {{ n: int {separator} 1 }}",
                   "ESY0411", "Annotation field 'n' cannot have a default value.")
    reject("required.ets", "@interface A { n: int }\n@A class C {}",
           "ESE0044", "Missing required annotation field 'n'.")
    reject("positional.ets", '@interface A { n: int; b: boolean }\n@A("x") class C {}',
           "ESE0043", "Annotation 'A' requires values for multiple fields.")
    output = compile_source(root / "annotation_receiver.d.ets", """
@interface A { n: int }
@A({n: this.x})
function f(): void;
""")
    assert "ESE0203" in codes(output) and "W0010" not in codes(output), output
    extension = "function bar<T>(this: T): T { return this }\n"
    reject("unbound.ets", extension + "function main() { let f = bar }",
           "ESE655063", "Generic function 'bar' requires explicit type arguments when used as a value.")
    compile_source(root / "specialized.ets", extension + "function main() { let f = bar<int> }", succeeds=True)
    reject("extension_argument.ets", extension + "function take(f: Any) {}\n"
           "function main() { let x: int = 5; take(x.bar<int>) }",
           "ESE0087", "Property 'bar' does not exist on type 'Int'.")
    for kind, params in (
        ("self", "y: int = y"),
        ("defaulted", "x: int = y, y: int = 1"),
        ("optional", "x: int = y ?? 0, y?: int"),
        ("rest", "x: int = y.length, ...y: int[]"),
        ("captured", "x: () => int = (): int => y ?? 0, y?: int"),
    ):
        reject(f"default_{kind}.ets", f"const y: int = 1\nfunction f({params}) {{}}",
               "ESE0365", "Variable 'y' is accessed before initialization.")
    reject("unresolved.ets", "let x = delete", "ESE0143", "Cannot resolve name 'delete'.")
    compile_source(root / "declared.ets", "function delete(): int { return 7 } let x = delete()", succeeds=True)
    for name, clause in (("subinterface", "interface B extends"), ("implements", "class B implements")):
        reject(f"{name}.ets", f"interface A<T> {{}} {clause} A<? super Boolean> {{}}",
               "ESY0138", "Expected a type.")
    reject("flags.ets", "class A { static override x: int = 0 }",
           "ESY69198", "A static member cannot use 'override'.")
    reject("index.d.ets", "class A { [index]: string }",
           "ESY0017", "Expected ':' and an index type after the index name.")
    for name, argument in (("named", "{ value: g() }"), ("positional", "g()")):
        reject(f"{name}.ets", "@interface A { value: string }\nfunction g(): string {return 'a'}\n"
               f"@A({argument}) class C {{}}", "ESY0027", "This expression is not allowed as an annotation value.")

    # A nested parameter type must leave the enclosing parameter rules intact.
    for depth, parameter in enumerate(("int", "(x: int) => void", "(g: (x: int) => void) => void")):
        params = f"(f: {parameter}, y: int = 1)"
        reject(f"type{depth}.ets", f"type F = {params} => void", "ESY0133",
               "A function type cannot specify a default parameter value.")
        compile_source(root / f"decl{depth}.ets", f"function g{params}: void {{}}", succeeds=True)


def check_distinct_diagnostics(root):
    # Check the whole diagnostic list. Matching a single expected line misses cascades.
    for name, source, expected in [
        ("empty_loop", "function f() { for () { break } }", ["ESY0228"]),
        ("missing_semicolon", "function f() { for (let i=0; i<5) { break }\nlet x: string = 1 }",
         ["ESY0230", "ESE0318"]),
        ("condition", "function f() { for (let i=0; i>0, i<1; i++) {} }", ["ESY0227"]),
        ("switch_end", "function f(x: int) { switch (x] { case 1: break } }", ["ESY0230"]),
        ("missing_binding", "function f() { try {} catch {} }", ["ESY0230"]),
        ("repeated_parameter", "function f(int: int, int: int): void {}", ["ESE0351"]),
        ("repeated_rest", "function f(string: String, ...string: String[]): void {}", ["ESE0351"]),
        ("catch_binding", "function f(): void { try {} catch (string) { let string: int = 0 } }", ["ESE0351"]),
        ("unsupported_var", "function f(): void { var item: int = 1 }", ["ESY0297"]),
        ("unfinished_do", "function f() { do {} }", ["ESY0228"]),
        ("class_body", "class C", ["ESY0230"]),
        ("implements_body", "interface I {}\nclass C implements I", ["ESY0230"]),
        ("implements_bracket", "interface I {}\nclass C implements I [}", ["ESY0230"]),
        ("implements_semicolon", "interface I {}\nclass C implements I; {}", ["ESY0227"]),
        ("extends_comma", "interface A {}\ninterface B {}\ninterface C extends A B {}", ["ESY0228"]),
        ("interface_body", "interface I", ["ESY0228"]),
        ("interface_methods", "interface I { f(): void; g(): void }\nfunction use(i: I) { i.g() }", []),
        ("method_separator", "interface I { f(): void g(): void }", ["ESY0227"]),
        ("method_tail", "interface I { f(): int throws { return 1 }; g(): void }", ["ESY0227"]),
        ("computed", "let x: Map<string, int> = { [this.a.b]: 1 }", ["ESY0016"]),
        ("character", "const a = c'\nconst b = 1", ["ESY0077"]),
        ("string", 'const a = "bad\nconst b: string = 1', ["ESY0265", "ESE0318"]),
        ("enum_name", 'class C { name: string = "a" }\nenum C { FIRST, SECOND }\n'
                      'function read(x: C): string { return x.name }', ["ESE0369"]),
        ("method", "class A { static final run() {} }", ["ESE0048"]),
        ("comparison", "function f(x: string, c: char) { let a = x >= c; a.b() }", ["ESE0105"]),
        ("constant_comparison", """function f() { let a = "a" >= c'a'; a.b() }""", ["ESE0105"]),
        ("comparison_operand", "function f() { let a = missing == 1; a.b() }", ["ESE0143"]),
        ("bad_test", "function f(x: Object) { let a = x instanceof Missing; a.b() }", ["ESE0371"]),
        ("erased_test", "function f(x: Object) { let a = x instanceof Array<string>; a.b() }", ["ESE18871"]),
        ("bad_assignment", 'function f() { let x:int = 1; let y = (x = "a"); y.no() }', ["ESE0318"]),
        ("bad_target", "function f() { let y = (missing = 1); y.no() }", ["ESE0143"]),
        ("bad_tuple_index", "function f() { let t: [int, int] = [1, 2]; t[missing = 0] = 1 }", ["ESE0143"]),
        ("union_global", "let x: byte | short = 127", ["ESE0318"]),
        ("union_local", "function f() { let x: byte | short = 127 }", ["ESE0318"]),
        ("union_return", "function f(): byte | short { return 127 }", ["ESE0091"]),
        ("union_ambiguous", "function f(): byte | long { return 127 }", ["ESE101680"]),
        ("property_pair", "interface I { x: int; x: int }", ["ESE0351"]),
        ("method_property", "interface I { f(): int; f: int }", ["ESE0351"]),
        ("property_method", "interface I { f: int; f(): int }", ["ESE0351"]),
        ("duplicate_method", "interface I { f(): int; f(): int }", ["ESE0130"]),
        ("duplicate_global", 'let a=1; let a="x"', ["ESE0351"]),
        ("duplicate_typed", 'let a: int = 0; let a: int = "wrong"', ["ESE0351", "ESE0318"]),
        ("duplicate_type", "type A = String; let A: int = missing", ["ESE0351", "ESE0143"]),
        ("class_collision", "class A {}\nlet A = 123; A=3", ["ESE0351", "ESE395839"]),
        ("null_call", "function f() { null() }", ["ESE0002"]),
        ("nullable_call", "function f(g: (() => int) | undefined) { g() }", ["ESE0289"]),
        ("guarded_call", "function f(g: (() => int) | undefined) { if (g != undefined) g() }", []),
        ("value", "class C {}\nfunction f(x: C) {}\nf(C)", ["ESE0122"]),
        ("union_call", "class A { f(x: int) {} }\nclass B { f(x: int) {} }\n"
                       "function call(x: A | B) { x.f() }", ["ESE0124"]),
        ("defaults", "interface A { f() {} }\ninterface B { f() {} }\ninterface C { f() {} }\n"
                     "interface D extends A, B, C {}", ["W90187"]),
        ("valid_loop", "function f() { let i=0; let j=0; for (i=1,j=0; i<10; i++,j++) {} }", []),
    ]:
        output = compile_source(root / f"{name}.ets", source, succeeds=all(code.startswith("W") for code in expected))
        assert codes(output) == expected, (name, output)
        if name == "string":
            assert "[string.ets:3:" in output, output
        if name == "defaults":
            assert output.rstrip().endswith("W90187: Method 'f' is declared by interfaces 'A', 'B' and 'C'."), output


def check_keyword_roles(root):
    words = "bigint boolean byte char double float int long never number object short string void"
    for word in words.split():
        # Keep the annotation independent of the name being tested. A local
        # named int also hides the built-in type in its own annotation.
        escaped = f"\\u{ord(word[0]):04x}{word[1:]}"
        for spelling in (word, escaped):
            source = f"""class C<{spelling}> {{
    item: {word}
    constructor(value: {word}) {{ this.item = value }}
}}
class Fields {{ {spelling}: int = 42 }}
function read({spelling}: Fields): int {{ return {word}.{word} }}
enum E {{ {spelling} = 1 }}
namespace N {{ export class {spelling} {{}} }}
function create(): N.{word} {{ return new N.{word}() }}
"""
            compile_source(root / "ordinary.ets", source, succeeds=True)
            for declaration in ("class $ {}", "type $ = Int", "export type $ = Int",
                                "let $: Int = 1", "class C { $(): Int { return 42 } }"):
                compile_source(root / "declaration.ets", declaration.replace("$", spelling), succeeds=True)
        for source in (f"function f({word}: Int) {{ let x: {word} = 1 }}",
                       f"function f() {{ let {word} = 1; let x: {word} = 1 }}"):
            output = compile_source(root / "hidden.ets", source)
            assert codes(output) == ["ESE936923"], (source, output)
        output = compile_source(root / "type_as_value.ets", f"function f() {{ let x = {word} }}")
        # The runtime supplies never as a class. A class is also invalid here.
        expected = "ESE395839" if word == "never" else "ESE134683"
        assert codes(output) == [expected], (word, output)

    # A bad name must not hide the next declaration or create errors about missing bodies.
    for source in ("function f(class: int) {}", "function f(...false: FixedArray<int>) {}",
                   "class C { if: int = 0 }", "interface C { override: int }",
                   "class C { class(): int { return 1 } }"):
        output = compile_source(root / "bad_name.ets", source + "\nlet v: Missing = 1")
        assert codes(output) == ["ESY0316", "ESE0371"], (source, output)

    for statement in ("if (1) {}", "while (1) { return }", "for (let i = 0; i < 1; i++) {}", "switch (1) {}"):
        source = f"class C {{ {statement} field: Missing }}"
        output = compile_source(root / "misplaced.ets", source)
        assert codes(output) == ["ESY0227", "ESE0371"], (source, output)

    source = "let f = (...a: string[], b: string) => a[0] + b"
    output = compile_source(root / "rest.ets", source)
    assert codes(output) == ["ESY0067"], output

    for kind in ("let", "const"):
        output = compile_source(root / "bad_name.ets", f"{kind} enum = 0")
        assert codes(output) == ["ESY0316"], (kind, output)

    source = "type is = () => void\nfunction f() { let is: is = (): void => {} }"
    output = compile_source(root / "shadowed_alias.ets", source)
    assert codes(output) == ["ESE936923"], output

    for members in ("enum: int; await: int", "get enum(): int; get await(): int"):
        output = compile_source(root / "bad_members.ets", f"interface I {{ {members} }}")
        assert codes(output) == ["ESY0316", "ESY0316"], (members, output)

    for keyword, tail, expected in (("declare", " class C {}", "ESY0104"),
                                    ("readonly", " value: int }", "ESY0024")):
        prefix = "@interface Marker { " if keyword == "readonly" else ""
        for spelling in (keyword, f"\\u{ord(keyword[0]):04x}{keyword[1:]}"):
            source = prefix + spelling + tail
            output = compile_source(root / "modifier.ets", source)
            assert codes(output) == [expected], (source, output)

    for word in ("Any", "FixedArray", "ValueArray", "Awaited", "ReturnType", "NonNullable"):
        reference = word if word == "Any" else f"{word}<int>"
        cases = (
            (f"function f() {{ let x = {word} }}", "ESE134683"),
            (f"function f({word}: int) {{ let x: {reference} = 1 }}", "ESE936923"),
            (f"@{word} class C {{}}", "ESE0067"),
            (f"type X = {word}<int, int>", "ESE0169" if word == "Any" else "ESE0223"),
        )
        for source, code in cases:
            output = compile_source(root / "intrinsic.ets", source)
            assert codes(output) == [code], (source, output)


def check_parser_recovery(root):
    # The next declaration must still be checked, even if the invalid syntax is nested.
    cases = [
        ("type X<T> = T extends number ? T : T extends string ? string : boolean", "ESY234660"),
        ("type X<T> = Array<T extends (infer U)[] ? U : T>", "ESY234660"),
        ("type X<T> = [T, T] extends [string, string] ? true : false", "ESY234660"),
        ("type X = [int, string?]", "ESY771384"),
        ("function f(a: Object) {}\nf(class C { value: int = 1 })", "ESY427078"),
        ("class C {}\nlet value = C[]", "ESY15348"),
        ("function f(a: int[]) { a?.[] }", "ESY15348"),
        ("function f(a: int[]) { a?.b[].foo() }", "ESY15348"),
        ("type X<T> = T extends", "ESY234660"),
        ("function f(x: int extends int ? int : string) {}", "ESY234660"),
        ("type X<T> = (x: T extends string ? string : int) => int", "ESY234660"),
        ("let x: int extends int ? int : string = 1", "ESY234660"),
        ("type X<T> = T extends string ? T :", "ESY234660"),
        ("type X<T> = T extends { key: string; value: int } ? T : never", "ESY234660"),
        ("try {} catch (e: Missing) {}", "ESY477937"),
        ("function f(x?: string = 's') {}", "ESY0216"),
        ("function f(x: [[int, int], int]) { let [[a, b], c] = x }", "ESY385758"),
        ("function f(of: boolean) { for (let x; of; ) { break } }", "ESY0105"),
        ("function f() { for (const x: int; ; ) { break } }", "ESY0100"),
        ("class C { static constructor() {} }", "ESY0201"),
        ("let x = 's' as const", "ESY0311"),
        ("type Bad = Awaited<1 ? number : string>", "ESY0138"),
        ("interface I { foo(): int }\nlet x: I = { *foo(): int { return 1 } }", "ESY0314"),
        ("class [Symbol.iterator] {}", "ESY0224"),
        ("class C { [Symbol.iterator]: int = 0 }", "ESY0228"),
        ("interface I { [Symbol.iterator]: int }", "ESY0228"),
        ("function f([Symbol.iterator]: int) {}", "ESY0224"),
        ("interface I { new(): I; foo(): int }", "ESY81515"),
        ("class {}", "ESY0122"),
        ("interface {}", "ESY0122"),
        ("enum { x }", "ESY0122"),
        ("class 'invalid' {}", "ESY0224"),
        ("interface I { [i: string]: int }", "ESY97169"),
        ("interface I { [2]: int; next: string }", "ESY97170"),
        ("@interface Mark { [1, [2, 3], 4] }", "ESY97170"),
        ("class C { ['name']: int = 0 }", "ESY97170"),
        ("class C { [Symbol.other](): int { return 1 } }", "ESY97170"),
        ("interface null {}", "ESY0316"),
    ]
    # Genericity is a property of the selected type, established after binding.
    source = 'type FixedArray = string<int>\nlet marker: int = "wrong"'
    output = compile_source(root / "type_arguments.ets", source)
    assert codes(output) == ["ESE0169", "ESE0318"], output
    compile_source(root / "hidden_generic.ets", "class string<T> {}\ntype FixedArray = string<int>", succeeds=True)
    for index, (source, error) in enumerate(cases):
        path = root / f"grammar{index}.ets"
        source += '\nlet marker: int = "wrong"'
        early = compile_source(path, source, "--exit-before-phase=ScopesInitPhase")
        assert codes(early) == [error], (source, early)
        full = compile_source(path, source)
        assert codes(full) == [error, "ESE0318"], (source, full)

    # These are ordinary identifiers in ArkTS. No implicit TypeScript type is available.
    for source, spelling in [("let a: Array<any>", "any"), ("let x: unknown", "unknown")]:
        output = compile_source(root / "absent.ets", source + '\nlet marker: int = "wrong"')
        assert codes(output) == ["ESE0371", "ESE0318"], output
        assert f"Cannot find type '{spelling}'." in output, output

    for source, error in [
        ("let [a, b]", "ESY183369"),
        ("const [a, b] = [1, 2]", "ESY183369"),
        ("let [a, b]: [int, int] = [1, 2]", "ESY183369"),
        ("class C { x: int | undefined = undefined }", "ESY125125"),
        ("abstract class C { abstract x: int = 1 }", "ESY125125"),
        ("namespace N { let x: int = 1 }", "ESY125125"),
        ("@interface A { x }", "ESY1111"),
        ("let ;", "ESY0224"),
    ]:
        for options in [("--exit-before-phase=ScopesInitPhase",), ()]:
            output = compile_source(root / "decl.d.ets", source + "\nlet marker", *options)
            assert codes(output) == [error, "ESY1111"], (source, output)
    compile_source(root / "valid.d.ets", """class C { x?: int }
@interface A { x: int }
enum E { X = 1 }
""", succeeds=True)

    for access in ["a?.[4)", "a?.b[c"]:
        source = f'function f(a: int[]) {{ {access} }}\nlet marker: int = "wrong"'
        output = compile_source(root / "access.ets", source)
        assert "ESY0228" in codes(output) and "ESE0318" in codes(output), output

    output = compile_source(root / "next.ets", """type A<T> = T extends int ? int :
type B = Missing
type C = Any<int>
type D = never<int>
""")
    assert codes(output) == ["ESY234660", "ESE0371", "ESE0169", "ESE0169"], output

    output = compile_source(root / "base.ets", """class A<T> { constructor(v: T) {} }
class B extends A<Missing> { constructor() { super(1) } }
class C extends Missing { constructor() { super(unknownName) } }
class D { constructor() { super(1) } }
""")
    assert codes(output) == ["ESE0371", "ESE0371", "ESE0143", "ESE0124"], output

    output = compile_source(root / "arrays.ets", """let a: Missing = []
function f() {
    let b: Missing = []
    let c: Missing = [unresolved()]
    b = []
}""")
    assert codes(output) == ["ESE0371", "ESE0371", "ESE0371", "ESE0143"], output

    output = compile_source(root / "invalid-callable.ets", """
let value = ((...args) => args.length)(unknown())
function invoke(f: (x: Bad) => int) { f(other()) }
""")
    assert codes(output) == ["ESE0132", "ESE0143", "ESE0371", "ESE0143"], output

    output = compile_source(root / "invalid-target.ets", """
function test(x: Array<int>) { return x instanceof Missing }
function both(x?: Unknown) { return x instanceof Absent }
function erased(x: Object) { return x instanceof Array<int> }
""")
    assert codes(output) == ["ESE0371", "ESE0371", "ESE0371", "ESE18871"], output

    output = compile_source(root / "static-type.ets", """
class Box<T> {
    static invalid(x: T): T { return x }
    static valid<T>(x: T): T { return x }
    instance(x: T): T { return x }
}
let other: Missing
""")
    assert codes(output) == ["ESE170021", "ESE170021", "ESE0371"], output

    output = compile_source(root / "override.ets", """
class A { f(): int { return 1 } }
class B extends A { override f() { return missing() } }
class C extends A { override f(): string { return "s" } }
class D extends A { override g(): int { return 1 } }
""")
    assert codes(output) == ["ESE0143", "ESE0141", "ESE0136"], output

    output = compile_source(root / "annotation-recovery.ets", """
@interface Mark { [1, 2, 3] }
@Mark
class Annotated {}
let later: int = "wrong"
""")
    assert codes(output) == ["ESY97170", "ESE0318"], output

    output = compile_source(root / "recursive-cast.ets", """
type I = () => I | null
function f() { const i: I = () => (() => null) as I }
""")
    assert codes(output) == ["ESE0311"], output

    output = compile_source(root / "literal-key.ets", """
class Person { age: int = 0 }
let p: Person = { age: 25,, }
""")
    assert codes(output) == ["ESY0227"] and "Unexpected token ','." in output, output
    output = compile_source(root / "literal-next.ets", """
class Person { age: int = 0 }
let p: Person = { ,age: 25, ,extra: 1 }
let later: int = "wrong"
""")
    assert codes(output) == ["ESY0227", "ESY0227", "ESE0065", "ESE0318"], output
    assert "extra" in output, output
    compile_source(root / "trailing.ets", """
class Person { age: int = 0 }
let p: Person = { age: 25, }
""", succeeds=True)

    output = compile_source(root / "failed-targets.ets", """@missing.Anno()
class C {}
@C()
class D {}
function replace(xs: readonly int[][]) { xs[0] = [] }
""")
    assert codes(output) == ["ESE0371", "ESE0067", "ESE0058"], output

    output = compile_source(root / "typed.ets", """function f(...xs: int) {}
function g(s: string) { let [c] = s }
let x: Awaited
let y: ValueArray
class B { x: int = 1 }
class D extends B { x: Missing = 1 }
""")
    assert codes(output) == ["ESE1320121", "ESE324680", "ESE0223", "ESE0223", "ESE1357366", "ESE0371"], output
    assert "Type 'Awaited'" in output and "Type 'ValueArray'" in output, output

    output = compile_source(root / "jump.ets", """function f(x: boolean) {
    break
    continue
    continue missing
    while (x) { label: switch (x) { default: continue label } }
}""")
    assert codes(output) == ["ESE0161", "ESE0161", "ESE0143", "ESE843723"], output


def check_publication(root):
    root.mkdir()
    source = root / "library.ets"
    abc = root / "library.abc"
    plain = root / "library.d.ets"
    index = root / "library.etsd"
    depfile = root / "library.d"
    outputs = (abc, plain, index, depfile)

    def contents():
        return {p.name: p.read_bytes() for p in outputs if p.exists()}

    def build(body, *options, fail=None, limit=None, deps=depfile):
        source.write_text("module library\n" + body + "\n")
        before = contents()
        args = [compiler, "--extension=ets", f"--arktsconfig={config}", "--opt-level=1",
                "--generate-decl:enabled", f"--generate-decl:path={plain}", f"--declaration-output={index}",
                f"--source-depfile={deps}", f"--output={abc}", *options, source]
        result = subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=30, preexec_fn=limit)
        text = result.stdout + result.stderr
        assert not list(root.glob(".arkc-*")), list(root.iterdir())
        if fail is None:
            assert result.returncode == 0 and len(contents()) == len(outputs), text
        else:
            assert result.returncode == 1 and fail in codes(text), text
            assert contents() == before, text
        return text

    source.write_text("module library\nexport function value(): int { return 1 }\n")
    before = source.read_bytes()
    directory = root / "directory.ets"
    directory.mkdir()
    for path, target, code in ((source, "", "F0025"), (source, root, "F0002"), (directory, abc, "F44319"),
                               (source, source, "F18840")):
        result = subprocess.run([compiler, "--extension=ets", f"--arktsconfig={config}", f"--output={target}", path],
                                cwd=root, capture_output=True, text=True, timeout=30)
        text = result.stdout + result.stderr
        assert result.returncode == 1 and codes(text) == [code], text
        assert source.read_bytes() == before and not contents() and not list(root.glob(".arkc-*"))

    conflict = """interface Root { value(): int { return 0 } }
interface Left extends Root { value(): int { return 1 } }
interface Right extends Root { value(): int { return 2 } }
class Parent implements Left {}
class Both extends Parent implements Right {}"""
    build(conflict, fail="ESE293852")
    build("export function previous(): int { return 1 }")
    first = contents()
    build(conflict, fail="ESE293852")
    build("export function next(value: Object): Array<int> { return value as Array<int> }",
          "--warnings-as-errors", fail="W369037")
    build("export function next(): int { return 2 }", deps=abc, fail="F82958")

    dependency = root / "dep.ets"
    dependency.write_text("module dep\nexport class Parent {}\n")
    previous = dependency.read_bytes()
    build('import { Parent } from "./dep"\nexport class Child extends Parent {}', deps=dependency, fail="F18840")
    assert dependency.read_bytes() == previous

    if sys.platform == "linux":
        def limit_writes():
            import resource
            import signal
            signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
            resource.setrlimit(resource.RLIMIT_FSIZE, (256, 256))

        # At seven aliases the index exceeds the limit, at ten the plain declaration also does.
        for count, failed in ((7, index), (10, plain)):
            declarations = "".join(f"export type Alias{i} = int\n" for i in range(count))
            text = build(declarations, fail="F45950", limit=limit_writes)
            assert str(failed) in text and codes(text) == ["F45950"], text
        build("export function value(): int { return 42 }", fail="F0022", limit=limit_writes)

    build("export function next(): int { return 2 }")
    assert b"next" in plain.read_bytes() and b"previous" not in plain.read_bytes()
    assert abc.read_bytes() != first[abc.name] and index.read_bytes() != first[index.name]


def check_project_publication(root):
    root.mkdir()
    first, second = root / "a.ets", root / "b.ets"
    first.write_text("module first\nexport function value(): int { return 1 }\n")
    second.write_text("module second\nexport function value(): int { return 2 }\n")
    project = root / "arktsconfig.json"
    project.write_text(json.dumps({"extends": str(config), "compilerOptions": {"baseUrl": "."},
                                   "files": [first.name, second.name]}))
    args = [compiler, "--extension=ets", f"--arktsconfig={project}", "--opt-level=0"]
    subprocess.run(args, cwd=root, check=True, timeout=30)
    previous = {p: p.read_bytes() for p in root.rglob("*.abc")}
    assert len(previous) == 2, previous.keys()
    first.write_text("module first\nexport function changed(): int { return 3 }\n")
    second.write_text("module second\nfunction invalid(): int { return missing() }\n")
    result = subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=30)
    assert result.returncode == 1 and codes(result.stdout + result.stderr) == ["ESE0143"], result
    assert {p: p.read_bytes() for p in root.rglob("*.abc")} == previous

    first.write_text("module first\nfunction fail(): int { return absent() }\n")
    second.write_text("module second\nfunction fail(): int { return 1.5 }\n")
    result = subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=30)
    text = result.stdout + result.stderr
    assert result.returncode == 1 and codes(text) == ["ESE0143", "ESE0091"], text
    assert {p: p.read_bytes() for p in root.rglob("*.abc")} == previous


check_invalid_arguments()
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    check_config_errors(root / "config")
    check_array_creation(root / "arrays")
    check_modifiers(root / "modifiers")
    check_operators(root / "operators")
    check_assignment_targets(root / "targets")
    check_overload_warnings(root / "overloads")
    check_failed_argument_type(root / "bad-argument")
    check_token_recovery(root / "recovery")
    check_member_warnings(root / "members")
    check_field_types(root / "fields")
    check_recovery_dumps(root / "dumps")
    check_invalid_declarations(root / "declarations")
    check_index_and_fragment_syntax(root / "index")
    check_suggest_final(root / "final")
    check_keyword_roles(root / "keywords")
    check_parser_recovery(root / "parser")
    check_verifier_diagnostics(root / "verifier")
    check_pattern_declarations(root / "patterns")
    check_diagnostic_wording(root / "wording")
    check_distinct_diagnostics(root / "distinct")
    check_diagnostic_paths(root / "paths")
    check_publication(root / "outputs")
    check_project_publication(root / "project")
    check_imports(root / "imports")
    check_export_bindings(root / "exports")
    check_export_clients(root / "clients")
    check_initializer_throws(root / "throws")
    check_alias_warnings(root)
    ambient = "api/@ohos.app.ability.AbilityConstant.d.ets"
    check_mandatory(root, "ESY1111", ambient, "let x")
    check_mandatory(root, "ESY125125", ambient, "let x: int = 3")
    check_mandatory(root, "ESE71336", "test/xts/sample.ets", "export function f() { return 1 }")
    check_mandatory(root, "ESE1236581", "test/xts/acts/sample.ets",
                    "class Hidden {}\nexport function f(x: Hidden): void {}", 0)
    check_mandatory(root, "ESY0440", "api/@ohos.arkui.UIContext.d.ets", "const enum E { A, B }")
    check_mandatory(root, "ESE685267", "koala_projects/arkoala-arkts/arkui-preprocessed/arkui/index.ets",
                    'export * from "./a"\nexport * from "./b"')
    check_mandatory(root, "ESE1357366", "ohos-sdk/1/ets/static/api/sample.ets",
                    'class A { x: int = 0 }\nclass B extends A {\nx: string = "s"\n}', 2)

    output = compile_source(root / "override.ets", """class A { x: int = 0 }
class B extends A {
    // @SuppressWarnings("W1049305")
    x: double
}""")
    assert codes(output) == ["ESE1357366"], output

    check_mandatory(root, "ESE1357366", "test/xts/acts/override.ets",
                    "class A { x: int = 0 }\nclass B extends A {\nx: int\n}", 2)
    output = compile_source(root / "shadow.ets", """class A { x: int = 0 }
class B extends A {
    x: int
    constructor() { let x = 1; x = 2 }
}""")
    assert codes(output) == ["ESE1357366"], output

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
    assert output.count("Argument 1 has type") == 2 and output.count("Argument 2 has type") == 1, output
    assert "Expected 1 argument, got 0" in output, output

    for base, declaration in [("String", "class String {}"),
                              ("String.Other", "namespace String { export class Other {} }"),
                              ("string", "class string {}"),
                              ("string", "let string = 42"),
                              ("string", "import { Object as string } from std.core")]:
        output = compile_source(root / "enum_base.ets", f'{declaration}\nenum Label: {base} {{ Value = "x" }}')
        assert codes(output) == ["ESE769229"], output

    for keyword in ["boolean", "int", "void", "string", "number", "bigint", "object", "never"]:
        output = compile_source(root / "builtin_argument.ets", f"function f(s: {keyword}<int>) {{}}")
        assert codes(output) == ["ESE0169"] and f"Type '{keyword}' is not generic." in output, output

    for declaration in ["class int {}", "type int = string", "import { String as int } from std.core"]:
        output = compile_source(root / "enum_cast.ets", f"{declaration}\nenum E {{ A = 1 as int, B }}")
        assert codes(output) == ["ESE211578", "ESE545720"], output
    output = compile_source(root / "enum_member.ets", "enum E { int = 2, A = 1 as int, B }")
    assert codes(output) == ["ESE936923", "ESE545720"], output
    output = compile_source(root / "explicit_return.ets", "function f() { const g = ():void => { return 1 } }")
    assert codes(output) == ["ESE0091"], output

    compile_source(root / "enum_shadow.ets", "enum Enum { A = 1 }\nconst e: std.core.Enum = Enum.A", succeeds=True)
    output = compile_source(root / "enum_collision.ets", "enum Enum { A = 1 }\nclass Enum {}")
    assert codes(output) == ["ESE0369"], output
    for declaration, name in [
        ("const FOO: int = 42\nexport type {FOO}", "FOO"),
        ("function f(): void {}\nexport {type f as alias}", "f"),
        ("namespace N { const n: int = 42; export {type n} }", "n"),
        ("@interface Marker {}\nexport type { Marker }", "Marker"),
        ("export type { 1 as default }", "default"),
    ]:
        output = compile_source(root / "non_type_export.ets", declaration)
        assert codes(output) == ["ESE1024134"] and f"Cannot export '{name}' as a type." in output, output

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

    output = compile_source(root / "annotation_access.ets", """import { annotation } from "arkruntime"
@annotation.Async
class C {}""", "--exit-after-phase=CheckerPhase")
    assert codes(output) == ["ESE154780"] and "[annotation_access.ets:3:13]" in output, output

    for name, declaration, column in (
        ("hidden_reference", "export type Alias = H", 21),
        ("default_name", "export default new H()", 16),
    ):
        output = compile_source(root / f"{name}.ets", "class H {}\n" + declaration, "--exit-after-phase=CheckerPhase")
        assert codes(output) == ["ESE1236581"] and f"[{name}.ets:3:{column}]" in output, output
        assert f"type 'H' declared at {name}.ets:2:7." in output, output

    cases = Path(__file__).resolve().parents[1] / "ast/compiler/ets"
    for case, expected in (
        ("bridge_conflicts_with_class_parameter_overload", ["ESE293850"]),
        ("method_rest_header_conflicts", ["ESE293850"] * 7),
        ("union_call_overlapping_receivers", ["ESE1010340"] * 3),
        ("union_erased_member_selection", ["ESE1010340"] * 2),
        ("bridge_declared_generic_parent_conflict", ["ESE293851"]),
        ("ambiguous_inherited_interface_defaults", ["ESE293852"]),
    ):
        for flags in (["--exit-after-phase=CheckerPhase"], []):
            result = subprocess.run([compiler, "--extension=ets", f"--arktsconfig={config}", "--opt-level=0",
                                     "--warn-implicit-module-name=false", *flags, f"--output={root / 'bridge.abc'}",
                                     cases / (case + ".ets")], capture_output=True, text=True, timeout=30)
            output = result.stdout + result.stderr
            assert result.returncode == 1 and codes(output) == expected, (case, output)
            assert not (root / "bridge.abc").exists(), case

    # The missing method can be inherited. No generated class is required to diagnose it.
    for flags in (["--exit-after-phase=CheckerPhase"], []):
        output = compile_source(root / "literal.ets", """abstract class Base { abstract read(): int }
abstract class Derived extends Base {}
interface I { run(): int }
abstract class A implements I {}
let first: Derived = {}
let second: A = {}
let third: I = { run: unknownName }
let fourth: I = { run(): int { return 1 }, run(): int { return 2 } }
""", *flags)
        assert codes(output) == ["ESE381904", "ESE381904", "ESE0143", "ESE0130"], output
        assert "[literal.ets:6:22]" in output and "'read(): Int' from 'Base'" in output, output
        assert "[literal.ets:7:17]" in output and "'run(): Int' from 'I'" in output, output

        output = compile_source(root / "method_reference.ets", """interface I { read(): int }
function getValue(): string { return "one" }
let reader: I = { read: getValue }
""", *flags)
        assert codes(output) == ["ESE0319"] and "[method_reference.ets:4:25]" in output, output

        output = compile_source(root / "iteration.ets", """interface A { $_iterator(): Iterator<string> }
interface B { $_iterator(): Iterator<string> }
interface C {}
function read(values: A | B, other: C): void {
    for (let item of values) {}
    for (let item of other) {}
}
""", *flags)
        assert codes(output) == ["ESE1010340", "ESE0258"], output
        assert "[iteration.ets:6:22]" in output and "'$_iterator'" in output, output
