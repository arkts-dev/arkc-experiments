#!/usr/bin/env python3
# Copyright (c) 2027 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Publish compiled interfaces and build clients without the libraries' executables."""

import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


compiler, runtime, stdlib, base_config, work = map(Path, sys.argv[1:])


def run(*command, error=None):
    p = subprocess.run(command, cwd=root, text=True, capture_output=True, timeout=60)
    text = p.stdout + p.stderr
    if error is None:
        assert p.returncode == 0, (command, text)
    else:
        assert p.returncode > 0 and error in text, (command, text)
    return text


def configure(files, dependencies=None):
    cfg.write_text(json.dumps({"extends": str(base_config), "files": files, "compilerOptions": {
        "dependencies": {name: {"path": str(root / path)} for name, path in (dependencies or {}).items()}}}))
    return [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]


def execute(*libraries, expected="42", error=None):
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets",
                 "--compiler-enable-jit=false", "--compiler-enable-osr=false",
                 *(f"--panda-files={root / lib}" for lib in libraries), root / "app.abc", "app", error=error)
    if error is None:
        assert output.strip() == expected, output
    return output


def syntax_counts(report):
    counts = {}
    for line in report.splitlines():
        if line.startswith(("@memory/ast.", "@memory/parser.parsed_units ")):
            key, count, *_ = line.split()
            counts[key] = int(count.removeprefix("count="))
    return counts


# Preserve the declaration kind through the generated header and both ETSD paths.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"

    def publish_api(source):
        (root / "api.ets").write_text("module api\n" + source)
        run(*configure(["api.ets"]), "api.ets", "--output=api.abc", "--declaration-output=api.etsd",
            "--generate-decl:enabled", "--generate-decl:path=api.d.ets")
        run(*configure(["api.d.ets"]), "--declarations-only", "--declaration-output=copy.etsd")

    def consume_api(client, expected="42", error=None):
        (root / "app.ets").write_text("module app\n" + client)
        for files, deps in ((["api.ets"], {}), (["api.d.ets"], {}),
                            ([], {"api": "api.etsd"}), ([], {"api": "copy.etsd"})):
            run(*configure(["app.ets", *files], deps), "app.ets", "--output=app.abc", error=error)
            if error is None:
                execute("api.abc", expected=expected)

    for declaration, use in (
        ("const x: int = 42; export default x", "x"),
        ("let x: int = 42; export { x as default }", "x"),
        ("export default const x: int = 42", "x"),
        ("export default 42", "x"),
        ("export default class X { n: int = 42 }", "new x().n"),
        ("export function f(): int { return 42 }; export default f", "x()"),
        ("export class X { n: int = 42 }; export { X as default }", "new x().n"),
    ):
        publish_api(declaration)
        consume_api(f"import x from api\nfunction main() {{ console.log({use}) }}")

    getter = "export get x(this: B): int { return this.n }"
    setter = "export set x(this: B, v: int) { this.n = v }"
    for operations in ([getter], [setter], [getter, setter], [setter, getter]):
        publish_api("export class B { n: int = 42 }\n" + "\n".join(operations))
        prefix = "import { B, x } from api\nfunction main() { let b = new B(); "
        write = "b.x = 11; " if setter in operations else ""
        read = "b.x" if getter in operations else "b.n"
        consume_api(prefix + write + f"console.log({read}) }}", "11" if write else "42")
        if operations == [getter]:
            consume_api(prefix + "b.x() }", error="ESE0059")
        if operations == [setter]:
            consume_api(prefix + "b.x(11) }", error="ESE0211")

    publish_api("export class B { n: int = 42 }\nexport function x(this: B): int { return this.n }")
    imports = "import { B, x } from api\n"
    consume_api(imports + "function main() { console.log(new B().x()) }")
    consume_api(imports + "function main() { let f = new B().x }", error="ESE0087")
    for parameter in ("Any", "(b: B) => int", "() => int"):
        consume_api(imports + f"function take(f: {parameter}) {{}}\nfunction main() {{ take(new B().x) }}",
                    error="ESE0087")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    (root / "api.ets").write_text("""module api
export class Base { value: int = 42 }
export class Left extends Base {}
export class Right extends Base {}
""")
    run(*configure(["api.ets"]), "api.ets", "--output=api.abc", "--declaration-output=api.etsd")
    # Checking an unrelated subclass must not change the dispatch of the shared field.
    for extra in ("", "class Extra extends Base {}"):
        (root / "app.ets").write_text(f"""module app
import {{ Base, Left, Right }} from api
{extra}
function read(x: Left | Right): int {{ return x.value }}
function main(): void {{ console.log(read(new Right())) }}
""")
        assembly = run(*configure(["app.ets"], {"api": "api.etsd"}), "app.ets", "--output=app.abc",
                       "--dump-assembly")
        assert assembly.count("api.Base.value") == 1 and "isinstance" not in assembly, assembly
        execute("api.abc")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # A subclass needs its parent's constructor and obligations. Only requesting
    # one of the other members should require the module in its signature.
    (root / "helper.ets").write_text("module helper\nexport class Token {}")
    (root / "api.ets").write_text("""module api
import { Token } from helper
export class Parent {
    token: Token | null = null
    static create(): Token { return new Token() }
    accept(t: Token): void { this.token = t }
    number(): int { return 21 }
}
export abstract class Middle extends Parent {
    static createAnother(): Token { return new Token() }
    unused(t: Token): void { this.token = t }
    abstract answer(): int
}
""")
    args = configure(["api.ets", "helper.ets"])
    run(*args, "helper.ets", "--output=helper.abc")
    run(*args, "api.ets", "--output=api.abc", "--declaration-output=api.etsd")
    (root / "helper.ets").unlink()
    (root / "api.ets").unlink()
    client = [*configure(["app.ets"], {"api": "api.etsd"}), "app.ets", "--output=app.abc"]
    app = root / "app.ets"
    header = "module app\nimport { Middle } from api\nclass Child extends Middle "
    app.write_text(header + "{}")
    run(*client, error="ESE0190")
    body = "{ override answer(): int { return this.number() * 2 } }\n"
    app.write_text(header + body + "function main(): void { console.log(new Child().answer()) }")
    run(*client)
    execute("helper.abc", "api.abc")
    app.write_text(header + body + "function use(c: Child): boolean { return c.token == null }")
    run(*client, error="ESE0360")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Neither these shadows nor the absence of a source reference may remove
    # the runtime records required by exponentiation and non-null assertions.
    (root / "app.ets").write_text("""module app
class Math {}
class NullPointerError {}
class StringBuilder {}
function power(x: double, y: double): double { return x ** y }
function require(x: Object | null): Object { return x! }
function main(): void {
    try { require(null) }
    catch (e) { console.log(power(2, 5) == 32.0) }
}
""")
    args = configure(["app.ets"])
    for level in (0, 1):
        run(*args, f"--opt-level={level}", "app.ets", "--output=app.abc")
        execute(expected="true")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Even valid ArkTS text cannot turn an ABC path into a source dependency.
    (root / "api.abc").write_text("export class Item {}\n")
    (root / "app.ets").write_text('import { Item } from "./api.abc"\nfunction make(): Item { return new Item() }')
    args = configure(["app.ets"])
    run(*args, "app.ets", error="F0045")
    run(*args, "api.abc", "--output=other.abc", error="F0045")
    run(*args, "app.ets", "--stdlib=api.abc", error="F142054")
    for flag in ("--emit-declaration", "--emit-metadata", "--read-metadata"):
        run(*args, "app.ets", flag, error="F142054")
    run(*configure(["api.abc"]), "--simultaneous", "--output=other.abc", error="F0045")
    run(*configure(["app.ets"], {"api": "api.abc"}), "app.ets", error="EAC0021")
    assert not (root / "other.abc").exists()

    (root / "api.d.ets").write_text("module api\nexport class Item { constructor(); }\n")
    run(*configure(["api.d.ets"]), "--declarations-only", "--declaration-output=api.etsd")
    (root / "app.ets").write_text('''import { Item } from "api"
import { Item as Other } from "@alias"
function make(): Item { return new Other() }
''')
    args = configure(["app.ets"], {"api": "api.etsd"})
    config = json.loads(cfg.read_text())
    library = config["compilerOptions"]["dependencies"]["api"]
    library["alias"] = ["@alias"]
    cfg.write_text(json.dumps(config))
    run(*args, "app.ets", "--output=app.abc")
    library["declarations"] = "api.d.ets"
    cfg.write_text(json.dumps(config))
    run(*args, "app.ets", error="EAC0021")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg, index = root / "config.json", root / "api.etsd"
    only = ["--declarations-only", f"--declaration-output={index}"]
    api, box = "api.d.ets", "box.d.ets"
    cfg.write_text(json.dumps({"extends": str(base_config), "include": ["*.d.ets"]}))
    project = [compiler, f"--arktsconfig={cfg}"]
    run(*project, *only, error="F0003")
    run(*project, "--declarations-only", error="F142054")
    run(*project, *only, "--output=app.abc", error="F142054")
    run(*project, *only, "--skip-phases=CheckerPhase", error="F142054")
    assert not index.exists()
    (root / api).write_text("module api\nimport { Box } from box\nexport function read(x: Box): int")
    (root / box).write_text("module box\nexport class Box { constructor()\n value: int }")
    args = configure([api, box])
    run(*args, *only, "--", api, box)
    original = index.read_bytes()
    run(*args, *only, "--", box, api)
    assert index.read_bytes() == original
    run(*project, *only)
    assert index.read_bytes() == original
    assert not list(root.glob("*.abc"))
    (root / box).write_text("module box\nexport class Box { value: Missing }")
    run(*args, *only, "--", api, box, error="ESE0371")
    assert index.read_bytes() == original
    (root / box).unlink()
    (root / api).unlink()

    (root / "app.ets").write_text("""module app
import { Box } from box
import { read } from api
function main(): void { console.log(read(new Box())) }
""")
    run(*configure(["app.ets"], {"api": index, "box": index}), "app.ets", "--output=app.abc")
    # The implementation is built only after the client has finished.
    (root / "box.ets").write_text("module box\nexport class Box { value: int = 42 }")
    (root / "api.ets").write_text("module api\nimport { Box } from box\n"
                                  "export function read(x: Box): int { return x.value }")
    run(*configure(["api.ets", "box.ets"]), "--simultaneous", "--output=provider.abc")
    execute("provider.abc")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    (root / "helper.ets").write_text("module helper\nexport function secret(): int { return 42 }")
    (root / "api.ets").write_text("module api\nimport { secret } from helper\n"
                                  "export function answer(): int { return secret() }")
    args = configure(["api.ets", "helper.ets"])
    run(*args, "api.ets", "--declaration-output=api.etsd", "--generate-decl:enabled",
        "--generate-decl:path=api.d.ets", "--output=api.abc")
    run(*args, "helper.ets", "--output=helper.abc")
    run(*args, "api.ets", "--declarations-only", "--declaration-output=source.etsd")
    assert (root / "source.etsd").read_bytes() == (root / "api.etsd").read_bytes()
    plain = (root / "api.d.ets").read_bytes()
    assert b"secret" not in plain and plain in (root / "api.etsd").read_bytes()
    run(*configure(["api.d.ets"]), "--declarations-only", "--declaration-output=contract.etsd", "api.d.ets")
    assert (root / "contract.etsd").read_bytes() == (root / "api.etsd").read_bytes()
    (root / "app.ets").write_text("module app\nimport { answer } from api\n"
                                  "function main(): void { console.log(answer()) }")
    run(*configure(["app.ets"], {"api": "contract.etsd"}), "app.ets", "--output=app.abc")
    execute("api.abc", "helper.abc")

    # A client compiled against the same interface has the same physical
    # entry even if a stale implementation happens to be next to that file.
    expected = (root / "app.abc").read_bytes()
    (root / "api.ets").write_text("module api\nexport function answer(n: int): int { return n }")
    run(*configure(["api.ets"]), "api.ets", "--output=api.abc")
    run(*configure(["app.ets"], {"api": "api.etsd"}), "app.ets", "--output=app.abc")
    assert (root / "app.abc").read_bytes() == expected
    diagnostic = execute("api.abc", error="LinkerVerificationError")
    assert "Cannot find method 'answer ()I' in class 'api'" in diagnostic, diagnostic


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # A relative directory request keeps its trailing slash inside ETSD.
    # The nested module must find the same index as it did in the source.
    for index in ("index.ets", "Index.ets"):
        package = root / "pkg"
        nested = package / "platform"
        nested.mkdir(parents=True, exist_ok=True)
        provider, api = package / index, nested / "index.ets"
        provider.write_text("export class Token { value: int = 42 }")
        api.write_text('import { Token } from "../"\nexport function read(x: Token): int { return x.value }')
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [str(provider), str(api)],
                                   "compilerOptions": {"package": "pkg", "baseUrl": str(package)}}))
        run(compiler, f"--arktsconfig={cfg}", "--thread=0", "--extension=ets", "--simultaneous",
            "--declaration-output=pkg.etsd", "--output=pkg.abc")
        provider.unlink()
        api.unlink()
        (root / "app.ets").write_text("""module app
import { Token } from "pkg"
import { read } from "pkg/platform"
function main(): void { console.log(read(new Token())) }
""")
        run(*configure(["app.ets"], {"pkg": "pkg.etsd"}), "app.ets", "--output=app.abc")
        execute("pkg.abc")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # A generated declaration retains the source request, including .ets.
    # Rebuild the same package with only its declaration files available.
    api, impl = root / "api.ets", root / "impl.ets"
    api.write_text('module api\nexport { answer } from "./impl.ets"')
    impl.write_text("module impl\nexport function answer(): int { return 42 }")
    args = configure([api.name, impl.name])
    run(*args, "--simultaneous", "--output=lib.abc", "--declaration-output=source.etsd")
    headers = [root / "api.d.ets", root / "impl.d.ets"]
    for src, header in zip((api, impl), headers):
        run(*args, src, "--declarations-only", f"--declaration-output={src.stem}.etsd",
            "--generate-decl:enabled", f"--generate-decl:path={header}")
    assert '"./impl.ets"' in headers[0].read_text()
    api.unlink()
    impl.unlink()
    run(*configure([p.name for p in headers]), "--declarations-only", "--declaration-output=lib.etsd")
    assert (root / "source.etsd").read_bytes() == (root / "lib.etsd").read_bytes()
    for header in headers:
        header.unlink()
    app = root / "app.ets"
    app.write_text("module app\nimport { answer } from api\nfunction main(): void { console.log(answer()) }")
    run(*configure([app.name], {"api": "lib.etsd"}), app, "--output=app.abc")
    execute("lib.abc")

    impl.write_text("module impl\nexport function answer(): int { return 42 }")
    headers[1].write_text("module impl\nexport function answer(): string")
    app.write_text('module app\nimport { answer } from "./impl.ets"\n'
                   'function main(): void { let n: int = answer(); console.log(n) }')
    run(*configure([app.name, impl.name]), app, "--output=app.abc")
    execute("lib.abc")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # A class with only a private constructor becomes an empty class in
    # the public API. The declaration reader must keep its braces.
    source, header = root / "api.ets", root / "api.d.ets"
    index = root / "api.etsd"
    body = """module api
export @interface First {}
export @interface Last {}
export class Locked { private constructor() {} }
export namespace N { export namespace Empty {} }
export function answer(): int { return 42 }
"""
    source.write_text(body)
    args = configure([source.name])
    run(*args, source, "--output=api.abc", "--declaration-output=api.etsd",
        "--generate-decl:enabled", "--generate-decl:path=api.d.ets")
    expected = index.read_bytes()
    assert header.read_bytes() in expected
    source.write_text(body.replace("export @interface Last", "@interface Hidden {}\nexport @interface Last"))
    run(*args, source, "--declarations-only", "--declaration-output=api.etsd")
    assert index.read_bytes() == expected
    source.unlink()
    run(*configure([header.name]), header, "--declarations-only", "--declaration-output=api.etsd")
    assert index.read_bytes() == expected
    header.unlink()
    app = root / "app.ets"
    app.write_text("""module app
import { Locked, answer } from api
function f(x: Locked | null): int { return answer() }
function main(): void { console.log(f(null)) }
""")
    args = configure([app.name], {"api": "api.etsd"})
    run(*args, app, "--output=app.abc")
    execute("api.abc")
    app.write_text("module app\nimport { Locked } from api\nfunction f(): Locked { return new Locked() }")
    run(*args, app, "--output=app.abc", error="ESE0204")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Field offsets in a dependency can fall inside an unrelated client
    # literal. Padding on the same line must not change its debug locations.
    source, app = root / "api.ets", root / "app.ets"
    source.write_text("""module api
export class Padding { n: int = 0 }
export interface Shape { readonly value: int
    count: int }
""")
    run(*configure([source.name]), source, "--declaration-output=api.etsd", "--output=api.abc")
    source.unlink()
    args = configure([app.name], {"api": "api.etsd"})
    binaries = []
    for spaces in ("", " " * 256):
        app.write_text(f"""module app
import {{ Shape }} from api
function main(): void {{
    let x: Shape = {{ {spaces}value: 40, count: 2 }}
    console.log(x.value + x.count)
}}
""")
        run(*args, app, "--output=app.abc", "--opt-level=1")
        execute("api.abc")
        binaries.append((root / "app.abc").read_bytes())
    assert binaries[0] == binaries[1]


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Generic dispatch needs a bridge in the implementation. A client sees
    # only source methods, even when it overrides an inherited default.
    for level in ("--opt-level=0", "--opt-level=1"):
        source = root / "provider.ets"
        source.write_text("""module bridge.api
export class A {}
export class B extends A {}
export interface Input<T extends A> { read(value: T): int }
export interface Specialized extends Input<B> { read(value: B): int { return 11 } }
export class Plain implements Specialized {}
""")
        run(*configure([source.name]), level, source, "--output=lib.abc", "--declaration-output=lib.etsd",
            "--generate-decl:enabled", "--generate-decl:path=provider.d.ets")
        source.unlink()
        binary = root / "lib.abc"
        image = binary.read_bytes()
        binary.unlink()
        # A declaration has no body. Republishing it must retain the default
        # implementation of Specialized.read and the abstract Input.read.
        header = root / "provider.d.ets"
        assert header.read_text().count("default read(") == 1
        run(*configure([header.name]), header, "--declarations-only", "--declaration-output=copy.etsd")
        header.unlink()
        assert (root / "lib.etsd").read_bytes() == (root / "copy.etsd").read_bytes()
        for locator, contract in (('"@bridge"', "lib.etsd"), ('bridge.api', "copy.etsd")):
            (root / "app.ets").write_text(f"""module app
import {{ B, Input, Plain }} from {locator}
class Reader extends Plain {{ read(value: B): int {{ return 31 }} }}
function call(receiver: Input<B>): int {{ return receiver.read(new B()) }}
function main(): void {{ console.log(call(new Plain()) + call(new Reader())) }}
""")
            run(*configure(["app.ets"], {locator.strip('"'): contract}), level, "app.ets", "--output=app.abc")
            binary.write_bytes(image)
            execute("lib.abc")
            binary.unlink()


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Declaration ranges use bytes. Diagnostics use columns in the printed
    # module, even when lookup jumps to a nested declaration out of order.
    sources = {
        "glyphs": "export class Точка { value: int = 41 }",
        "facade": """import { Точка } from glyphs
export function π(): int { return 1 }
export namespace 模型 {
    export class Пример { x: int = 0 }
    export function значение(a: Точка): int { return a.value }
}""",
    }
    deps = {}
    for module, text in sources.items():
        src = root / f"{module}.ets"
        src.write_text(f"module {module}\n{text}\n")
        header = root / f"{module}.d.ets"
        index = root / f"{module}.etsd"
        run(*configure([src.name], deps), src, f"--output={module}.abc", f"--declaration-output={index}",
            "--generate-decl:enabled", f"--generate-decl:path={header}")
        assert header.read_bytes() in index.read_bytes()
        src.unlink()
        deps[module] = index

    app = root / "app.ets"
    app.write_text("""module app
import { Точка } from glyphs
import { π, 模型 } from facade
function main(): void { console.log(模型.значение(new Точка()) + π()) }
""")
    for suffix in (".etsd", ".d.ets"):
        run(*configure([app.name], {m: m + suffix for m in sources}), app, "--output=app.abc")
        execute("facade.abc", "glyphs.abc")
    app.write_text("module app\nimport { 模型 } from facade\nfunction f(): int { return 模型.значение(0) }")
    diagnostic = run(*configure([app.name], {"facade": "facade.etsd"}), app, "--output=app.abc", error="ESE0360")
    lines = (root / "facade.d.ets").read_text().splitlines()
    line, column = next((i, s.index("glyphs") + 1) for i, s in enumerate(lines, 1) if "from glyphs" in s)
    assert f":{line}:{column}]" in diagnostic, diagnostic


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    (root / "helper.ets").write_text("module helper\nexport function secret(): int { return 42 }\nexport class Token {}")
    args = configure(["api.ets", "helper.ets"])

    def publish(imports, implementation):
        (root / "api.ets").write_text(f"""module api
{imports}
export class Stamp {{ secret: int = 0 }}
export function id<Token>(value: Token): Token {{ return value }}
export function local(secret: int): int {{ return secret }}
export function result(): int {{ return {implementation} }}
""")
        run(*args, "api.ets", "--declarations-only", "--declaration-output=api.etsd")
        return (root / "api.etsd").read_bytes()

    # A member, parameter or type parameter with the same spelling as an
    # implementation import does not introduce a dependency on that import.
    before = publish("", "42")
    assert publish("import { secret, Token } from helper", "secret()") == before


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Neither a public alias nor a reference to an imported type can make a
    # same-named declaration inside another scope part of the interface.
    (root / "helper.ets").write_text("module helper\nexport class Token { n: int = 21 }")
    run(*configure(["helper.ets"]), "helper.ets", "--output=helper.abc", "--declaration-output=helper.etsd")
    (root / "helper.ets").unlink()
    deps = {"helper": "helper.etsd"}
    header = root / "api.d.ets"

    def publish_alias(hidden):
        src = root / "api.ets"
        src.write_text(f"""module api
import {{ Token }} from helper
class Thing {{ read(t: Token): int {{ return t.n * 2 }} }}
export namespace N {{ {hidden} }}
export {{ Thing as Named }}
""")
        run(*configure([src.name], deps), src, "--output=api.abc", "--declaration-output=api.etsd",
            "--generate-decl:enabled", f"--generate-decl:path={header}")
        src.unlink()
        return (root / "api.etsd").read_bytes()

    expected = publish_alias("")
    assert publish_alias("class Thing { hidden: int = 0 } class Token {}") == expected
    assert header.read_bytes() in expected
    assert b"hidden" not in expected and b"class Token" not in expected
    for path in ("api.etsd", "api.d.ets"):
        (root / "app.ets").write_text("""module app
import { Named } from api
import { Token } from helper
function main(): void { console.log(new Named().read(new Token())) }
""")
        run(*configure(["app.ets"], {**deps, "api": path}), "app.ets", "--output=app.abc")
        execute("helper.abc", "api.abc")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    (root / "types.d.ets").write_text("module types\nexport type Count = int\nexport type Weight = double")
    run(*configure(["types.d.ets"]), "--declarations-only", "--declaration-output=types.etsd")
    (root / "app.ets").write_text("""module app
import { Count, Weight } from types
function value(n: Count, amount: Weight): Count { return n }
function main(): void { console.log(value(42, 0.5)) }
""")
    # In a batch the consumer is queued before the aliases' own module.
    for mode in ("app.ets", "--simultaneous"):
        run(*configure(["app.ets"], {"types": "types.etsd"}), mode, "--output=app.abc")
        execute()

    # Narrowing a generic value can emit a cast to the runtime Null
    # record without a single mention of its class in source.
    (root / "app.ets").write_text("""module app
function requireValue<T>(value: T, message?: string): void {
    if (value != undefined) return
    throw new Error(message ?? `missing '${value}'`)
}
function main(): void { requireValue(42); console.log(42) }
""")
    run(*configure(["app.ets"]), "app.ets", "--opt-level=1", "--output=app.abc")
    execute()


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg, plain = root / "config.json", root / "lib.d.ets"
    (root / "lib.ets").write_text("""module lib
export namespace Defaults {
    export const answer: int = 41
    export let offset: int = 0
}
""")
    run(*configure(["lib.ets"]), "lib.ets", "--output=lib.abc", "--generate-decl:enabled",
        f"--generate-decl:path={plain}", "--declaration-output=lib.etsd")
    assert "export const answer: int;" in plain.read_text()
    assert "export let offset: int;" in plain.read_text()
    for files, deps in [(["lib.ets"], {}), (["lib.d.ets"], {}), ([], {"lib": "lib.etsd"})]:
        args = [*configure(["app.ets", *files], deps), "app.ets", "--output=app.abc"]
        header = "module app\nimport { Defaults } from lib\nfunction main(): void "
        (root / "app.ets").write_text(header + "{ Defaults.offset = 1; console.log(Defaults.answer + Defaults.offset) }")
        run(*args)
        execute("lib.abc")
        (root / "app.ets").write_text(header + "{ Defaults.answer = 10 }")
        run(*args, error="ESE4001")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg, index = root / "config.json", root / "pair.etsd"
    for name in ("left", "right"):
        (root / f"{name}.d.ets").write_text(f"module {name}\nexport function read(): int")
    run(*configure(["left.d.ets", "right.d.ets"]), "--declarations-only", f"--declaration-output={index}")
    original = index.read_bytes()
    (root / "app.ets").write_text("module app\nimport { read } from left\nfunction f(): int { return read() }")
    client = [*configure(["app.ets"], {"left": index}), "app.ets", "--output=app.abc"]
    run(*client)
    expected = (root / "app.abc").read_bytes()
    # Truncated tables, corrupt root offsets and wrong file identifiers must
    # fail cleanly and leave the last successfully compiled client intact.
    # Keep offsets and string lengths valid while breaking the lookup order.
    key = b"\x04\x00\x00\x00left\x00"
    assert original.count(key) == 1
    assert b"function read(" in original
    for invalid in [b"", original[:7], original[:len(original) // 2], b"\xff" * 4 + original[4:],
                    original[:4] + b"ABCD" + original[8:],
                    original.replace(b"function read(", b"function nope("),
                    original.replace(key, key.replace(b"left", b"zzzz")),
                    original.replace(key, key.replace(b"left", b"a\x00bc"))]:
        index.write_bytes(invalid)
        run(*client, error="ESE702151")
        assert (root / "app.abc").read_bytes() == expected
    index.write_bytes(original.replace(b"module left", b"module peer"))
    run(*client, error="ESE1024130")
    assert (root / "app.abc").read_bytes() == expected
    index.write_bytes(original)
    run(*client)
    assert (root / "app.abc").read_bytes() == expected


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    client = "module app\nimport module api\nfunction main(): void { console.log(api.N.ready()) }"

    def unused(nested="", top=""):
        (root / "api.ets").write_text(f"""module api
export namespace N {{
    export function ready(): int {{ return 42 }}
    {nested}
}}
{top}
""")
        run(*configure(["api.ets"]), "api.ets", "--output=api.abc", "--declaration-output=api.etsd")
        (root / "api.ets").unlink()
        (root / "app.ets").write_text(client)
        report = run(*configure(["app.ets"], {"api": "api.etsd"}), "app.ets", "--output=app.abc", "--dump-perf-metrics")
        return syntax_counts(report)

    baseline = unused()
    assert baseline["@memory/parser.parsed_units"] > 0
    assert unused("export namespace Inner { export class Item { n: int = 20 } }",
                  "export namespace Cold { export namespace Leaf { export class Box { n: int = 22 } } }") == baseline
    (root / "app.ets").write_text("""module app
import { N, Cold } from api
function main(): void { console.log(new N.Inner.Item().n + new Cold.Leaf.Box().n) }
""")
    args = configure(["app.ets"], {"api": "api.etsd"})
    run(*args, "app.ets", "--output=app.abc")
    execute("api.abc")
    # A child cannot be indexed under a different namespace. Reject the
    # inconsistent directory even if the client never requests that child.
    index = root / "api.etsd"
    original = index.read_bytes()
    assert original.count(b"Cold.Leaf.Box") == 1
    index.write_bytes(original.replace(b"Cold.Leaf.Box", b"Cold.Peer.Box"))
    (root / "app.ets").write_text(client)
    run(*args, "app.ets", "--output=app.abc", error="ESE702151")
    assert unused(top="export default (42)") == baseline
    (root / "app.ets").write_text("module app\nimport answer from api\nfunction main(): void { console.log(answer) }")
    run(*configure(["app.ets"], {"api": "api.etsd"}), "app.ets", "--output=app.abc")
    execute("api.abc")
    assert unused("export enum State { READY = 2 }", """export default class Default { x: int = 39 }
export @interface Marker {}
export enum Code { OK = 1 }
""") == baseline
    # Each requested declaration must still bind and execute against the same library.
    (root / "app.ets").write_text("""module app
import Default, { Marker, Code, N } from api
@Marker class Tagged {}
function main(): void { console.log(new Default().x + N.State.READY.valueOf() + Code.OK.valueOf()) }
""")
    run(*configure(["app.ets"], {"api": "api.etsd"}), "app.ets", "--output=app.abc")
    execute("api.abc")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # Printing the inferred type must not resolve every exported variable
    # in the provider, even if the public spelling is an alias.
    def inferred(extra):
        source = root / "lib.ets"
        source.write_text(f"""module lib
export class Item {{ n: int = 42 }}
export function make(): Item {{ return new Item() }}
{extra}
""")
        run(*configure([source.name]), source, "--declarations-only", "--declaration-output=lib.etsd")
        source.unlink()
        results = []
        aliases = "Item as Public, make" + (", Cold as Unused" if extra else "")
        for clause, spelling in [("", "lib.Item"), ("export * from lib", "api.Item"),
                                 (f"export {{ {aliases} }} from lib", "api.Public")]:
            deps = {"lib": "lib.etsd"}
            if clause:
                facade = root / "api.ets"
                facade.write_text("module api\n" + clause)
                run(*configure([facade.name], deps), facade, "--declarations-only", "--declaration-output=api.etsd")
                facade.unlink()
                deps["api"] = "api.etsd"
            via = "api" if clause else "lib"
            (root / "app.ets").write_text(f"module app\nimport module {via}\nexport default ({via}.make())")
            report = run(*configure(["app.ets"], deps), "app.ets", "--output=app.abc",
                         "--declaration-output=app.etsd", "--dump-perf-metrics")
            published = (root / "app.etsd").read_bytes()
            assert f"export default const: {spelling};".encode() in published
            results.append((syntax_counts(report), published))
        return results

    assert inferred("") == inferred("export class Cold {}")
    (root / "app.ets").write_text("module app\nimport { Unused } from api\nfunction make(): Unused { return new Unused() }")
    run(*configure(["app.ets"], {"api": "api.etsd", "lib": "lib.etsd"}), "app.ets", "--output=app.abc")

    # Keep one module request but grow both the imported names and the
    # signatures referring to them. Only the requested signature is syntax.
    def imported(extra):
        extra_binding = ", Cold as Unused" if extra else ""
        extra_function = "export function cold(): Unused { return new Unused() }" if extra else ""
        source = root / "api.ets"
        source.write_text(f"""module api
import {{ Item as Public{extra_binding} }} from lib
export function make(): Public {{ return new Public() }}
{extra_function}
""")
        run(*configure([source.name], {"lib": "lib.etsd"}), source, "--declarations-only", "--declaration-output=api.etsd")
        source.unlink()
        (root / "app.ets").write_text("module app\nimport { make } from api\nfunction f(): int { return make().n }")
        args = configure(["app.ets"], {"api": "api.etsd", "lib": "lib.etsd"})
        return syntax_counts(run(*args, "app.ets", "--output=app.abc", "--dump-perf-metrics"))

    assert imported(False) == imported(True)
    (root / "app.ets").write_text("module app\nimport { cold } from api\nfunction f(): void { cold() }")
    client = [*configure(["app.ets"], {"api": "api.etsd", "lib": "lib.etsd"}), "app.ets", "--output=app.abc"]
    run(*client)
    # Corrupt only the module request offset. The table still verifies as a
    # FlatBuffer, but the client must reject the out-of-range byte position.
    index = root / "api.etsd"
    original = index.read_bytes()
    text = original.index(b"'use static'")
    start = original.index(b"import {", text) - text
    request = original.index(b"from lib;", text) + len(b"from ") - text
    coordinates = struct.pack("<II", start, request)
    assert original.count(coordinates) == 1
    index.write_bytes(original.replace(coordinates, struct.pack("<II", start, len(original))))
    run(*client, error="ESE702151")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    deps = {}

    def build(module, source, error=None):
        path = root / (module + ".ets")
        path.write_text(f"module {module}\n{source}\n")
        available = {name: index for name, index in deps.items() if name != module}
        index = root / (module + ".etsd")
        run(*configure([path.name], available), path, f"--output={module}.abc",
            f"--declaration-output={index}", error=error)
        path.unlink()
        if error is None:
            deps[module] = index

    def client(name, expression, error=None):
        (root / "app.ets").write_text(f"module app\nimport {{ {name} }} from facade\n"
                                      f"function main(): void {{ console.log({expression}) }}")
        run(*configure(["app.ets"], deps), "app.ets", "--output=app.abc", error=error)
        if error is None:
            execute("facade.abc", "alpha.abc", "beta.abc")

    a = "export class First {}"
    b = "export class Item { n: int = 42 }"
    facade = "export * from alpha\nexport * from beta\nexport function ready(): int { return 42 }"
    build("alpha", a)
    build("beta", b)
    build("facade", facade)
    published = deps["facade"].read_bytes()
    assert b"export *" not in published and b"export { Item } from beta" in published
    client("Item", "new Item().n")
    original = (root / "app.abc").read_bytes()
    build("alpha", a + "\nexport class Item { n: int = 3 }\nexport class Extra {}")
    client("ready", "ready()")
    client("Item", "new Item().n")
    assert (root / "app.abc").read_bytes() == original
    client("Extra", "new Extra()", error="ESE0356")
    build("facade", facade, error="ESE685267")
    assert deps["facade"].read_bytes() == published
    build("beta", "export class Removed {}")
    client("ready", "ready()")
    client("Item", "new Item().n", error="ESE0356")
    build("beta", b)
    client("Item", "new Item().n")
    assert (root / "app.abc").read_bytes() == original

    # A stable name on an intermediate edge is not sufficient. Both
    # providers still export Item after the intermediate alias is retargeted.
    build("bridge", "export { Item as Public } from beta")
    build("facade", "export { Public as Item } from bridge")
    build("bridge", "export { Item as Public } from alpha")
    client("Item", "new Item().n", error="ESE0356")
    build("bridge", "export { Item as Public } from beta")
    (root / "app.ets").write_text("""module app
import { Item } from facade
function main(): void { console.log(new Item().n) }
""")
    run(*configure(["app.ets"], deps), "app.ets", "--output=app.abc")
    execute("facade.abc", "bridge.abc", "beta.abc")

    first = "export function read(x: string): int { return 40 }"
    second = "export function read(x: Object): int { return 2 }"
    build("alpha", first)
    build("facade", "export * from alpha\nexport function ready(): int { return 42 }")
    build("alpha", second + "\n" + first)

    def call(imports, body, error=None):
        (root / "app.ets").write_text(f"module app\n{imports}\nfunction main(): void {{ {body} }}")
        run(*configure(["app.ets"], deps), "app.ets", "--output=app.abc", error=error)
        if error is None:
            execute("facade.abc", "alpha.abc", *(["tokens.abc"] if (root / "tokens.abc").exists() else []))

    direct = "import { read as current } from alpha"
    old = "import { read } from facade"
    for imports in (direct + "\n" + old, old + "\n" + direct):
        call(imports, 'console.log(read("x") + current("x"))')
    call(old, 'let ref: (x: string) => int = read; console.log(ref("x") + 2)')
    call("import * as api from facade", 'console.log(api.read("x") + 2)')
    build("bridge", "export * from facade")
    (root / "app.ets").write_text("""module app
import { read } from bridge
function main(): void { console.log(read("x") + 2) }
""")
    run(*configure(["app.ets"], deps), "app.ets", "--output=app.abc")
    execute("bridge.abc", "facade.abc", "alpha.abc")
    build("alpha", second)
    client("ready", "ready()")
    call(old, 'console.log(read("x"))', error="ESE1024136")
    build("alpha", first.replace("x: string", "renamed: string"))
    call(old, 'console.log(read("x") + 2)')

    # A facade that published two overloads retains their order and requires
    # both, even if a remaining overload would also accept this expression.
    build("alpha", first + "\n" + second)
    build("facade", "export { read as old } from alpha")
    build("alpha", second + "\n" + first)
    call(direct + "\nimport { old } from facade", 'console.log(old("x") + current("x"))')
    build("alpha", second)
    call("import { old } from facade", 'console.log(old("x"))', error="ESE1024136")

    # Type parameter names are immaterial. Two applications of the same
    # generic class have one erased descriptor but different source types.
    build("alpha", "export function read<T>(x: T): T { return x }")
    build("facade", "import { read } from alpha\nexport { read as default }")
    build("alpha", "export function read<N>(x: N): N { return x }")
    call("import read from facade", "console.log(read<int>(42))")
    build("alpha", "export function read(x: Array<string>): int { return 42 }")
    build("facade", "export { read as foo } from alpha")
    call("import { foo } from facade", 'console.log(foo(["x"]))')
    build("alpha", "export function read(x: Array<int>): int { return 42 }")
    call("import { foo } from facade", "console.log(foo([32]))", error="ESE1024136")

    # The missing name would otherwise fall back to the prelude's String.
    # An obsolete overload must not silently disappear from the group either.
    build("tokens", "export class Token {}")
    build("facade", """import { Token as String } from tokens
export function ready(): int { return 42 }
export function process(t: String): int { return 1 }
export function process(t: int): int { return t }
export class Holder extends String {}
export namespace Nested {
    export function use(t: String): int { return 1 }
    export function read(): int { return 42 }
}""")
    token_file = deps.pop("tokens")
    for missing in ({}, {"tokens": root / "gone.etsd"}):
        deps.update(missing)
        call("import { ready } from facade", "console.log(ready())")
        call("import module facade", "console.log(facade.Nested.read())")
        call("import { process } from facade", "console.log(process(42))", error="ESE0360")
        call("import { Holder } from facade", "console.log(new Holder())", error="ESE0360")
        call("import module facade", 'console.log(facade.Nested.use("x"))', error="ESE0360")
    deps["tokens"] = token_file
    (root / "app.ets").write_text("""module app
import { process } from facade
function main(): void { console.log(process(42)) }
""")
    run(*configure(["app.ets"], deps), "app.ets", "--output=app.abc")
    execute("facade.abc", "tokens.abc")

    for statement, spelling, missing in [
        ("import { Token } from tokens", "Token", "ESE0360"),
        ("import * as T from tokens", "T.Token", "ESE0360"),
        ("import module tokens", "tokens.Token", "ESE0371"),
    ]:
        build("facade", f"""{statement}
export type Alias = {spelling}
export namespace Outer {{
    export namespace Inner {{
        export class Item {{ n: int = 42 }}
        export function use(t: Alias): int {{ return 42 }}
        export function ready(): int {{ return 42 }}
    }}
}}""")
        del deps["tokens"]
        namespace = "import module facade"
        call(namespace, "console.log(new facade.Outer.Inner.Item().n)")
        call(namespace, "console.log(facade.Outer.Inner.ready())")
        call(namespace, "console.log(facade.Outer.Inner.use(42))", error=missing)
        deps["tokens"] = token_file
        call(namespace, "console.log(facade.Outer.Inner.use(42))", error="ESE0046")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    # The first edge out of either side points back into the cycle. A
    # shortest route to the declaration also collapses the diamond below it.
    graph = {"alpha": "export * from beta\nexport * from left",
             "beta": "export * from alpha\nexport * from right",
             "left": "export * from origin", "right": "export * from origin",
             "outer": "export * from aliasing\nexport * from alpha",
             "aliasing": "export {Item} from outer",
             "another": "export * from localalias\nexport * from outer",
             "localalias": "import { Item as X } from another\nexport { X as Item }",
             "origin": "export class Item { n: int = 42 }\nexport default class Hidden {}"}
    for module, text in graph.items():
        (root / f"{module}.ets").write_text(f"module {module}\n{text}")
    files = [f"{name}.ets" for name in graph]
    run(*configure(files), "--simultaneous", "--output=graph.abc", "--declaration-output=graph.etsd")
    published = (root / "graph.etsd").read_bytes()
    run(*configure(files[::-1]), "--declarations-only", "--declaration-output=graph.etsd")
    assert (root / "graph.etsd").read_bytes() == published
    for path in files:
        (root / path).unlink()
    deps = dict.fromkeys(graph, "graph.etsd")
    (root / "app.ets").write_text("""module app
import { Item } from alpha
import { Item as Peer } from beta
import { Item as First } from aliasing
import { Item as Last } from localalias
function main(): void {
    let x: Peer = new Item()
    let y: First = x
    let z: Last = y
    console.log(z.n)
}
""")
    args = configure(["app.ets"], deps)
    run(*args, "app.ets", "--output=app.abc")
    execute("graph.abc")
    (root / "app.ets").write_text("module app\nimport Missing from alpha")
    run(*args, "app.ets", "--output=app.abc", error="ESE0358")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory).resolve()
    cfg = root / "config.json"
    (root / "api.ets").write_text("""module api
export enum Color { Red, Blue }
export interface Options { name?: string }
export function red(): Color { return Color.Red }
export function answer(value: int = 42): int { return value }
""")
    run(*configure(["api.ets"]), "api.ets", "--output=api.abc", "--declaration-output=api.etsd",
        "--generate-decl:enabled", "--generate-decl:path=api.d.ets")
    header = (root / "api.d.ets").read_text()
    assert "value?: int" in header and "gensym" not in header, header
    (root / "api.ets").unlink()
    run(*configure(["api.d.ets"]), "api.d.ets", "--declarations-only", "--declaration-output=copy.etsd")
    (root / "api.d.ets").unlink()
    (root / "app.ets").write_text("""module app
import { Color, Options, red, answer } from api
class Empty implements Options {}
function main(): void {
    let options: Options = new Empty()
    if (red() == Color.Red && options.name == undefined) { console.log(answer()) }
}
""")
    for path in ("api.etsd", "copy.etsd"):
        run(*configure(["app.ets"], {"api": path}), "app.ets", "--output=app.abc")
        execute("api.abc")


# The serialization fixtures cover primitive and generic signatures, overloads,
# enums and annotations. Publishing the same API three ways must agree exactly.
fixtures = Path(__file__).resolve().parents[1] / "metadata/testData"
clients = {
    "basic_calls": ("""console.log(result + b + first + pair[0] + pair[1] + length)
    console.log(c + second + text + describe(label))
    console.log(defaultValue)
    console.log(offset)""", "23\nvaluetextfirstLast\n42\n1234567890123"),
    "complex_calls": ("", "Test\nHello\n-2\nabc"),
    "metadata_not_supported": ("console.log(new MyClass() instanceof MyClass)", "true"),
}
providers = [fixtures / "abc/common.ets", *sorted(fixtures.glob("serialization/*.ets")),
             *(fixtures / "import" / case / "lib.ets" for case in clients)]
for fixture in providers:
    with tempfile.TemporaryDirectory(dir=work) as directory:
        root = Path(directory).resolve()
        cfg = root / "config.json"
        source, header, binary = root / "lib.ets", root / "lib.d.ets", root / "lib.abc"
        source.write_bytes(fixture.read_bytes())
        args = configure([source.name])
        run(*args, source, "--output=lib.abc", "--declaration-output=lib.etsd",
            "--generate-decl:enabled", "--generate-decl:path=lib.d.ets")
        image = binary.read_bytes()
        binary.unlink()
        contract = (root / "lib.etsd").read_bytes()
        assert header.read_bytes() in contract, fixture
        run(*args, source, "--declarations-only", "--declaration-output=source.etsd")
        assert (root / "source.etsd").read_bytes() == contract, fixture
        source.unlink()
        run(*configure([header.name]), header, "--declarations-only", "--declaration-output=copy.etsd")
        assert (root / "copy.etsd").read_bytes() == contract, fixture
        header.unlink()
        if fixture.parent.name not in clients:
            continue
        body, expected = clients[fixture.parent.name]
        client = fixture.with_name("main.ets").read_text()
        (root / "app.ets").write_text(f"module app\n{client}\nfunction main(): void {{ {body} }}")
        args = configure(["app.ets"], {"lib": "copy.etsd"})
        for level in ("--opt-level=0", "--opt-level=1"):
            run(*args, "app.ets", level, "--output=app.abc")
            binary.write_bytes(image)
            execute("lib.abc", expected=expected)
            binary.unlink()
