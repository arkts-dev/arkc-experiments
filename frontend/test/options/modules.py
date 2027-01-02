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


"""Compile ordered modules through roots, project inputs and declaration files."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile


compiler, runtime, stdlib, base_config, work = map(Path, sys.argv[1:])


def run(*args, error=None):
    result = subprocess.run(args, text=True, capture_output=True, timeout=60)
    text = result.stdout + result.stderr
    if error is None:
        assert result.returncode == 0, text
    else:
        assert result.returncode > 0 and error in text, text
    return text


def execute(entry, *libraries, expected="ready\n25 13"):
    args = ["--panda-files=" + str(lib) for lib in libraries]
    output = run(runtime, "--boot-panda-files=" + str(stdlib), "--load-runtimes=ets",
                 "--compiler-enable-jit=false", "--compiler-enable-osr=false", *args, entry, "app")
    assert output.strip() == expected, output


def publish(*args, output, index):
    """Compare the checked contract with and without code generation."""
    run(*args, f"--output={output}", f"--declaration-output={index}")
    contract = index.with_suffix(".only.etsd")
    run(*args, "--declarations-only", f"--declaration-output={contract}")
    assert contract.read_bytes() == index.read_bytes()
    return contract


# The optional store accounting must leave the emitted program unchanged.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, binary = root / "app.ets", root / "app.abc"
    source.write_text("module app\nexport function add(x: int): int { return x + 1 }")
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}", source, f"--output={binary}"]
    assert "@memory/" not in run(*args)
    expected = binary.read_bytes()
    binary.unlink()
    report = run(*args, "--dump-perf-metrics")
    assert binary.read_bytes() == expected
    stores = {}
    for line in report.splitlines():
        if line.startswith("@memory/"):
            name, *fields = line.split()
            usage = dict(field.split("=") for field in fields)
            assert 0 <= int(usage["used_bytes"]) <= int(usage["capacity_bytes"]), line
            stores[name] = int(usage["count"])
    for store in ["arena", "source.pages", "tir.allocated_values", "assembly.instructions", "imports.input_buffers"]:
        assert stores.get("@memory/" + store, 0) > 0, stores
    assert "@memory/source.saved_ranges" in stores and "@memory/source.lines" in stores
    assert any(key.startswith("@memory/ast.") for key in stores)
    assert "@memory/relation.identical" in stores


# Request only the signatures and type bodies that the consumer needs.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "entry.ets"
    lib, app = root / "library.abc", root / "app.abc"
    cfg, index = root / "config.json", root / "library.etsd"
    args = [compiler, "--extension=ets", "--thread=0"]
    source.write_text("""module library
export interface Item<T> { value: T }
export class NumberItem implements Item<int> { value: int = 41 }
export class Unused { value: int = 0 }
export namespace Nested {
    export function read<T>(item: Item<T>): T { return item.value }
}
export function add(n: int): int { return n + 1 }
export function add(n: int, step: int): int { return n + step }
export function skip(): void {}
""")
    contract = publish(*args, f"--arktsconfig={base_config}", source, output=lib, index=index)
    for path in (contract, index):
        dependency = {"path": str(path)}
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name],
                                  "compilerOptions": {"dependencies": {"library": dependency}}}))
        deferred = []
        for body, expected in [
            ('console.log("ready")', "ready"),
            ('console.log(library.add(41), library.add(40, 2))', "42 42"),
            ("""let v: library.Item<int> = new library.NumberItem()
    console.log(library.add(library.Nested.read<int>(v)))""", "42"),
        ]:
            entry.write_text("module app\nimport module library\nfunction main(): void {\n    " + body + "\n}\n")
            report = run(*args, f"--arktsconfig={cfg}", entry, f"--output={app}", "--ast-verifier:phases=each",
                         "--dump-perf-metrics")
            execute(app, lib, expected=expected)
            deferred.append({key: int(count.split("=")[1]) for key, count, *_ in
                             (line.split() for line in report.splitlines() if line.startswith("@memory/parser."))})
        unused, functions, types = deferred
        pending = "@memory/parser.pending_declarations"
        parsed = "@memory/parser.parsed_units"
        assert unused[pending] > functions[pending] > types[pending], deferred
        assert functions[parsed] == unused[parsed] + 1, deferred  # Both overloads share one complete unit.
        assert types[parsed] >= functions[parsed] + 3, deferred  # Interface, class and Nested.read.


# A checked import shadows the prelude on first use. A removed declaration
# must be diagnosed when the client needs the affected signature.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    cfg, entry, app = root / "config.json", root / "entry.ets", root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]
    dates = "export class Date { value: int = 41 }\n"
    other = "export class Other {}\n"
    default = "export default class Step { n: int = 1 }\n"
    count = "export function count(): int { return 1 }\n"
    sources = {
        "storage": dates + other + default + count,
        "options": "export class Options {}\n",
        "facade": """import Step, { Date, Other } from storage
export { Date as Moment }
export { count } from storage
export * from storage
export * from options
export function read(x: Date, inc: Step): int { return x.value + inc.n }
export function cold(x: Other): Other { return x }
export function ready(): int { return 7 }
""",
    }

    def produce(name, body):
        source = root / f"{name}.ets"
        source.write_text(f"module {name}\n" + body)
        files = [f"{n}.ets" for n in sources] if name == "facade" else [source.name]
        cfg.write_text(json.dumps({"extends": str(base_config), "files": files}))
        publish(*args, source, output=root / f"{name}.abc", index=root / f"{name}.etsd")

    for name, body in sources.items():
        produce(name, body)
    for replacement, use, error in [(None, None, None), (dates + default + count, "cold", "ESE0356"),
                                    (dates + other + count, "read", "ESE0358"),
                                    (dates + other + default, "count", "ESE0356"),
                                    (sources["storage"] + sources["options"], None, None)]:
        if replacement:
            produce("storage", replacement)
        for suffix in (".only.etsd", ".etsd"):
            deps = {name: {"path": str(root / (name + suffix))} for name in sources}
            cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name],
                                       "compilerOptions": {"dependencies": deps}}))
            if error:
                entry.write_text("module app\nimport { ready } from facade\nfunction main() { ready() }")
                run(*args, entry, f"--output={app}")
                entry.write_text(f"module app\nimport {{ {use} }} from facade\nfunction main() {{ let f = {use} }}")
                errors = run(*args, entry, f"--output={app}", error=error)
                assert errors.count("error E") == 1, errors
            else:
                entry.write_text("""module app
import { Moment, read, count } from facade
import Step from storage
function main(): void { console.log(read(new Moment(), new Step()) + count()) }
""")
                run(*args, entry, f"--output={app}", "--ast-verifier:phases=each")
                execute(app, *(root / f"{n}.abc" for n in sources), expected="43")

    # Only rebuilding the original wildcard clauses sees the competing Options.
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [f"{n}.ets" for n in sources]}))
    run(*args, root / "facade.ets", f"--output={root / 'rebuilt.abc'}", error="ESE685267")


# An identifier in a part uses that file's line starts, even when the root is shorter.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source = root / "app.ets"
    source.write_text('module app with "./part.ets"\n')
    (root / "part.ets").write_text("module app part\n\n  class Example {}\n")
    tree = json.loads(run(compiler, "--extension=ets", f"--arktsconfig={base_config}", source,
                          "--parse-only", "--dump-ast"))
    name = tree["statements"][0]["definition"]["id"]
    assert name["name"] == "Example", name
    assert name["loc"]["start"] == {"program": "part.ets", "line": 3, "column": 9}, name
    assert name["loc"]["end"] == {"program": "part.ets", "line": 3, "column": 16}, name


# Enum layout sees the same imported names as a later type annotation.
# Selective imports introduce only the local name. A qualified import also
# introduces the first component when the ancestor module does not exist.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "items.ets", root / "app.ets"
    source.write_text("module int.items\nexport class Key {}")
    cfg = root / "arktsconfig.json"
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, source.name]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}", entry, f"--output={root}/app.abc"]
    for request in ["int.items", '"./items"']:
        entry.write_text(f"module app\nimport {{ Key }} from {request}\nenum E: int {{ A = 0 }}")
        run(*args)
        for binding in [f"import module {request}", f"import {{ Key as int }} from {request}"]:
            entry.write_text(f"module app\n{binding}\nenum E: int {{ A = 0 }}")
            run(*args, error="ESE769229")
    entry.write_text("module int.app\nenum E: int { A = 0 }")
    run(*args, error="ESE769229")


# Ambient indexers describe the same methods as the implementation. Resolve
# the key in the declaration's scope, even when it shadows a standard name.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, lib = root / "impl.ets", root / "lib.abc"
    header, entry, app = root / "api.d.ets", root / "main.ets", root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}"]
    source.write_text("""module tables
export class int {}
export class Table<K> {
    private item: string = ""
    $_get(key: K): string { return this.item }
    $_set(key: K, value: string): void { this.item = value }
}
""")
    run(*args, source, f"--output={lib}")
    entry.write_text("""module app
import { Table, int as Key } from "./api"
function main(): void {
    let table = new Table<Key>()
    let key = new Key()
    table[key] = "class"
    let flags = new Table<boolean>()
    flags[true] = "boolean"
    console.log(table[key], flags[true])
}
""")
    for key in ["K", "int"]:
        header.write_text(f"""module tables
export class int {{ constructor() }}
export class Table<{key}> {{
    constructor()
    [key: {key}]: string
}}
""")
        run(*args, entry, f"--output={app}")
        execute(app, lib, expected="class boolean")

    entry.write_text("""module app
import { Table, int as Key } from "./api"
function read(table: Table<Key>): string { return table[42] }
""")
    run(*args, entry, f"--output={app}", error="ESE0046")


# Only an import binding exposes a name. Loading a module as an implementation
# dependency or explicitly initializing it does not bind its declared path.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry = root / "entry.ets"
    facade = root / "facade.ets"
    (root / "hidden.ets").write_text("module behind.scene\nexport class Item {}\n")
    args = [compiler, "--extension=ets", f"--arktsconfig={base_config}", entry, f"--output={root / 'app.abc'}"]
    for dependency in ('', 'import { Item } from "./hidden"'):
        facade.write_text(f'module facade\n{dependency}\nexport function f(): int {{ return 1 }}\n')
        for initialize in ('', 'initModule("./hidden")'):
            entry.write_text(f'''module app
import {{ f }} from "./facade"
{initialize}
function main(): void {{ let item = new behind.scene.Item() }}
''')
            errors = run(*args, error="ESE0371: Cannot find type 'behind'.")
            assert errors.count("error E") == 1, errors


# The producer lowers defaults into the body. An importing compiler binds
# the same defaults in the signature, including reads of later parameters.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    cfg = root / "config.json"
    cfg.write_text(json.dumps({"extends": str(base_config), "files": ["api.ets", "app.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]
    (root / "app.ets").write_text("module app\nimport { read } from api\nfunction main() { read() }")
    for params in ("x: int = y ?? 0, y?: int", "x: int = y.length, ...y: int[]"):
        (root / "api.ets").write_text(f"module api\nconst y = 42\nexport function read({params}): int {{return x}}")
        for module in ("api", "app"):
            errors = run(*args, root / f"{module}.ets", f"--output={root / module}.abc",
                         error="ESE0365: Variable 'y' is accessed before initialization.")
            assert errors.count("error E") == 1, errors


# A qualified name starts with the nearest binding, even when an outer
# namespace has the requested member. Signature annotations precede the
# parameter scope, including annotations on nested function types.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    api, entry = root / "api.ets", root / "entry.ets"
    lib, app = root / "api.abc", root / "app.abc"
    cfg, decl, index = root / "config.json", root / "api.d.ets", root / "api.etsd"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [api.name]}))
    api.write_text("""module items
import * as Core from std.core
export class Promise<T> { value: int = 35 }
export class Awaited<T> { value: int = 11 }
export class std {}
export async function fetch(x: int = 7): Core.Promise<int> {
    return await Core.Promise.resolve<int>(x)
}
export class Item {
    value: int = 17
}
function make(): Item { return new Item() }
let base: int = 5
let count = 0
function next(): int { return ++count }
export function pattern(): int { return first + last + count }
const [first, , last]: int[] = [next(), next(), next()]
export function size(values: int[] = [1, 2], n: int = values.length): int { return n }
export function select(Item: Item = make(), get: () => int = (): int => base): Item {
    let base: int = 100
    Item.value += get()
    return Item
}
""")
    contract = publish(*args, api, "--generate-decl:enabled", f"--generate-decl:path={decl}", output=lib, index=index)
    header = decl.read_text()
    assert "Item?: Item" in header and "get?:" in header, header
    assert "make()" not in header and "base" not in header, header
    assert all(name not in header for name in ("gensym", "first", "last", "next")), header
    assert "fetch(x?: int): Core.Promise<int>" in header, header

    for mode in ("source", "plain", "only", "index"):
        project = {"extends": str(base_config), "files": [entry.name]}
        if mode == "source":
            project["files"].append(api.name)
        elif mode == "plain":
            api.unlink()
            project["files"].append(decl.name)
        else:
            dependency = {"path": str(index if mode == "index" else contract)}
            if mode == "only":
                decl.unlink()
            project["compilerOptions"] = {"dependencies": {"items": dependency}}
        cfg.write_text(json.dumps(project))
        consume = [*args, entry, f"--output={app}"]
        entry.write_text("""module app
import * as Q from items
function select(Q: Q.Item, f: (x: Q.Item) => Q.Item): Q.Item { return f(Q) }
function main(): void {
    let item = select(Q.select(), (x: Q.Item): Q.Item => x)
    console.log(item.value, Q.select(undefined, (): int => 8).value, Q.size(), Q.size([1]))
}
""")
        run(*consume)
        execute(app, lib, expected="22 25 2 1")

        # A private pattern contributes no exported names. Its initializer runs once.
        entry.write_text("""module app
import {pattern} from items
function main(): void { console.log(pattern(), pattern()) }
""")
        run(*consume)
        execute(app, lib, expected="7 7")

        # A generated async result keeps its standard type when source lookup
        # hides both the short name and the root of the standard path.
        entry.write_text("""module app
import * as Core from std.core
import { Promise, Awaited, std, fetch } from items
async function inferred() { return 8 }
async function main(): Core.Promise<void> {
    let v: Promise<int> = new Promise<int>()
    let a: Awaited<string> = new Awaited<string>()
    let p: Core.Promise<int> = inferred()
    console.log(v.value + await fetch(), a.value, await p)
}
""")
        run(*consume)
        execute(app, lib, expected="42 11 8")
        entry.write_text("""module app
import { Promise } from items
async function f(): Promise<int> { return 7 }
""")
        errors = run(*consume, error="ESE0001: An async function must return a 'Promise'.")
        assert errors.count("error E") == 1, errors

        for imp, name in (("import * as Q from items", "Q"), ("import module items", "items")):
            for statement in ("let x: NAME.Item", "let x = new NAME.Item()", "let f = () => new NAME.Item()"):
                entry.write_text(f"""module app
{imp}
function test(): void {{
    let {name}: int = 1
    {statement.replace("NAME", name)}
}}
""")
                errors = run(*consume, error=f"ESE936923: '{name}' names a value and cannot be used as a type.")
                assert errors.count("error E") == 1, errors
            entry.write_text(f"module app\n{imp}\nfunction test({name}: int): void {{ {name}.select() }}\n")
            errors = run(*consume, error="Property 'select' does not exist on type 'Int'.")
            assert errors.count("error E") == 1, errors


# Dotted operands select declared modules. They introduce only the requested
# local bindings and never consult a lexical variable with the same spelling.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, facade = root / "shapes.ets", root / "public.ets"
    entry, app = root / "client.ets", root / "app.abc"
    cfg = root / "arktsconfig.json"
    lib, decl, index = root / "shapes.abc", root / "api.d.ets", root / "shapes.etsd"
    args = [compiler, "--extension=ets", "--thread=0"]
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    source.write_text('''module graphics.geometry
console.log("init")
export class Point { x: int = 37 }
export default function make(): Point { return new Point() }
''')
    contract = publish(*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                       f"--generate-decl:path={decl}", output=lib, index=index)
    facade.write_text('''module api
export * as Geo from graphics.geometry
export { Point as Vertex } from graphics.geometry
''')
    project = {"extends": str(base_config), "files": [entry.name, facade.name, source.name]}
    cfg.write_text(json.dumps(project))
    entry.write_text('''module app
import { Point } from graphics.geometry
function main(): void { let p: graphics.geometry.Point = new Point() }
''')
    run(*consume, error="ESE0371: Cannot find type 'graphics'.")
    entry.write_text('module app\nimport { Point } from graphics\n')
    run(*consume, error="ESE0360: Cannot find imported module 'graphics'.")
    entry.write_text('module app\nimport { Point } from graphics/geometry\n')
    run(*consume, error="ESY1024128")
    entry.write_text('module app\nimport { Point } from graphics.\n')
    run(*consume, error="ESY0122: Expected a module name.")
    entry.write_text('module app\nimport * as Self from app\n')
    run(*consume, error="ESY175127")
    run(*args, f"--arktsconfig={base_config}", entry, f"--output={app}", error="ESY175127")
    entry.write_text('module app\nimport { Point } from graphics /*x*/ . geometry ;\n')
    phase = "plugins-after-parse"
    dump = run(*consume, "--exit-after-phase", phase, "--dump-after-phases", phase)
    tree, _ = json.JSONDecoder().raw_decode(dump.split("\n", 1)[1])
    operand = tree["statements"][0]["source"]
    assert operand["type"] == "ModuleName" and operand["name"] == "graphics.geometry", operand
    line = entry.read_text().splitlines()[1]
    loc = operand["loc"]
    assert line[loc["start"]["column"] - 1:loc["end"]["column"] - 1] == "graphics /*x*/ . geometry", loc
    text = run(*consume, "--exit-after-phase", phase, "--dump-ets-src-after-phases", phase)
    assert "from graphics.geometry;" in text, text
    # A selector has the range of its name, independent of the preceding dot and comments.
    for request in ('"std/core"', 'std.core'):
        entry.write_text(f'''module app
import * as C from {request}
console.log(C. /* gap */ Int.toInt(4))
function main(): void {{}}
''')
        dump = run(*consume, "--exit-after-phase", phase, "--dump-after-phases", phase)
        tree, _ = json.JSONDecoder().raw_decode(dump.split("\n", 1)[1])
        arg = tree["statements"][1]["expression"]["arguments"][0]
        loc = arg["callee"]["object"]["property"]["loc"]
        line = entry.read_text().splitlines()[2]
        assert line[loc["start"]["column"] - 1:loc["end"]["column"] - 1] == "Int", loc
        run(*consume)
        execute(app, expected="4")

    exact = "import make, { Point as P } from graphics.geometry"
    # A previous locator lookup must never add a provider to the compilation inputs.
    project["files"] = [entry.name]
    cfg.write_text(json.dumps(project))
    quoted = 'import * as Local from "./shapes"'
    for first, second in [(exact, quoted), (quoted, exact)]:
        entry.write_text(f"module app\n{first}\n{second}\n")
        run(*consume, error="ESE0360: Cannot find imported module 'graphics.geometry'.")
    for inputs, options, locator in [
        ([source.name], {}, "./shapes"),
        ([], {"paths": {"graphics.geometry": [str(decl)]}}, "./api.d.ets"),
        ([], {"dependencies": {"graphics.geometry": {"path": str(decl)}}}, "./api.d.ets"),
        ([decl.name], {}, "./api.d.ets"),
        ([], {"dependencies": {"graphics.geometry": {"path": str(contract)}}}, "graphics.geometry"),
        ([], {"dependencies": {"graphics": {"path": str(index)}}}, "graphics/geometry")
    ]:
        project["files"] = [entry.name, facade.name, *inputs]
        project["compilerOptions"] = options
        cfg.write_text(json.dumps(project))
        quoted = f'import * as G from "{locator}"'
        for first, second in [(exact, quoted), (quoted, exact)]:
            entry.write_text(f'''module app
{first}
{second}
import type {{ Point as T }} from graphics.geometry
import {{ Geo, Vertex }} from api
import * as Core from std.core
const graphics: int = 5
function main(): void {{
    let a: T = make()
    let b: P = new Geo.Point()
    let c: Vertex = new G.Point()
    console.log(a.x + graphics, b.x, c.x, Core.Int.toInt(4))
}}
''')
            run(*consume, "--ast-verifier:phases=each")
            execute(app, lib, expected="init\n42 37 37 4")
        for request in ("graphics.geometry", f'"{locator}"'):
            entry.write_text(f'''module app
import type from {request}
function main() {{ console.log(type().x) }}
''')
            run(*consume, "--ast-verifier:phases=each")
            execute(app, lib, expected="init\n37")
        if inputs:
            (root / inputs[0]).unlink()


    # A correct index key cannot vouch for the header of its declaration.
    content = index.read_bytes()
    marker = b"module graphics.geometry"
    assert content.count(marker) == 1
    index.write_bytes(content.replace(marker, b"module graphics.mismatch"))
    entry.write_text("module app\n" + exact + "\n")
    errors = run(*consume, error="ESE1024130")
    assert "graphics.geometry" in errors and "graphics.mismatch" in errors, errors


# A modifier belongs to the clause or to exactly one specifier. In particular,
# moving 'type default as D' out of braces would affect every other binding.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "source.ets", root / "entry.ets"
    header, index = root / "api.d.ets", root / "api.etsd"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}", entry,
            f"--output={root / 'entry.abc'}"]
    source.write_text("""module library
export @interface Marker {}
export default class Entry {}
export class Visible {}
export class Other {}
""")
    clauses = (
        'import { type default as D, type Visible as Point, Other } from "./source"',
        'export { type Point, Other, type D }',
        'export { type Visible as T, Other as Q } from "./source"',
        'export type { Visible as Shape } from "./source"',
        'export type { D as Named }',
    )
    entry.write_text("module app\n" + "\n".join(clauses) +
                     "\nexport function f(a: Point, b: Other, c: D): Point { return a }\n")
    syntax = run(*args, "--parse-only", "--dump-ast")
    tree, _ = json.JSONDecoder().raw_decode(syntax)
    imported, forwarded, whole = tree["statements"][:3]
    assert [s.get("typeOnly", False) for s in imported["specifiers"]] == [True, True, False], imported
    assert "typeOnly" not in forwarded and whole["typeOnly"], tree
    assert forwarded["ets_import_declarations"]["specifiers"][0]["typeOnly"], forwarded
    run(*args, "--ast-verifier:phases=each", "--generate-decl:enabled", f"--generate-decl:path={header}",
        f"--declaration-output={index}")
    for clause in clauses:
        assert clause in header.read_text(), header.read_text()
        assert clause.encode() in index.read_bytes(), clause

    for clause in ("type { Marker }", "{ type Marker, Other }", "{ Other, type Marker }"):
        entry.write_text(f'module app\nimport {clause} from "./source"\n@Marker class A {{}}\n')
        errors = run(*args, error="ESE626389")
        assert errors.count("error E") == 1, errors
    entry.write_text('module app\nimport { type Other, Marker } from "./source"\n@Marker class A {}\n')
    run(*args)


# An export marked with 'type' selects a declaration, not a value with
# that type. Check the original binding through aliases and binary providers.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "entry.ets"
    lib, app = root / "library.abc", root / "app.abc"
    cfg, header, index = root / "config.json", root / "library.d.ets", root / "library.etsd"
    args = [compiler, "--extension=ets", "--thread=0"]
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    source.write_text("""module library
class Box { n: int = 40 }
interface Shape { }
enum Step { NEXT = 2 }
type Count = int
const item: Box = new Box()
namespace Parts { export class Part {} }
export { type Box, item, type Shape, type Step, type Count, Parts }
export default function make(): Box { return item }
""")
    contract = publish(*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                       f"--generate-decl:path={header}", output=lib, index=index)
    for inputs, options in [
        ([source], {}),
        ([header], {}),
        ([], {"dependencies": {"library": {"path": str(contract)}}}),
        ([], {"dependencies": {"library": {"path": str(index)}}}),
    ]:
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, *(p.name for p in inputs)],
                                   "compilerOptions": options}))
        entry.write_text("""module app
import type { Box as B, Count } from library
import { Step, item } from library
export type { B as Container }
export { type Shape, type Step as Advance, default as build } from library
function main(): void {
    let n: Count = new B().n
    console.log(item.n, n + Step.NEXT.valueOf())
}
""")
        run(*consume, "--ast-verifier:phases=each")
        execute(app, lib, expected="40 42")
        for clause, name in [
            ("export type { item } from library", "item"),
            ("export { Box, type item as B } from library", "item"),
            ("export type { default as build } from library", "default"),
            ("export { type Parts } from library", "Parts"),
            ("import { item as B } from library\nexport type { B }", "B"),
            ("import make from library\nexport { type make as default }", "make"),
            ("import * as M from library\nexport type { M }", "M"),
        ]:
            entry.write_text(f"module app\n{clause}\n")
            errors = run(*consume, error=f"ESE1024134: Cannot export '{name}' as a type.")
            assert errors.count("error E") == 1, errors
        # A bad declaration must fail even when the caller uses only a valid export.
        bridge = root / "bridge.d.ets"
        bridge.write_text("module bridge\nexport { type Box, type item as Bad } from library\n")
        entry.write_text('module app\nimport { Box } from "./bridge"\nfunction main() { new Box() }\n')
        errors = run(*consume, error="ESE1024134: Cannot export 'item' as a type.")
        assert "bridge.d.ets:2:" in errors and errors.count("error E") == 1, errors
        for path in inputs:
            path.unlink()

    for clause in ("export type * from library", "export type * as M from library"):
        entry.write_text(f"module app\n{clause}\n")
        errors = run(*consume, error="ESY1024135")
        assert errors.count("error E") == 1, errors


# Here type and from can each be a declaration, a binding or syntax.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "entry.ets"
    cfg, app, lib = root / "arktsconfig.json", root / "app.abc", root / "lib.abc"
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, source.name]}))
    args = [compiler, "--extension=ets", "--thread=0"]
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    source.write_text('''module from.source
class type { x: int = 1 }
class from { x: int = 2 }
export { type, type from }
export default class Entry { x: int = 3 }
''')
    run(*args, f"--arktsconfig={base_config}", source, f"--output={lib}")
    for clause, binding, expected in [
        ("type", "type", "3"),
        ("type from", "from", "3"),
        ("type from, { type }", "from", "3"),
        ("{ type }", "type", "1"),
        ("{ type as from }", "from", "1"),
        ("{ type type as from }", "from", "1"),
        ("{ type from as type }", "type", "2"),
        ("type { type, from }", "from", "2"),
    ]:
        entry.write_text(f'''module app
import {clause} from from.source
function main() {{ console.log(new {binding}().x) }}
''')
        run(*consume, "--ast-verifier:phases=each")
        execute(app, lib, expected=expected)

    entry.write_text('''module app
import { type } from from.source
assert(new type().x)
function assert(value: int) { console.log(value) }
function main() {}
''')
    run(*consume)
    execute(app, lib, expected="1")

    entry.write_text('module app\nimport type { type type } from from.source\n')
    run(*consume, error="ESY135857")

    for suffix in (";", "", "\nfunction privateHelper() {}", "\nlet privateValue = 1"):
        source.write_text("module from.source\nfunction type(): int { return 7 }\nexport type" + suffix + "\n")
        header = root / "export.d.ets"
        run(*args, f"--arktsconfig={base_config}", source, f"--output={lib}", "--generate-decl:enabled",
            f"--generate-decl:path={header}")
        text = header.read_text()
        assert "export function type()" in text and "private" not in text, text
        entry.write_text("module app\nimport { type } from from.source\nfunction main() { console.log(type()) }\n")
        run(*consume)
        execute(app, lib, expected="7")


# A locator may select a provider by mapping, a directory index or the
# unique module in a binary. None of these can manufacture a declared name.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "physical.ets", root / "entry.ets"
    cfg, app = root / "arktsconfig.json", root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0"]
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    project = {"extends": str(base_config), "files": [entry.name]}
    quoted = 'import { answer } from "example.a"'
    exact = 'import { answer as test } from example.a'
    main = 'function main(): void { console.log(answer()) }'
    body = 'export function answer(): int { return 7 }'

    def reject_substitution(options, error, library):
        project["compilerOptions"] = options
        cfg.write_text(json.dumps(project))
        entry.write_text(f"module app\n{quoted}\n{main}\n")
        run(*consume)
        execute(app, library, expected="7")
        for first, second in [(quoted, exact), (exact, quoted)]:
            entry.write_text(f"module app\n{first}\n{second}\n{main}\n")
            errors = run(*consume, error=error)
            line = 2 if first == exact else 3
            assert f"[entry.ets:{line}:{exact.index('example.a') + 1}]" in errors, errors
            assert errors.count("error E") == 1, errors

    # A rejected source must not enter the parse queue or introduce its dependencies.
    project["compilerOptions"] = {"paths": {"example.a": [str(source)]}}
    cfg.write_text(json.dumps(project))
    entry.write_text(f"module app\n{exact}\n")
    for header, error in [("module example.a part", "ESY1024122"), ("module unrelated", "ESE1024130")]:
        source.write_text(f'{header}\nimport {{ f }} from "./absent"\n')
        errors = run(*consume, error=error)
        assert "absent" not in errors and errors.count("error ") == 1, errors

    for header, error in [("module entirely.different\n", "ESE1024130"), ("", "ESE1024131")]:
        source.write_text(header + body)
        lib = root / "physical.abc"
        paths = {"paths": {"example.a": [str(source)]}}
        cfg.write_text(json.dumps({"extends": str(base_config), "compilerOptions": paths, "files": [source.name]}))
        index = root / "physical.etsd"
        contract = publish(*args, f"--arktsconfig={cfg}", source, output=lib, index=index)
        reject_substitution(paths, error, lib)
        source.unlink()
        if not header:
            for path in (contract, index):
                reject_substitution({"dependencies": {"example.a": {"path": str(path)}}}, error, lib)

    for name in ("wrong.provider", "example.a.index"):
        source.write_text(f"module {name}\n{body}\n")
        lib, index = root / "lib.abc", root / "lib.etsd"
        contract = publish(*args, f"--arktsconfig={base_config}", source, output=lib, index=index)
        source.unlink()
        for path in (contract, index):
            dep = {"path": str(path)}
            reject_substitution({"dependencies": {"example.a": dep}}, "ESE1024132", lib)
        entry.write_text(f"module app\nimport {{ answer }} from {name}\n{main}\n")
        run(*consume)
        execute(app, lib, expected="7")

    # The same interface under two package keys is one producer. Different
    # producers compete even if they happen to have identical exports.
    entry.write_text(f"module app\nimport {{ answer }} from example.a.index\n{main}\n")
    for second in (index, contract):
        deps = {"left": {"path": str(index)}, "right": {"path": str(second)}}
        project["compilerOptions"] = {"dependencies": deps}
        cfg.write_text(json.dumps(project))
        if second == index:
            run(*consume)
            execute(app, lib, expected="7")
        else:
            errors = run(*consume, error="ESE1024129")
            assert str(index) in errors and str(contract) in errors, errors


# A module path grants only the explicitly imported modules. Its prefixes
# can also name real modules without changing what their aliases expose.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, app = root / "entry.ets", root / "app.abc"
    cfg = root / "arktsconfig.json"
    files = {"entry.ets": "", "parent.ets": """module graphics
export function version(): int { return 73 }
""", "child.ets": """module graphics.geometry
export class Point { value: int = 17 }
export type Id<T> = T
export function point(): Point { return new Point() }
""", "others.ets": """module graphics.colors
export class Red { value: int = 9 }
""", "extra.ets": """module graphics.geometry.transforms
export function amount(): int { return 3 }
""", "facade.ets": """module facade
export * as G from graphics
"""}
    for path, text in files.items():
        (root / path).write_text(text)
    cfg.write_text(json.dumps({"extends": str(base_config), "files": list(files)}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]
    for file in ("parent", "child", "others", "extra", "facade"):
        run(*args, root / (file + ".ets"), f"--output={root / (file + '.abc')}")
    libs = [root / (file + ".abc") for file in ("child", "parent", "others", "extra", "facade")]
    consume = [*args, entry, f"--output={app}"]
    child, parent = "import module graphics.geometry", "import module graphics"
    alias = "import * as G from graphics"
    extra = "import module graphics.geometry.transforms"
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, "extra.ets"]}))
    entry.write_text("module app\n" + extra +
                     "\nfunction main(): void { console.log(graphics.geometry.transforms.amount()) }")
    run(*consume)
    execute(app, root / "extra.abc", expected="3")
    for missing in (parent, child):
        entry.write_text("module app\n" + extra + "\n" + missing)
        run(*consume, error="ESE0360")
    cfg.write_text(json.dumps({"extends": str(base_config), "files": list(files)}))

    body = """export function f(): int { return 23 }
function main(): void {
    let v: graphics.geometry.Id<graphics.geometry.Point> = graphics.geometry.point()
    let x: std.core.Int = std.core.Int.toInt(v.value)
    console.log(x, new graphics.colors.Red().value, graphics.geometry.transforms.amount(), app.f())
}
"""
    for order in ([child, 'import module "./child"', "import module graphics.colors",
                   "import module graphics.geometry.transforms"],
                  ["import module graphics.geometry.transforms", "import module graphics.colors", child]):
        entry.write_text("module app\n" + "\n".join(order) + "\n" + body)
        run(*consume)
        execute(app, *libs, expected="17 9 3 23")

    expr = "console.log(graphics.version(), G.version(), new graphics.geometry.Point().value)"
    for order in ([parent, child, alias], [child, alias, parent], [alias, child, "import * as graphics from graphics"],
                  [child, parent, "import * as graphics from graphics", alias, alias],
                  [child, parent, "import { G } from facade"]):
        entry.write_text("module app\n" + "\n".join(order) + "\nfunction main(): void { " + expr + " }\n")
        run(*consume)
        execute(app, *libs, expected="73 73 17")

    # Simple imports and structural prefixes share the module scope with
    # every source declaration, even if neither name is used.
    for binding in (child, parent, "import * as graphics from graphics"):
        for local in ("class graphics {}", "function graphics(): int { return 1 }",
                      "let graphics: int = 0", "namespace graphics {}"):
            entry.write_text(f"module app\n{binding}\n{local}\n")
            errors = run(*consume, error="ESE0369: Identifier 'graphics' has already been declared.")
            assert errors.count("error E") == 1, errors
        (root / "facade.ets").write_text(f"module facade\n{binding}\n")
        for request in ("import { graphics }", "export { graphics }", "export { graphics as G }"):
            entry.write_text(f"module app\n{request} from facade\n")
            errors = run(*consume, error="ESE0355")
            assert errors.count("error E") == 1, errors
        entry.write_text("module app\nimport { graphics } from facade\ngraphics.version()")
        errors = run(*consume, error="ESE0355")
        assert errors.count("error E") == 1, errors
    (root / "facade.ets").write_text("module facade\nclass Record {}\nexport { Record as R }")
    entry.write_text("module app\nexport { Record } from facade")
    run(*consume, error="ESE0356")
    # A default alias has no named export unless one is written.
    (root / "facade.ets").write_text("""module facade
export class A { value: int = 7 }
export default type D = A
export type Named = A
""")
    run(*args, root / "facade.ets", f"--output={root / 'facade.abc'}")
    entry.write_text("""module app
import D from facade
import module facade
function main(): void {
    let v: D = new facade.Named()
    console.log(v.value, new D().value)
}
""")
    run(*consume)
    execute(app, root / "facade.abc", expected="7 7")
    for clause in ("import { D }", "export { D as Named }"):
        entry.write_text(f"module app\n{clause} from facade")
        run(*consume, error="ESE0353")
    for binding in ("import module facade", "import * as facade from facade"):
        entry.write_text(f"module app\n{binding}\nlet v: facade.D")
        run(*consume, error="ESE0070")

    other = "import * as graphics from graphics.colors"
    for order in ([child, other], [other, child]):
        entry.write_text("module app\n" + "\n".join(order))
        run(*consume, error="ESE0369")
    entry.write_text("module app\nimport module graphics.geometry as G\n")
    errors = run(*consume, error="ESY0227")
    assert errors.count("error ") == 1, errors

    for binding in (parent, "import * as graphics from graphics"):
        for clause in ("export { graphics as default }", "export default graphics"):
            (root / "facade.ets").write_text(f"module facade\n{binding}\n{child}\n{clause}")
            run(*args, root / "facade.ets", f"--output={root / 'facade.abc'}")
            entry.write_text("module app\nimport G from facade\nfunction main(): void { console.log(G.version()) }")
            run(*consume)
            execute(app, *libs, expected="73")
            entry.write_text("module app\nimport G from facade\nlet v: G.geometry.Point")
            run(*consume, error="ESE0070")

    # A dotted path may begin with a structural prefix. It has no members
    # except the child bindings, no value, and no initializer of its own.
    for imports, statement, reason in [
        ([alias, parent, child], "let v: G.geometry.Point = new graphics.geometry.Point()", "ESE0070"),
        ([child], "console.log(graphics.version())", "ESE0087"),
        ([child, parent], "let v: graphics.colors.Red = new graphics.colors.Red()", "ESE0070"),
        ([child], "let v = graphics", "ESE395839"),
        ([child], "let v = graphics.geometry", "ESE43831"),
        ([child], "let v: graphics = 1", "ESE0158"),
        ([child], "let v: graphics.geometry = 1", "ESE0158"),
        ([child], "graphics()", "ESE0295"),
        ([child], "graphics.geometry()", "ESE0295"),
        ([child], "console.log(graphics.geometry.toString())", "ESE0087")
    ]:
        entry.write_text("module app\n" + "\n".join(imports) + "\nfunction main(): void { " + statement + " }\n")
        errors = run(*consume, error=reason)
        assert errors.count("error E") == 1, errors
    entry.write_text("module app\nimport module graphics.geometry\nexport { graphics }\n")
    run(*consume, error="ESE293854")
    entry.write_text("module app\nfunction hidden(): int { return 7 }\nfunction main(): void { app.hidden() }")
    run(*consume, error="ESE0087")
    (root / "plain.ets").write_text("export function f():int { return 7 }")
    entry.write_text('module app\nimport module "./plain"\n')
    run(*consume, error="ESE1024131")
    entry.write_text("module app\nimport module graphics.geometry\n")
    phase = "plugins-after-parse"
    dump = run(*consume, "--exit-after-phase", phase, "--dump-ets-src-after-phases", phase)
    assert "import module graphics.geometry;" in dump, dump

    # A path through an exported namespace sees that namespace's own
    # members too. An alias of the parent does not acquire the new child.
    (root / "parent.ets").write_text("""module graphics
export namespace geometry {
    export class Owned { x: int = 7 }
    export type Count = int
    class Hidden {}
    function internal(): int { return 31 }
    export function f(): int { return 3 }
}
""")
    run(*args, root / "parent.ets", f"--output={root / 'parent.abc'}")
    imports = "module app\nimport module graphics.geometry.transforms\nimport module graphics\n" + alias + "\n"
    entry.write_text(imports + """function main(): void {
    let v: graphics.geometry.Owned = new G.geometry.Owned()
    let x: graphics.geometry.Count = graphics.geometry.transforms.amount()
    console.log(v.x, x, graphics.geometry.f())
}
""")
    run(*consume)
    execute(app, root / "parent.abc", root / "extra.abc", expected="7 3 3")
    entry.write_text(imports + "function main(): void { G.geometry.transforms.amount() }")
    run(*consume, error="ESE0087")

    for use in ("let x: graphics.geometry.Hidden", "graphics.geometry.internal()"):
        entry.write_text(imports + "function main(): void { " + use + " }")
        run(*consume, error="ESE0206")

    # Successive genuine namespaces can both contribute to a path.
    (root / "parent.ets").write_text("""module graphics
export namespace geometry {
    export namespace sub { export class Owned { value: int = 13 } }
}
""")
    (root / "extra.ets").write_text(files["extra.ets"].replace("geometry.", "geometry.sub."))
    for name in ("parent", "extra"):
        run(*args, root / f"{name}.ets", f"--output={root / (name + '.abc')}")
    entry.write_text("""module app
import module graphics
import module graphics.geometry.sub.transforms
function main(): void {
    let v = new graphics.geometry.sub.Owned()
    console.log(v.value, graphics.geometry.sub.transforms.amount())
}
""")
    run(*consume)
    execute(app, root / "parent.abc", root / "extra.abc", expected="13 3")
    (root / "extra.ets").write_text(files["extra.ets"])
    run(*args, root / "extra.ets", f"--output={root / 'extra.abc'}")

    for member in ("export namespace geometry {}", "namespace geometry {}"):
        (root / "parent.ets").write_text("module graphics\n" + member + "\n")
        for bindings in ("import * as C from graphics.geometry\n" + alias, child + "\n" + parent):
            entry.write_text("module app\n" + bindings + "\n")
            errors = run(*consume, error="ESE0369: Identifier 'graphics.geometry' has already been declared.")
            assert errors.count("error E") == 1, errors
    (root / "parent.ets").write_text("module graphics\nexport function geometry(): int { return 1 }")
    for order in ([child, parent], [parent, child]):
        entry.write_text("module app\n" + "\n".join(order) + "\n")
        run(*consume, error="ESE0369: Identifier 'graphics.geometry' has already been declared.")
    (root / "parent.ets").write_text("module graphics\nexport * as geometry from graphics.geometry")
    run(*args, root / "parent.ets", f"--output={root / 'parent.abc'}")
    entry.write_text(imports + child + """
function main(): void {
    let v: G.geometry.Point = graphics.geometry.point()
    console.log(v.value, graphics.geometry.transforms.amount())
}
""")
    run(*consume)
    execute(app, root / "parent.abc", root / "child.abc", root / "extra.abc", expected="17 3")
    entry.write_text(imports + child + "\nfunction main(): void { G.geometry.transforms.amount() }")
    run(*consume, error="ESE0087")
    (root / "parent.ets").write_text("module graphics\nexport * as geometry from graphics.colors")
    entry.write_text(imports)
    run(*consume, error="ESE0369: Identifier 'graphics.geometry' has already been declared.")



# Publish one module and a type from a different, qualified import. A
# consumer must not get extra children through the public module alias.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, app = root / "app.ets", root / "app.abc"
    cfg = root / "config.json"
    entry.write_text("module app\n")
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]
    sources = {
        "graphics": "module graphics\nexport function version(): int { return 73 }",
        "graphics.geometry": """module graphics.geometry
export class Point { value: int = 17 }
export function make(): Point { return new Point() }
""",
        "graphics.colors": "module graphics.colors\nexport function privateHelper(): int { return 1 }",
        "leaf": """module leaf
import module graphics
import module graphics.geometry
export function create(): graphics.geometry.Point {
    graphics.version()
    return graphics.geometry.make()
}
""",
        "api": """module api
import module graphics.geometry
import module graphics.colors
import module graphics
export { graphics, graphics as Forwarded }
export function make(): graphics.geometry.Point {
    graphics.colors.privateHelper()
    return graphics.geometry.make()
}
"""
    }
    for name in sources:
        (root / f"{name}.ets").write_text(sources[name])
    source_names = [f"{name}.ets" for name in sources]
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, *source_names]}))
    for name in sources:
        publish(*args, root / f"{name}.ets", "--generate-decl:enabled", f"--generate-decl:path={root / (name + '.d.ets')}",
                output=root / f"{name}.abc", index=root / f"{name}.etsd")
    header = (root / "api.d.ets").read_text()
    assert "import module graphics.geometry;" in header and "import module graphics;" in header, header
    assert "graphics.colors" not in header, header
    assert "export { graphics, graphics as Forwarded }" in header, header
    header = (root / "leaf.d.ets").read_text()
    assert "import module graphics.geometry;" in header and "import module graphics;" not in header, header
    libs = [root / f"{name}.abc" for name in sources]
    imports = """module app
import module api
import module graphics.geometry
import { graphics as G } from api
"""
    main = """function main(): void {
    let v: graphics.geometry.Point = api.make()
    console.log(v.value, api.graphics.version(), G.version(), api.Forwarded.version())
}
"""

    def configure(mode, public):
        project = {"extends": str(base_config), "files": [entry.name]}
        if mode == "source":
            project["files"].extend(source_names)
        elif mode == "plain":
            project["files"].extend(f"{name}.d.ets" for name in public)
        else:
            suffix = ".etsd" if mode == "index" else ".only.etsd"
            deps = {name: {"path": str(root / (name + suffix))} for name in public}
            project["compilerOptions"] = {"dependencies": deps}
        cfg.write_text(json.dumps(project))

    for mode in ("source", "plain", "only", "index"):
        if mode == "plain":
            for name in source_names:
                (root / name).unlink()
        if mode == "only":
            for name in sources:
                (root / f"{name}.d.ets").unlink()
        configure(mode, ("graphics", "graphics.geometry", "api"))
        entry.write_text(imports + main)
        run(*args, entry, f"--output={app}")
        execute(app, *libs, expected="17 73 73 73")
        for path in ("G.geometry", "api.graphics.geometry", "api.Forwarded.colors"):
            entry.write_text(imports + f"function main(): void {{ let x: {path}.Point = api.make() }}")
            run(*args, entry, f"--output={app}", error="ESE0070")

        # A parent used only in the implementation is absent even when
        # its name is a prefix of a public type in the signature.
        configure(mode, ("graphics.geometry", "leaf"))
        entry.write_text("""module app
import module leaf
import module graphics.geometry
function main(): void {
    let v: graphics.geometry.Point = leaf.create()
    console.log(v.value)
}
""")
        run(*args, entry, f"--output={app}")
        execute(app, *libs, expected="17")


# Namespace ownership survives declaration emission. An unused provider
# in the search index does not claim a name in the consumer's composition.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry = root / "client.ets"
    cfg = root / "config.json"
    modules = {
        "graphics": """module graphics
namespace geometry { namespace vectors { export class Hidden {} } }
export namespace api { export namespace model { export class Item {} } }
export function f(): int { return 1 }
""",
        "graphics.geometry": "module graphics.geometry\nexport function g(): int { return 2 }",
        "graphics.geometry.vectors": "module graphics.geometry.vectors\nexport function h(): int { return 3 }",
        "graphics.api.model.Item": "module graphics.api.model.Item\nexport function make(): int { return 4 }",
    }
    options = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}"]
    for name, text in modules.items():
        src = root / f"{name}.ets"
        src.write_text(text)
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [src.name]}))
        publish(*options, src, "--generate-decl:enabled", f"--generate-decl:path={root / (name + '.d.ets')}",
                output=root / f"{name}.abc", index=root / f"{name}.etsd")
    assert "namespace vectors" in (root / "graphics.d.ets").read_text()
    for mode in ("source", "plain", "only", "index"):
        project = {"extends": str(base_config), "files": [entry.name]}
        if mode == "plain":
            for name in modules:
                (root / f"{name}.ets").unlink()
        if mode == "only":
            for name in modules:
                (root / f"{name}.d.ets").unlink()
        if mode in ("source", "plain"):
            suffix = ".ets" if mode == "source" else ".d.ets"
            project["files"].extend(name + suffix for name in modules)
        else:
            suffix = ".etsd" if mode == "index" else ".only.etsd"
            deps = {name: {"path": str(root / (name + suffix))} for name in modules}
            project["compilerOptions"] = {"dependencies": deps}
        cfg.write_text(json.dumps(project))
        app = root / "app.abc"
        parent = "import * as G from graphics"
        main = "function main(): void { console.log(G.f()) }"
        entry.write_text(f"module app\n{parent}\n{main}")
        run(*options, entry, f"--output={app}")
        execute(app, root / "graphics.abc", expected="1")
        for child in ("graphics.geometry", "graphics.geometry.vectors", "graphics.api.model.Item"):
            alias = f"import * as V from {child}"
            for order in ([parent, alias], [alias, parent]):
                entry.write_text("module app\n" + "\n".join(order) + "\n" + main)
                errors = run(*options, entry, f"--output={app}",
                             error=f"ESE0369: Identifier '{child}' has already been declared.")
                assert errors.count("error E") == 1, errors


# Relative locators can reach files outside the source index. A second
# declaration root cannot extend a module, even with disjoint exports.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, cfg = root / "entry.ets", root / "config.json"
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}", entry, f"--output={root / 'out.abc'}"]
    for name in ("game", "game.board"):
        (root / "left.d.ets").write_text(f"module {name}\nexport class Piece {{}}")
        (root / "right.d.ets").write_text(f"module {name}\nexport class Board {{}}")
        for a, b in [['import { Piece } from "./left"', 'import { Board } from "./right"'],
                     ['import * as L from "./left"', 'import * as R from "./right"'],
                     ['import module "./left"', 'import module "./right"']]:
            for first, second in [(a, b), (b, a)]:
                entry.write_text(f"module app\n{first}\n{second}")
                errors = run(*args, error=f"same runtime name '{name}'")
                assert "left.d.ets" in errors and "right.d.ets" in errors, errors
                assert errors.count("error ") == 1, errors
        entry.write_text("""module app
import module "./left"
import module "./left.d.ets"
function main(): void { console.log(7) }
""")
        run(*args)
        execute(root / "out.abc", expected="7")


# Resolve the complete path before applying generic arguments. A selected
# suffix cannot claim the privileges of an unqualified intrinsic.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, library = root / "provider.ets", root / "provider.abc"
    entry, app = root / "client.ets", root / "app.abc"
    api, index = root / "api.d.ets", root / "provider.etsd"
    cfg = root / "arktsconfig.json"
    args = [compiler, "--extension=ets", "--thread=0"]
    # Allocate more components than fit inline and keep their individual token
    # ranges, including when whitespace separates a selector from its dot.
    line = "type T = Outer. A . /* prefix */ B.C.D.E.Final<int>"
    entry.write_text("module app\n" + line + "\n")
    syntax = run(*args, f"--arktsconfig={base_config}", entry, "--parse-only", "--dump-ast")
    tree, _ = json.JSONDecoder().raw_decode(syntax)
    reference = tree["statements"][0]["typeAnnotation"]
    assert reference["type"] == "TypeReference" and "typeArguments" in reference, reference
    path = [*reference["qualifiers"], reference["name"]]
    assert [part["name"] for part in path] == ["Outer", "A", "B", "C", "D", "E", "Final"], path
    for part in path:
        start, end = part["loc"]["start"], part["loc"]["end"]
        assert start["line"] == end["line"] == 2, part
        assert line[start["column"] - 1:end["column"] - 1] == part["name"], part

    line = "type T = Outer.Inner[][]"
    entry.write_text("module app\n" + line + "\n"
                     "type A = readonly int[]\ntype B = readonly Array<int>\ntype C = readonly [int, int]\n")
    syntax = run(*args, f"--arktsconfig={base_config}", entry, "--parse-only", "--dump-ast")
    tree, _ = json.JSONDecoder().raw_decode(syntax)
    aliases = [s for s in tree["statements"] if s["type"] == "TSTypeAliasDeclaration"]
    node, array, named, pair = [s["typeAnnotation"] for s in aliases]
    assert "readonly" not in node
    assert all(t["readonly"] for t in (array, named, pair))
    for expected in ("Outer.Inner[][]", "Outer.Inner[]"):
        assert node["type"] == "TSArrayType", node
        start, end = node["loc"]["start"], node["loc"]["end"]
        assert line[start["column"] - 1:end["column"] - 1] == expected, node
        node = node["elementType"]
    assert node["type"] == "TypeReference" and node["name"]["name"] == "Inner", node

    source.write_text("""module types.example
export namespace N {
    export type Id<T> = T
    export type Seq<T> = T[]
    export type View<ReadonlyArray> = readonly ReadonlyArray[]
    export function copy<Array>(values: View<Array>): Array[] {
        return new Array[values.length]((i: int): Array => values[i])
    }
    export type Count = int
    export type Choose<X, Y = X> = Y
    export type ListOf<X, Y = X[]> = Y
    export type Chained<X, Y = Id<X>, Z = Y[]> = Z
    export class Pair<X, Y = X> {
        first: X
        second: Y
        constructor(x: X, y: Y) { this.first = x; this.second = y }
        flip(): Pair<Y, X> { return new Pair<Y, X>(this.second, this.first) }
    }
    export namespace Inner {
        export type Pick<A, B> = B
    }
}
""")
    contract = publish(*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                       f"--generate-decl:path={api}", output=library, index=index)
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    for files, options in [
        ([source.name], {}),
        ([api.name], {}),
        ([], {"dependencies": {"types.example": {"path": str(contract)}}}),
        ([], {"dependencies": {"types": {"path": str(index)}}})
    ]:
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, *files],
                                   "compilerOptions": options}))
        imports = "module app\nimport * as M from types.example\nimport { N as Alias } from types.example\n"
        entry.write_text(imports + """function main(): void {
    let v: M.N.Id<int> = 17
    let a: M.N.Seq<int> = [v]
    let b: M.N.Inner.Pick<string, int> = a[0]
    let c: Alias.Id<int> = b
    let d: Alias.Choose<int> = c
    let e: M.N.ListOf<int> = [d]
    let f: M.N.Chained<int> = e
    let g: M.N.Choose<int, string> = "hi"
    let pair: M.N.Pair<string, int> = new Alias.Pair<int, string>(f[0], g).flip()
    let equal: M.N.Pair<int> = new Alias.Pair<int>(1, 2)
    let view: M.N.View<int> = a
    let copy: int[] = Alias.copy<int>(view)
    copy[0]++
    console.log(pair.first, pair.second, equal.second, a[0], copy[0])
}
""")
        run(*consume)
        execute(app, library, expected="hi 17 2 17 18")

        entry.write_text(imports + """class Pair<X, Y> {}
function copy(value: Alias.Pair<int, string>): Pair<int, string> { return value }
function same(value: M.N.Pair<int>): Alias.Pair<string> { return value }
""")
        errors = run(*consume, error="ESE0091: Cannot return a value of type 'types.example.N.Pair<Int,String>' "
                                     "where 'app.Pair<Int,String>' is required.")
        assert "type 'Pair<Int,Int>' where 'Pair<String,String>' is required." in errors, errors
        assert errors.count("error E") == 2, errors

        for use, reason in [
            ('M.N.Id<int> = "wrong"', "ESE0318"),
            ('M.N.Choose<int> = "wrong"', "ESE0318"),
            ("M.N = 17", "ESE0158: Namespace 'N' cannot be used as a type."),
            ("M.N.Id = 17", "ESE0155"),
            ("M.N.Count<int> = 17", "ESE0156"),
            ("M.Missing.Any = 17", "ESE0070: Type 'Missing' does not exist."),
            ("M.Missing.FixedArray<int> = [17]", "ESE0070: Type 'Missing' does not exist."),
            ("M.N.FixedArray<int> = [17]", "ESE0070: Type 'FixedArray' does not exist."),
            ("M = 17", "ESE0158: Namespace 'M' cannot be used as a type.")
        ]:
            entry.write_text(imports + "function main(): void { let v: " + use + " }")
            errors = run(*consume, error=reason)
            assert errors.count("error E") == 1, errors


# The parser records each spelling at its own position. An expression between
# two local exports is evaluated once where it was written.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, library = root / "lib.ets", root / "lib.abc"
    entry, app = root / "client.ets", root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}"]
    source.write_text("""module provider
function f(): int { return 73 }
class Original { a: int = 11 }
function make(): int { console.log("make"); return 42 }
console.log("before")
export { f, (make()) as default, Original as Alias }
console.log("after")
""")
    phase = "plugins-after-parse"
    dump = run(*args, source, f"--output={library}", "--exit-after-phase", phase, "--dump-after-phases", phase)
    tree, _ = json.JSONDecoder().raw_decode(dump.split("\n", 1)[1])
    clause, = (s for s in tree["statements"] if s["type"] == "ExportNamedDeclaration")
    first, value, last = clause["specifiers"]
    assert first["local"]["name"] == "f" and "exported" not in first, first
    assert value["default"] and "local" not in value, value
    assert value["value"]["type"] == "CallExpression" and value["value"]["callee"]["name"] == "make", value
    assert last["local"]["name"] == "Original" and last["exported"]["name"] == "Alias", last
    assert "gensym" not in dump, dump
    entry.write_text("""module app
import value, { f, Alias } from "./lib"
function main(): void { console.log(value, f(), new Alias().a) }
""")
    run(*args, source, f"--output={library}")
    run(*args, entry, f"--output={app}")
    execute(app, library, expected="before\nmake\nafter\n42 73 11")

    # A bare name forwards the variable. A grouped expression captures its current value.
    entry.write_text('module app\nimport value from "./lib"\nfunction main(): void { console.log(value) }')
    for expression, expected in [("current", "25"), ("(current)", "18"), ("get()", "18"), ("Values.value", "31")]:
        source.write_text(f"""module provider
let current: int = 18
class Values {{ static value: int = 31 }}
function get(): int {{ return current }}
export default {expression}
current = 25
""")
        run(*args, source, f"--output={library}")
        run(*args, entry, f"--output={app}")
        execute(app, library, expected=expected)

    for clause in ("export default make()", "export { (make()) as default }"):
        entry.write_text(f"""module app
namespace N {{
    function make(): int {{ console.log("make"); return 42 }}
    console.log("before")
    {clause}
    console.log("after")
    export function use(): int {{ return 73 }}
}}
function main(): void {{ console.log(N.use()) }}
""")
        run(*args, entry, f"--output={app}")
        execute(app, expected="before\nmake\nafter\n73")
    # The same rule applies to ordinary namespace fields. Initializers retained
    # for inference and constants used to execute before the body and again in it.
    entry.write_text("""module app
namespace N {
    function make(label: string): int { console.log(label); return 42 }
    console.log("before")
    const v = make("const")
    let w = make("inferred")
    let x: int = make("typed")
    export function use(): int { return v + w + x }
}
function main(): void { console.log(N.use()) }
""")
    run(*args, entry, f"--output={app}")
    execute(app, expected="before\nconst\ninferred\ntyped\n126")

    source.write_text("module provider\nexport default missing()")
    error = run(*args, source, f"--output={library}", error="ESE0143: Cannot resolve name 'missing'.")
    assert "[lib.ets:2:16]" in error and error.count("error E") == 1, error


# An inferred default export must denote the producer's actual type, even
# when its short name would select an unrelated class in the same file.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, model = root / "model.ets", root / "model.abc"
    cfg, entry, app = root / "config.json", root / "client.ets", root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0"]
    source.write_text("""module shapes.model
export class Item { n: int = 42 }
export function make(): Item { return new Item() }
export function makeFixed(): FixedArray<int> { return [42] }
export function makeAny(): Any { return "item" }
export type Alias = Item
export class Bin<T> { value: T; constructor(v: T) { this.value = v } }
export namespace Inner { export class Item { n: int = 38 } }
""")
    model_api = model.with_suffix(".etsd")
    run(*args, f"--arktsconfig={base_config}", source, f"--declaration-output={model_api}", f"--output={model}")
    model_dep = {"shapes.model": {"path": str(model_api)}}
    provider, library = root / "provider.ets", root / "provider.abc"
    api, index = root / "api.d.ets", root / "provider.etsd"

    def configure(files, dependencies):
        cfg.write_text(json.dumps({"extends": str(base_config), "files": files,
                                   "compilerOptions": {"dependencies": dependencies}}))

    for imports, expression, expected_type, access, value in [
        ("import * as S from shapes.model", "new S.Item()", "M.Item", "v.n", 42),
        ("import { Item as Source } from shapes.model", "new Source()", "M.Item", "v.n", 42),
        ("import { Alias as Original } from shapes.model", "new Original()", "M.Item", "v.n", 42),
        ("import { Inner as N } from shapes.model", "new N.Item()", "M.Inner.Item", "v.n", 38),
        ("import { Item as I, Bin as B } from shapes.model", "new B<I>(new I())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import module shapes.model", "new shapes.model.Inner.Item()", "M.Inner.Item", "v.n", 38),
        ("import * as S from shapes.model", "new S.Inner.Item()", "M.Inner.Item", "v.n", 38),
        ("import { Item as string, Bin as number } from shapes.model",
         "new number<string>(new string())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import { Item as void, Bin as never } from shapes.model",
         "new never<void>(new void())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import { Item as Any, Bin as FixedArray } from shapes.model",
         "new FixedArray<Any>(new Any())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import { Item as Awaited, Bin as ReturnType } from shapes.model",
         "new ReturnType<Awaited>(new Awaited())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import { Item as NonNullable, Bin as ValueArray } from shapes.model",
         "new ValueArray<NonNullable>(new NonNullable())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import { makeFixed } from shapes.model", "makeFixed()", "FixedArray<int>", "v[0]", 42),
        ("import { Item as any, Bin as unknown } from shapes.model",
         "new unknown<any>(new any())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import { make as eval, Bin as arguments, Item as I } from shapes.model",
         "new arguments<I>(eval())", "M.Bin<M.Item>", "v.value.n", 42),
        ("import * as Core from std.core\nexport class string {}", '"word"', "std.core.String", "v.length", 4),
        ("", '"word"', "std.core.String", "v.length", 4),
        ("", "42", "int", "v", 42),
        ("", "3n", "bigint", "v.toString()", 3),
        ("", "2.5", "number", "v * 2", 5),
        ("", "new object()", "object", "v instanceof object", "true"),
    ]:
        provider.write_text(f"""module shapes.provider
{imports}
export class String {{}}
export class Int {{}}
export class BigInt {{}}
export class Double {{}}
export class Object {{}}
export class std {{}}
export class Item {{ n: int = 100 }}
export class Bin<T> {{}}
export default ({expression})
""")
        configure([provider.name], model_dep)
        contract = publish(*args, f"--arktsconfig={cfg}", provider, "--generate-decl:enabled",
                           f"--generate-decl:path={api}", output=library, index=index)
        entry.write_text(f"""module app
import item from shapes.provider
import * as M from shapes.model
function main(): void {{
    let v: {expected_type} = item
    console.log({access})
}}
""")
        for files, deps in [
            ([provider.name], {}),
            ([api.name], {}),
            ([], {"shapes.provider": {"path": str(contract)}}),
            ([], {"shapes.provider": {"path": str(index)}}),
        ]:
            configure([entry.name, *files], {**model_dep, **deps})
            run(*args, f"--arktsconfig={cfg}", entry, f"--output={app}")
            execute(app, library, model, expected=str(value))


    # A function returning the bottom type cannot supply a value at runtime.
    # Check the consumer's type without executing the throwing initializer.
    for prefix, spelling in [("", "std.core.never"),
                             ("import { never as Bottom } from std.core", "Bottom")]:
        provider.write_text(f"""module shapes.provider
{prefix}
export class never {{}}
function fail(): {spelling} {{ throw new Error() }}
export default (fail())
""")
        configure([provider.name], {})
        contract = publish(*args, f"--arktsconfig={cfg}", provider, "--generate-decl:enabled",
                           f"--generate-decl:path={api}", output=library, index=index)
        assert f"export default const: {spelling};" in api.read_text(), api.read_text()
        entry.write_text("""module app
import item from shapes.provider
function check(): string { return item }
""")
        for files, deps in [
            ([provider.name], {}),
            ([api.name], {}),
            ([], {"shapes.provider": {"path": str(contract)}}),
            ([], {"shapes.provider": {"path": str(index)}}),
        ]:
            configure([entry.name, *files], deps)
            run(*args, f"--arktsconfig={cfg}", entry, f"--output={app}")

    # A homonym must never capture an inferred compiler type in the declaration.
    for name, make in [("FixedArray", "makeFixed"), ("Any", "makeAny")]:
        provider.write_text(f"""module shapes.provider
import {{ {make} }} from shapes.model
export class {name} {{}}
export default ({make}())
""")
        configure([provider.name], model_dep)
        run(*args, f"--arktsconfig={cfg}", provider, f"--output={library}", f"--declaration-output={index}",
            error="ESE936925")

    for name, wrapper, expression in [("string", "String", '"word"'), ("int", "Int", "42")]:
        provider.write_text(f"""module shapes.provider
export class {name} {{}}
export class {wrapper} {{}}
export class std {{}}
export default ({expression})
""")
        configure([provider.name], model_dep)
        run(*args, f"--arktsconfig={cfg}", provider, f"--output={library}", f"--declaration-output={index}",
            error="ESE936925")

    # The return type of make is visible to the checker but has no spelling here.
    provider.write_text("""module shapes.provider
import { make } from shapes.model
export class Item {}
export default (make())
""")
    configure([provider.name], model_dep)
    run(*args, f"--arktsconfig={cfg}", provider, f"--output={library}", f"--declaration-output={index}",
        error="ESE936925")


# The consumer sees the type of the default value, without its initializer.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    args = [compiler, "--extension=ets", f"--arktsconfig={base_config}", "--warnings-as-errors"]
    provider, library = root / "lib.ets", root / "lib.abc"
    entry, app = root / "client.ets", root / "client.abc"
    api = root / "api.d.ets"
    provider.write_text("""module lib
export class Item { n: int = 73 }
function make(): Item { return new Item() }
export default (make())
""")
    run(*args, provider, f"--output={library}", "--generate-decl:enabled", f"--generate-decl:path={api}")
    text = api.read_text()
    assert "export default const: Item;" in text and "gensym" not in text and "make" not in text, text
    provider.unlink()
    entry.write_text("""module app
import item, { Item } from "./api"
function main(): void {
    let value: Item = item
    console.log(value.n)
}
""")
    run(*args, entry, f"--output={app}")
    execute(app, library, expected="73")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, app = root / "app.ets", root / "app.abc"
    args = [compiler, "--extension=ets", f"--arktsconfig={base_config}", entry, f"--output={app}"]
    # Mix ASCII runs, escaped identifier parts and Unicode line separators.
    prefix = ("module app\r\n/* abc * Δ\u2028def */\tfunction main(): void {\r"
              "\tlet left\\u0041β2: int = 42 // comment 終\u2029")
    entry.write_bytes((prefix + "  console.log(leftAβ2)\n} // end").encode())
    run(*args)
    execute(app, expected="42")
    entry.write_bytes((prefix + "  console.log(missing)\n}").encode())
    diagnostic = run(*args, error="ESE0143: Cannot resolve name 'missing'.")
    assert "[app.ets:5:15]" in diagnostic, diagnostic


def literal_classes(abc):
    listing = abc.with_suffix(".pa")
    run(runtime.with_name("ark_disasm"), abc, listing)
    records = [line for line in listing.read_text().splitlines() if line.startswith(".record ")]
    assert not any("$ObjectLiteral" in line for line in records), records
    classes = [line for line in records if ".%%literal-" in line]
    assert all("<external>" not in line for line in classes), classes
    return sorted(line.split()[1] for line in classes)


# The constructor ABI must survive a producer-only rebuild, with no generated
# implementation in either client. A mutable option adds no constructor slot.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "api.ets", root / "app.ets"
    config, decl, index = root / "config.json", root / "api.d.ets", root / "api.etsd"
    args = [compiler, "--extension=ets", "--thread=0", "--opt-level=1", f"--arktsconfig={config}"]
    config.write_text(json.dumps({"extends": str(base_config), "files": [source.name]}))
    libraries = [root / "old.abc", root / "new.abc"]
    for library in libraries:
        fields = ["readonly left: int", "right: int"]
        if library == libraries[1]:
            fields = [fields[1], fields[0], "extra?: string"]
        source.write_text(f"""module shapes
export literal class Options<T> {{ readonly label?: T; enabled: boolean = true }}
export literal class Row extends Options<string> {{ {"; ".join(fields)} }}
export literal class Button extends Row {{ action: () => int; readonly id: int = 9 }}
""")
        if library == libraries[0]:
            contract = publish(*args, source, "--generate-decl:enabled", f"--generate-decl:path={decl}",
                               output=library, index=index)
        else:
            run(*args, source, f"--output={library}")
        assert literal_classes(library) == []
    source.unlink()
    assert "literal class Options" in decl.read_text() and " = ..." in decl.read_text()
    assert "constructor(" not in decl.read_text()
    header = "module app\nimport { Button, Options, Row } from shapes\n"
    for mode in ("plain", "only", "index"):
        files, options = [entry.name], {}
        if mode == "plain":
            files.append(decl.name)
        else:
            provider = {"path": str(index if mode == "index" else contract)}
            options["dependencies"] = {"shapes": provider}
        config.write_text(json.dumps({"extends": str(base_config), "files": files, "compilerOptions": options}))
        client = root / (mode + ".abc")
        for bad, error in (
            ("let b = new Button()", "ESE0204"),
            ("let r = new Row(undefined, 1, 2)", "ESE0204"),
            ('let o = new Options<string>("hidden")', "ESE0124"),
            ("let b: Button = {action: (): int => 1, right: 3}", "ESE0401"),
            ("let b: Button = {left: 2, right: 3}", "ESE0400"),
            ("let b: Button = {action: (): int => 1, left: 2, right: 3, id: 8}", "ESE4002"),
            ("class Child extends Row { constructor() { super() } }", "ESE0204"),
        ):
            entry.write_text(header + bad)
            run(*args, entry, f"--output={client}", error=error)
        entry.write_text(header + """literal class Child extends Button { checked: boolean }
class Regular extends Options<string> {}
function main() {
    let v: Child = {right: 2, checked: false, action: (): int => 7, label: "ok", left: 1}
    let o: Options<string> = {label: "other"}
    let row: Row = {right: 4, left: 3, enabled: false}
    console.log(v.left, v.right, v.action(), v.label, v.checked, v.id, v.enabled)
    console.log(o.label, new Regular().label, row.enabled, row.label)
}
""")
        run(*args, entry, f"--output={client}")
        assert literal_classes(client) == []
        for library in libraries:
            execute(client, library, expected="1 2 7 ok false 9 true\nother undefined false undefined")


# A declaration claiming literal construction must satisfy the same restrictions
# even when normal checking of the imported class body is deferred.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, header, entry = root / "impl.ets", root / "api.d.ets", root / "app.ets"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}"]
    consume = [*args, entry, f"--output={root / 'app.abc'}"]
    entry.write_text('module app\nimport { Item } from "./api"\nlet item: Item = {}')
    for api, error in (
        ("literal class Item { constructor() }", "ESE0404"),
        ("literal class Item extends Plain {}\nclass Plain { constructor() }", "ESE0403"),
        ("class Item { x: int = ...; constructor() }", "ESY0409"),
    ):
        header.write_text("module shapes\nexport " + api)
        run(*consume, error=error)
    source.write_text("""module shapes
export literal class Item { x: int = 1 }
export function get(): int { return 7 }
""")
    run(*args, source, f"--output={root / 'lib.abc'}", "--generate-decl:enabled", f"--generate-decl:path={header}")
    generated = header.read_text()
    entry.write_text('module app\nimport { Item } from "./api"\nimport { get } from "./impl"\nlet item: Item = {}')
    run(*consume)
    for api in (generated.replace(" = ...", ""), generated.replace("literal ", "").replace(" = ...", "")):
        header.write_text(api)
        run(*consume, error="ESE1024133")


# A client built once must keep the association between readonly arguments
# and fields if the producer reorders two fields with identical descriptors.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "api.ets", root / "app.ets"
    config, decl, index = root / "config.json", root / "api.d.ets", root / "api.etsd"
    args = [compiler, "--extension=ets", "--thread=0", "--opt-level=1", f"--arktsconfig={config}"]
    config.write_text(json.dumps({"extends": str(base_config), "files": [source.name]}))
    libraries = [root / "old.abc", root / "new.abc"]
    for names, library in zip((("left", "right"), ("right", "left")), libraries):
        source.write_text(f"""module shapes
export interface Pair {{ readonly {names[0]}: int; readonly {names[1]}: int }}
export abstract class Base {{ value: int = 5; read(): int {{ return this.value }} }}
export interface Unused {{ x: int }}
export abstract class PrivateBase {{ private constructor() {{}} }}
export abstract class Incomplete {{ abstract read(): int }}
export abstract class NeedsArgument {{ constructor(n: int) {{}} }}
export class Style {{ width!: int }}
export class TextStyle extends Style {{ color?: int }}
""")
        if library == libraries[0]:
            contract = publish(*args, source, "--generate-decl:enabled", f"--generate-decl:path={decl}",
                               output=library, index=index)
        else:
            run(*args, source, f"--output={library}")
        assert literal_classes(library) == []
    source.unlink()
    client_source = """module app
import { Pair, Base, TextStyle } from shapes
import { reflect } from "arkruntime"
class InterfaceObjectLiteral {}
let calls: int = 0
function next(): int { return ++calls }
export function make(): Pair { return { right: next(), left: next() } }
function main(): void {
    let pair = make()
    let base: Base = { value: 17 }
    let style: TextStyle = { width: 23 }
    console.log(pair.left, pair.right, calls, base.read(), reflect.isLiteralInitializedInterface(pair), style.width)
}
"""
    for mode in ("plain", "only", "index"):
        files = [entry.name]
        options = {}
        if mode == "plain":
            files.append(decl.name)
        else:
            provider = {"path": str(index if mode == "index" else contract)}
            options["dependencies"] = {"shapes": provider}
        config.write_text(json.dumps({"extends": str(base_config), "files": files, "compilerOptions": options}))
        client = root / (mode + ".abc")
        # A concrete class literal still requires inherited late-initialized fields.
        entry.write_text('module app\nimport { TextStyle } from shapes\nlet bad: TextStyle = {}')
        run(*args, entry, f"--output={client}", error="ESE0401")
        entry.write_text(client_source)
        api = client.with_suffix(".etsd")
        plain = client.with_suffix(".d.ets")
        run(*args, entry, f"--output={client}", f"--declaration-output={api}",
            "--generate-decl:enabled", f"--generate-decl:path={plain}")
        assert "%%literal-" not in plain.read_text()
        assert literal_classes(client) == ["app.%%literal-shapes%2EBase", "app.%%literal-shapes%2EPair"]
        assert b"%%literal-" not in api.read_bytes()
        for library in libraries:
            execute(client, library, expected="2 1 2 17 true 23")

    for name, error in (("Incomplete", "ESE381904"), ("NeedsArgument", "ESE0291"), ("PrivateBase", "ESE0291")):
        entry.write_text(f"module app\nimport {{ {name} }} from shapes\nlet bad: {name} = {{}}")
        run(*args, entry, f"--output={root / 'bad.abc'}", error=error)


# The owner is a logical module even for a part, a closure, an alias,
# different type arguments or one ABC containing several consumers.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry, peer = root / "api.ets", root / "app.ets", root / "peer.ets"
    config = root / "config.json"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]
    source.write_text("""module api
export class Bound { value: int = 7 }
export class Child extends Bound {}
export interface Root<T> { readonly item: T }
export interface Left<T> extends Root<T> {}
export interface Right<T> extends Root<T> {}
export interface Box<T extends Bound = Bound> extends Left<T>, Right<T> {
    n: int
    read(): int { return this.item.value + this.n }
}
""")
    peer.write_text("""module peer
import { Box, Bound } from api
export function other(): Box { return { n: 1, item: new Bound() } }
""")
    entry.write_text("""module app with "./part.ets"
import { Box as Container, Bound as Actual, Child } from api
import { other } from peer
import { Type } from "arkruntime"
class Bound {}
type Alias = Container<Child>
function first(): Container { return { item: new Actual(), n: 2 } }
function main(): void {
    let one = first()
    let two = second()
    let three = other()
    two.n++
    console.log(one.read(), two.read(), three.read(), Type.of(one) === Type.of(two), Type.of(one) === Type.of(three))
}
""")
    (root / "part.ets").write_text("""module app part
function second(): Alias {
    let make = (): Alias => { return { n: 3, item: new Child() } }
    return make()
}
""")
    files = [entry.name, peer.name, source.name]
    config.write_text(json.dumps({"extends": str(base_config), "files": files, "compilerOptions": {"outDir": "out"}}))
    single = root / "single"
    single.mkdir()
    for path in (source, peer, entry):
        run(*args, path, f"--output={single / path.with_suffix('.abc').name}")
    run(*args)
    config.write_text(json.dumps({"extends": str(base_config), "files": files[::-1]}))
    combined, incremental = root / "combined.abc", root / "incremental"
    incremental.mkdir()
    run(*args, "--simultaneous", f"--output={combined}")
    run(*args, "--simultaneous", "--incremental", f"--output={incremental}")
    expected = "9 11 8 true false"
    for folder in (single, root / "out", incremental):
        assert literal_classes(folder / "api.abc") == []
        for name in ("app", "peer"):
            assert literal_classes(folder / (name + ".abc")) == [name + ".%%literal-api%2EBox"]
        execute(folder / "app.abc", folder / "peer.abc", folder / "api.abc", expected=expected)
    assert literal_classes(combined) == ["app.%%literal-api%2EBox", "peer.%%literal-api%2EBox"]
    execute(combined, expected=expected)

    # The producer's bound and default must not rebind to app.Bound when
    # only a declaration is available.
    index = single / "api.etsd"
    run(*args, source, f"--output={single / 'api.abc'}", f"--declaration-output={index}")
    config.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, peer.name],
                                  "compilerOptions": {"dependencies": {"api": {
                                      "path": str(index)}}}}))
    run(*args, "--simultaneous", f"--output={combined}")
    assert literal_classes(combined) == ["app.%%literal-api%2EBox", "peer.%%literal-api%2EBox"]
    execute(combined, single / "api.abc", expected=expected)


# Flattening dots to '$' used to identify these two unrelated interfaces
# with the same class name. Both can occur in one module.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, abc = root / "app.ets", root / "app.abc"
    source.write_text("""module app
namespace A { export interface B { readonly value: int } }
interface A$B { readonly value: string }
function main(): void {
    let a: A.B = { value: 42 }
    let b: A$B = { value: "answer" }
    console.log(b.value, a.value)
}
""")
    run(compiler, "--extension=ets", f"--arktsconfig={base_config}", source, f"--output={abc}")
    assert literal_classes(abc) == ["app.%%literal-app%2EA$B", "app.%%literal-app%2EA%2EB"]
    execute(abc, expected="answer 42")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, app, listing = root / "app.ets", root / "app.abc", root / "app.pa"
    entry.write_text("""\
module app
class Item { value: int = 42 }
interface State { readonly item: Item; label: string }
function reader(it: Item): () => int { return (): int => it.value }
function main(): void {
    let state: State = { item: new Item(), label: "app.Item.value" }
    let read = reader(state.item)
    state.item.value++
    console.log(state.label, read())
}
""")
    for level in (0, 1):
        run(compiler, "--extension=ets", f"--arktsconfig={base_config}", f"--opt-level={level}",
            entry, f"--output={app}")
        # A symbol is an ABC string only when it also occurs as a literal.
        execute(app, expected="app.Item.value 43")
        image = app.read_bytes()
        assert b"app.Item.value\0" in image
        assert b"app.%%literal-app%2EState.item\0" not in image
        assert b"app.reader:app.Item;" not in image
        run(runtime.with_name("ark_disasm"), app, listing)
        # A capture and a readonly field each get their value directly from a parameter.
        stores = [line for line in listing.read_text().splitlines() if line.strip().startswith("stobj")]
        assert sum(".%%lambda-" in line for line in stores) == 1, stores
        assert sum(line.endswith("app.%%literal-app%2EState.item") for line in stores) == 1, stores

    # O1 workers share signatures, but each method owns its frame, instruction
    # operands and debug information. Scheduling must not affect the ABC.
    for threads in (2, 4):
        app.unlink()
        run(compiler, "--extension=ets", f"--arktsconfig={base_config}", "--opt-level=1",
            f"--bco-optimizer=--threads={threads}", entry, f"--output={app}")
        assert app.read_bytes() == image
        execute(app, expected="app.Item.value 43")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"compilerOptions": {"baseUrl": "."}}))
    entry, abc = root / "app.ets", root / "app.abc"
    entry.write_text("""module app
import { left } from "./left"
import { right } from "./right"
function main(): void { console.log(left() + right()) }
""")
    (root / "left.ets").write_text('module left\nimport { n } from "./values"\nexport function left(): int { return n }')
    (root / "right.ets").write_text('module right\nimport { n } from "./values"\nexport function right(): int { return n }')
    (root / "values").mkdir()
    (root / "values/index.ets").write_text("module values\nexport const n: int = 21")
    args = [compiler, "--extension=ets", "--simultaneous", f"--arktsconfig={config}", f"--stdlib={stdlib}.etsd",
            f"--output={abc}", "--", entry, root / "left.ets", root / "right.ets"]
    run(*args, root / "values/index.ets")
    execute(abc, expected="42")
    (root / "values/index.ets").unlink()
    (root / "values.ets").write_text("module values\nexport const n: int = 9")
    run(*args, root / "values.ets")
    execute(abc, expected="18")


# Listing parts is a source edit. Filenames, configuration order and
# discovery of unlisted parts cannot change a reference or initializer.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, abc = root / "app.ets", root / "app.abc"
    provider = root / "provider.ets"
    provider.write_text("module provider\nexport function amount(): int { return 7 }\n")
    first = root / "z.ets"
    second = root / "a.ets"
    extra = root / "unlisted.ets"
    extra.write_text('module app part\nfunction hidden(): int { return 100 }\nconsole.log("wrong")')
    head = 'module app part\n'
    left = '''let state = amount()
console.log("first", state)
function choose(x: Object): int { return 1 }
function hidden(): int { return amount() }
'''
    right = '''function choose(x: string): int { return 2 }
console.log("second", hidden())
function snapshot(): () => int { return (): int => hidden() }
'''
    imports = 'import { amount } from "./provider"\n'
    body = '''console.log("root", choose("x"))
function main(): void { console.log(snapshot()(), state) }
'''
    cfg = root / "arktsconfig.json"
    files = [source, first, provider, second, extra]
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [p.name for p in files]}))
    args = [compiler, "--extension=ets", f"--arktsconfig={cfg}", f"--output={abc}"]
    first.write_text(head + left)
    second.write_text('module app p\\u0061rt\n' + right)
    for a, b, order, expected in [
        (first, second, left + right, "first 7\nsecond 7\nroot 1\n7 7"),
        (second, first, right + left, "second 7\nfirst 7\nroot 2\n7 7")
    ]:
        source.write_text("module app\n" + imports + order + body)
        run(*args, "--simultaneous")
        execute(abc, expected=expected)
        source.write_text(f'module app with "./{a.name}", "./{b.name}";\n' + imports + body)
        for selection in (files, files[::-1], [provider, source]):
            cfg.write_text(json.dumps({"extends": str(base_config), "files": [p.name for p in selection]}))
            run(*args, "--simultaneous")
            execute(abc, expected=expected)

    # Paths in the header identify actual files, independent of source globbing.
    depfile = root / "app.d"
    run(*args, source, f"--source-depfile={depfile}")
    deps = depfile.read_text()
    assert all(str(p) in deps for p in (first, second, provider)) and str(extra) not in deps, deps
    renamed = root / "renamed.ets"
    first.rename(renamed)
    source.write_text(source.read_text().replace(first.name, renamed.name))
    run(*args, "--simultaneous")
    execute(abc, expected=expected)

    bad = root / "bad.ets"
    for directive in ('import { item } from "./bad"', 'export * from "./bad"', 'initModule("./bad")'):
        bad.write_text('module bad part\nexport const item = 9\n')
        source.write_text("module app\n" + directive + "\n")
        run(*args, source, error="ESY1024122")
    for header, error in [
        ('with "./missing.ets"', "ESY1024121"),
        ('with "./bad.ets", "././bad.ets"', "ESY1024120"),
        ('with "/outside.ets"', "ESY1024126"),
        ('with "./contract.d.ets"', "ESY1024125"),
        ('with "./app.ets"', "ESY1024123")
    ]:
        (root / "contract.d.ets").write_text("module app part\n")
        bad.write_text("module app part\n")
        source.write_text(f"module app {header}\n")
        run(*args, source, error=error)
    source.write_text('module app with "./bad.ets"\n')
    for invalid in ("module app", "module other part", "export const x = 1"):
        bad.write_text(invalid + "\n")
        run(*args, source, error="ESY1024123")
    for directive in ('import { amount } from "./provider"', 'export * from "./provider"',
                      'export { amount as value } from "./provider"'):
        bad.write_text(head + directive + "\n")
        run(*args, source, error="ESY1024124")

    # Multiple roots can never stand in for an explicit list of parts.
    bad.write_text("module app\n")
    cfg.write_text(json.dumps({"extends": str(base_config), "files": [source.name, bad.name]}))
    run(*args, "--simultaneous", error="same runtime name 'app'")


# The lexical order is shared. Each diagnostic and relative locator still
# belongs to the source file that contains the reference.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, abc = root / "entry.ets", root / "app.abc"
    folder = root / "parts"
    folder.mkdir()
    part, dep = folder / "first.ets", folder / "dep.ets"
    cfg = root / "arktsconfig.json"
    cfg.write_text(json.dumps({"extends": str(base_config), "files": ["entry.ets", "parts/dep.ets"]}))
    dep.write_text('''module dep
export class Item {}
export function value(this: Item): int { return 7 }
console.log("dep")
''')
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={cfg}", f"--output={abc}"]
    header = 'module app with "./parts/first.ets"\n'
    part.write_text('''module app part
static { console.log("part block", later) }
console.log("part")
initModule("./dep")
function read(): int { return new Item().value() }
''')
    source.write_text(header + '''import { Item, value } from "./parts/dep"
let later = 42
static { console.log("root block") }
console.log("root", read())
''')
    for paths in ([source, dep], [part, dep, source], [source, dep, part]):
        run(*args, "--simultaneous", "--", *paths)
        execute(abc, expected="part\ndep\nroot 7\npart block 42\nroot block")

    # Config, command line and imports can select the same physical file.
    # Resolve relative imports from its real directory and protect that input
    # even when the output is reached through a different directory alias.
    alias = root / "alias"
    alias.symlink_to(folder, target_is_directory=True)
    link = folder / "entry.ets"
    link.symlink_to(source)
    roots = [link, alias / dep.name, source, part]
    run(*args, "--simultaneous", "--", *roots)
    execute(abc, expected="part\ndep\nroot 7\npart block 42\nroot block")
    for path in (dep, part):
        original = path.read_bytes()
        run(*args[:-1], "--simultaneous", f"--output={alias / path.name}", "--", *roots,
            error="would overwrite an input file")
        assert path.read_bytes() == original

    source.write_text(header)
    part.write_text('module app part\ninitModule("../entry")\n')
    errors = run(*args, source, error="ESY175127")
    assert "first.ets:2:" in errors and errors.count("error E") == 1, errors
    for use in ("const x = later", "const x = (later = 7)", "let x = 0\nx = later",
                "const x = (): int => later", "const [x] = [later]"):
        declaration = "let later = 2\n"
        for split in (False, True):
            part.write_text("module app part\n" + use + "\n")
            source.write_text((header if split else "module app\n" + use + "\n") + declaration)
            errors = run(*args, source, error="ESE0375: Variable 'later' is used before being assigned.")
            filename = part.name if split else source.name
            assert filename + ":" in errors and errors.count("error E") == 1, errors

    # Access restrictions apply to a caller in a different module, even
    # when the implementation and the restricted member share a directory.
    source.write_text(header + '''import { annotation } from "arkruntime"
@annotation.AccessRestriction(["company.allowed"])
@Retention("SOURCE")
export @interface Team {}
function main(): void { console.log(secret()) }
''')
    part.write_text('module app part\n@Team\nexport function secret(): int { return 7 }\n')
    run(*args, source, "--ast-verifier:phases=each")
    execute(abc, expected="7")
    caller = root / "caller.ets"
    caller.write_text('module caller\nimport { secret } from "./entry"\nconsole.log(secret())\n')
    run(*args, caller, error="ESE154780")

    # A type-only fragment cannot schedule the namespace initializer.
    part.write_text('module app part\nnamespace N { export class Empty {} }\nconsole.log("part")\n')
    source.write_text(header + '''console.log("before")
namespace N { export let n = 1; static { console.log("init") } }
console.log(N.n)
''')
    run(*args, source)
    execute(abc, expected="part\nbefore\ninit\n1")


# Loading an implementation, even through a private import, must not
# silently change the meaning of an earlier declaration.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, header = root / "impl.ets", root / "api.d.ets"
    entry, library = root / "app.ets", root / "lib.abc"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}"]
    consume = [*args, entry, f"--output={root / 'app.abc'}"]
    source.write_text("""module library
export class Item { n: int = 42; private x: int = 7 }
export function value(): int { return 7 }
""")
    (root / "helper.ets").write_text("""module helper
import { value } from "./impl"
export function load(): int { return value() }
""")
    use = 'import { Item } from "./api"'
    body = 'function read(): int { return new Item().n }'
    plain = "module library\nexport class Item { n: int; constructor(); }\nexport function value(): int;"
    run(*args, source, f"--output={library}", "--generate-decl:enabled", f"--generate-decl:path={header}")
    generated = header.read_text()
    narrow = plain.replace("constructor();", "")
    wrong = plain.replace("n: int", "n: string")
    entry.write_text(f"module app\n{use}\n{body}")
    for text, error in ((narrow, "ESE0204"), (wrong, "ESE0091"), (plain, None)):
        header.write_text(text)
        run(*consume, error=error)

    for other in ('import { value } from "./impl"', 'import { load } from "./helper"'):
        for first, second in ((use, other), (other, use)):
            entry.write_text(f"module app\n{first}\n{second}\n{body}")
            for text in (generated, plain):
                header.write_text(text)
                run(*consume)
            for text in (narrow, wrong, plain.replace("value", "other")):
                header.write_text(text)
                error = run(*consume, error="ESE1024133")
                assert "library" in error and "api.d.ets" in error and "impl.ets" in error, error

    # Compare resolved providers. Identical relative locators in two files
    # can select different modules, and different locators can select one.
    (root / "decl").mkdir()
    header = root / "decl" / "api.d.ets"
    (root / "model.ets").write_text("module model\nexport class X { n: int = 42 }")
    (root / "decl" / "model.ets").write_text("module other\nexport class X { n: string = '' }")
    for clause in ('import { X } from "./model"\nexport class Item { x: X = new X() }',
                   'export { X as Item } from "./model"'):
        source.write_text(f"module library\n{clause}\nexport function value(): int {{ return 7 }}")
        run(*args, source, f"--output={library}", "--generate-decl:enabled", f"--generate-decl:path={header}")
        entry.write_text('''module app
import { Item } from "./decl/api"
import { load } from "./helper"
function read(item: Item): Item { return item }
''')
        run(*consume, error="ESE1024133")
        header.write_text(header.read_text().replace("./model", "../model"))
        run(*consume)

    # A change in the order of callable signatures changes overload selection.
    header = root / "api.d.ets"
    source.write_text("""module library
export function choose(x: Object): int { return 1 }
export function choose(x: string): int { return 2 }
""")
    run(*args, source, f"--output={library}", "--generate-decl:enabled", f"--generate-decl:path={header}")
    entry.write_text("""module app
import { choose } from "./api"
import { choose as other } from "./impl"
function read(): int { return choose("s") + other("s") }
""")
    run(*consume)
    header.write_text("""module library
export function choose(x: string): int;
export function choose(x: Object): int;
""")
    run(*consume, error="ESE1024133")


# The plain declaration must match the selected binary, whether its
# published API comes from the ABC or a separate declaration index.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, header = root / "impl.ets", root / "api.d.ets"
    entry, library = root / "app.ets", root / "lib.abc"
    cfg, index = root / "config.json", root / "lib.etsd"
    app = root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0"]
    source.write_text("""module library
export class Item { n: int = 42 }
export function get(): Item { return new Item() }
""")
    contract = publish(*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                       f"--generate-decl:path={header}", output=library, index=index)
    valid = header.read_text()
    source.unlink()
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    for dependency in ({"path": str(contract)}, {"path": str(index)}):
        cfg.write_text(json.dumps({"extends": str(base_config), "files": ["app.ets", "api.d.ets"],
                                   "compilerOptions": {"dependencies": {"library": dependency}}}))
        # A configured dependency is not a second provider until a request selects it.
        header.write_text("module library\nexport class Item { n: int; }")
        entry.write_text('module app\nimport { Item } from "./api"\nfunction f(x: Item): int { return x.n }')
        run(*consume)
        entry.write_text('module app\nimport { Item } from "./api"\nfunction f(): Item { return new Item() }')
        run(*consume, error="ESE0204")
        entry.write_text('module app\nimport { Item } from library\nfunction f(): Item { return new Item() }')
        run(*consume)

        for impl, decl in (("library", "./api"), ("./api", "library")):
            entry.write_text(f"""module app
import {{ Item }} from "{decl}"
import {{ get }} from "{impl}"
function main(): void {{
    let item: Item = get()
    console.log(item.n)
}}
""")
            header.write_text(valid)
            run(*consume)
            execute(app, library, expected="42")
            header.write_text(valid.replace("n: int", "n: string"))
            run(*consume, error="ESE1024133")


# Names of parameters, private members, local import aliases and the order
# of unrelated declarations do not participate in public API matching.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, header = root / "impl.ets", root / "api.d.ets"
    entry, library = root / "app.ets", root / "lib.abc"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}"]
    consume = [*args, entry, f"--output={root / 'app.abc'}"]
    (root / "model.ets").write_text("module model\nexport class Data { n: int = 42 }")
    source.write_text("""module library
import { Data as D } from "./model"
export @interface Info { n: int }
export interface Readable { readonly n: int }
export enum Index { FIRST = 1 + 2, NEXT = FIRST + 1 }
export type Rows<T extends D> = T[]
@Info({n: 9})
export class Item<T> {
    n: int = 0
    next: Item<T> | null = null
    private cached: int = 0
    getValue(x: T): T { return x }
    private choose(x: Object): int { return 1 }
    choose(x: string): int { return 2 }
}
export function a(): int { return 1 }
export function b(): int { return 2 }
""")
    entry.write_text("""module app
import { a } from "./impl"
import { b } from "./api"
function main(): void { console.log(a() + b()) }
""")
    run(*args, source, f"--output={library}", "--generate-decl:enabled", f"--generate-decl:path={header}")
    run(*consume)
    equivalent = """module library
import { Data as Record } from "./model"
export function b(): int;
export function a(): int;
export @interface Info { n: int }
export enum Index { FIRST = 3, NEXT = FIRST + 1 }
export type Rows<U extends Record> = U[]
export interface Readable { get n(): int; }
@Info({n: 9})
export class Item<V> {
    constructor();
    choose(s: String): int;
    next: Item<V> | null;
    getValue(y: V): V;
    n: int;
}
"""
    header.write_text(equivalent)
    run(*consume)
    for name, old, new in (
        ("Item", "n: int;", "protected n: int;"),
        ("Item", "next: Item<V> | null", "next: Item<V>"),
        ("Item", "choose(s: String): int", "choose(s: String): string"),
        ("Item", "getValue(y: V): V", "getValue(y: V): Object"),
        ("Item", "@Info({n: 9})", ""),
        ("Item", "@Info({n: 9})", "@Info({n: 10})"),
        ("Index", "FIRST = 3", "FIRST = 4"),
        ("Info", "@interface Info { n: int }", "@interface Info { n: long }"),
        ("Readable", "get n(): int;", "get n(): string;"),
        ("Rows", "extends Record", "extends Object"),
    ):
        assert equivalent.count(old) == 1, old
        header.write_text(equivalent.replace(old, new))
        output = run(*consume, error="ESE1024133")
        assert f"export '{name}'" in output and output.count("error E") == 1, output


# Re-exported modules keep their defining identity across local aliases.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, header = root / "impl.ets", root / "api.d.ets"
    entry = root / "app.ets"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}"]
    consume = [*args, entry, f"--output={root / 'app.abc'}"]
    for part in ("geometry", "colors"):
        (root / f"{part}.ets").write_text(f"module graphics.{part}\nexport class X {{}}")
    common = 'module library\nimport * as {name} from "./{part}"\nexport {{ {name} as API }}\n'
    entry.write_text("""module app
import { API } from "./impl"
import { API as Other } from "./api"
function f(x: API.X): Other.X { return x }
""")
    source.write_text(common.format(name="Geometry", part="geometry"))
    header.write_text(common.format(name="G", part="geometry"))
    run(*consume)
    header.write_text(common.format(name="G", part="colors"))
    error = run(*consume, error="ESE1024133")
    assert "export 'API'" in error, error


# A consumer can discard the source tree. Public names, overload order
# and the owning record must agree in all four forms of the library.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, part = root / "library.ets", root / "part.ets"
    entry, app = root / "app.ets", root / "app.abc"
    lib, decl, index = root / "library.abc", root / "api.d.ets", root / "library.etsd"
    cfg = root / "arktsconfig.json"
    source.write_text('''module library with "./part.ets"
export function choose(x: string): int { return 2 }
function hidden(): int { return 19 }
''')
    part.write_text('''module library part
export class Item { read(): int { return hidden() } }
export function choose(x: Object): int { return 1 }
''')
    entry.write_text('''module app
import { Item, choose } from "library"
function main(): void { console.log(new Item().read(), choose("x")) }
''')
    args = [compiler, "--extension=ets", "--thread=0"]
    only = publish(*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                   f"--generate-decl:path={decl}", output=lib, index=index)
    contract, fragment = root / "contract.d.ets", root / "fragment.d.ets"
    assert "part.ets" not in decl.read_text() and "hidden" not in decl.read_text()
    contract.write_text('module library with "./fragment.d.ets"\n')
    fragment.write_text(decl.read_text().replace("module library\n", "module library part\n"))
    for inputs, options in [
        (["library.ets"], {}),
        (["api.d.ets"], {}),
        (["contract.d.ets"], {}),
        ([], {"dependencies": {"library": {"path": str(only)}}}),
        ([], {"dependencies": {"library": {"path": str(index)}}})
    ]:
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, *inputs],
                                   "compilerOptions": options}))
        deps = root / "app.d"
        run(*args, f"--arktsconfig={cfg}", entry, f"--output={app}", f"--source-depfile={deps}")
        execute(app, lib, expected="19 1")
        if inputs:
            assert str(root / inputs[0]) in deps.read_text()
            (root / inputs[0]).unlink()
        if inputs == [source.name]:
            assert str(part) in deps.read_text()
            part.unlink()
        if inputs == [contract.name]:
            assert str(fragment) in deps.read_text()
            fragment.unlink()


# Annotation arguments get their types from the provider. A local ValueArray,
# a module alias or a standard annotation's short name must not change them.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "lib.ets", root / "app.ets"
    cfg, app = root / "arktsconfig.json", root / "app.abc"
    lib, decl, index = root / "lib.abc", root / "lib.d.ets", root / "lib.etsd"
    args = [compiler, "--extension=ets", "--thread=0"]
    consume = [*args, f"--arktsconfig={cfg}", entry, f"--output={app}"]
    source.write_text('''module tags
export @interface Target { longs: ValueArray<long> }
export @interface Retention {}
''')
    contract = publish(*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                       f"--generate-decl:path={decl}", output=lib, index=index)
    for inputs, options in [
        ([source.name], {}),
        ([decl.name], {}),
        ([], {"dependencies": {"tags": {"path": str(contract)}}}),
        ([], {"dependencies": {"tags": {"path": str(index)}}}),
    ]:
        cfg.write_text(json.dumps({"extends": str(base_config), "files": [entry.name, *inputs],
                                   "compilerOptions": options}))
        entry.write_text('''module app
import * as T from tags
import { Retention } from tags
class ValueArray {}
@T.Target({longs: [4294967297, -4294967297]})
@Retention
class Box { value: int = 42 }
function main() { console.log(new Box().value) }
''')
        run(*consume, "--ast-verifier:phases=each")
        execute(app, lib, expected="42")
        listing = app.with_suffix(".pa")
        run(runtime.with_name("ark_disasm"), app, listing)
        text = listing.read_text()
        assert "i64 4294967297" in text and "i64 -4294967297" in text, text

        entry.write_text('''module app
import * as T from tags
import { Retention } from tags
@T.Retention @Retention class Box {}
''')
        run(*consume, error="ESE0041")


def check_component_owner(abc, external):
    listing = abc.with_suffix(".pa")
    run(runtime.with_name("ark_disasm"), abc, listing)
    lines = listing.read_text().splitlines()
    for prefix in (".record my.component ", ".function i32 my.component.render() "):
        matches = [line for line in lines if line.startswith(prefix)]
        assert len(matches) == 1 and ("external" in matches[0]) == external, (abc, matches)


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, abc, listing = root / "fields.ets", root / "fields.abc", root / "fields.pa"
    source.write_text("""module fields
export @interface Fields {
    longs: ValueArray<long>
    fractions: ValueArray<float>
}
@Fields({longs: [4294967297, -4294967297], fractions: [1.25f, -0.5f]})
export class Owner {}
""")
    run(compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}", source, f"--output={abc}")
    run(runtime.with_name("ark_disasm"), abc, listing)
    text = listing.read_text()
    assert "i64[] longs <" in text and "f32[] fractions <" in text, text
    assert "i64 4294967297\n\ti64 -4294967297" in text, text
    assert "f32 1.25\n\tf32 -0.5" in text, text
    assert "ets.annotation.element.name=longs" in text and "ets.annotation.element.name=fractions" in text, text


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, abc = root / "app.ets", root / "app.abc"
    # Enum inference runs before binding. Both functions reach flow analysis,
    # but only compute keeps all 24,000 operations in the typed body.
    chain = " + 3 - 1" * 12000
    entry.write_text(f"""module app
enum Steps {{ First = 7{chain}, Second }}
function compute(start: int): int {{ return start{chain}; }}
function folded(): int {{ return 7{chain}; }}
function main(): void {{ console.log(compute(7), folded(), Steps.Second.valueOf()); }}
""")
    run(compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}", entry, f"--output={abc}")
    execute(abc, expected="24007 24007 24008")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, abc, listing = root / "app.ets", root / "app.abc", root / "app.pa"
    entry.write_text("""module app
function main(): void {
    const prefix = "key";
    const limit: int = 2 + 3;
    const label = () => prefix;
    const nested = () => () => limit;
    const value = new Object();
    const read = () => value;
    let n: int = 7;
    const counter = () => n;
    n = 9;
    console.log(label(), nested()(), read() === value, counter());
}
""")
    run(compiler, "--extension=ets", "--thread=0", f"--arktsconfig={base_config}", entry, f"--output={abc}")
    execute(abc, expected="key 5 true 9")
    run(runtime.with_name("ark_disasm"), abc, listing)
    lambdas = [line for line in listing.read_text().splitlines()
               if line.startswith(".function ") and " app.lambda_invoke-" in line]
    # Only the object and the mutable cell require storage in a closure.
    assert len(lambdas) == 5 and sum("()" in line for line in lambdas) == 3, lambdas


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    first, second = root / "ui/view.ets", root / "api/view.ets"
    entry = root / "entry.ets"
    first.parent.mkdir()
    second.parent.mkdir()
    first.write_text("""/* header */
'use static'
module my.component with "../api/view.ets"
function hidden(): int { return 12; }
export function render(): int { return hidden() + second(); }
console.log("ready");
""")
    second.write_text("""module my.component part
const one = 2 - 1;
function second(): int { return hidden() + one; }
export function greet(): int { return second(); }
""")
    entry.write_text("""module app
import {render} from "my.component";
import {greet} from "./ui/view";
function main(): void { console.log(render(), greet()); }
""")
    config = root / "arktsconfig.json"
    members = ["ui/view.ets", "api/view.ets"]
    options = {"baseUrl": "."}
    project = {"extends": str(base_config), "compilerOptions": options, "files": ["entry.ets", *members]}
    config.write_text(json.dumps(project))
    project_args = [compiler, "--extension=ets", "--arktsconfig=" + str(config)]
    args = [*project_args, "--thread=0"]
    lib = root / "lib.abc"
    app = root / "app.abc"
    run(*args, entry, "--output=" + str(app))
    declaration = root / "contract.d.ets"
    run(*args, first, "--output=" + str(lib), "--generate-decl:enabled",
        "--generate-decl:path=" + str(declaration))
    assert "module my.component\n" in declaration.read_text()
    assert "view.ets" not in declaration.read_text()
    execute(app, lib)
    run(*args, second, "--output=" + str(lib), error="ESY1024122")

    # Each module can shadow the prelude. Automatic bindings are never re-exported.
    original = entry.read_text()
    entry.write_text('module app\nimport { Date as D } from "std/core";\n'
                     'function f(x: Date): D { return x; }\n'
                     'function g(x: D): Date { return x; }\n')
    run(*args, entry, "--output=" + str(app))
    entry.write_text('module app\nfunction f(): Object { return new Box<int>(1); }\n')
    run(*args, entry, "--output=" + str(app), error="Cannot find type 'Box'")
    entry.write_text('module app\nimport { Date as D } from "my.component";\n')
    run(*args, "--simultaneous", "--output=" + str(app), error="ESE0356: Cannot find imported name 'Date'.")
    entry.write_text(original)
    original = second.read_text()
    second.write_text(original + "class Date { value: int = 37 }\n"
                      "function local(date: Date): int { return date.value }\n")
    run(*args, "--simultaneous", "--output=" + str(app))
    second.write_text(second.read_text() + "class Date {}\n")
    run(*args, "--simultaneous", "--output=" + str(app), error="ESE0369: Identifier 'Date' has already been declared.")
    second.write_text(original)

    # The same file can match both an include pattern and an explicit path.
    project["files"] = ["entry.ets", "api/../ui/view.ets"]
    project["include"] = ["**/*.ets"]
    project["exclude"] = ["contract.d.ets", "excluded.ets"]
    excluded = root / "excluded.ets"
    excluded.write_text("module my.component\nfunction hidden(): int { return 7; }")
    options["outDir"] = "output"
    config.write_text(json.dumps(project))
    run(*args)
    out = root / "output"
    assert sorted(out.rglob("*.abc")) == [out / "app.abc", out / "my/component.abc"]
    execute(out / "app.abc", out / "my/component.abc")
    run(*args, "--simultaneous", "--output=" + str(app))
    execute(app)
    # Parallel workers must emit the same definitions in the same order.
    serial = app.read_bytes()
    run(*project_args, "--thread=3", "--simultaneous", "--output=" + str(app))
    assert app.read_bytes() == serial
    del options["outDir"]
    config.write_text(json.dumps(project))
    incremental = root / "incremental"
    incremental.mkdir()
    incremental_args = [*args, "--simultaneous", "--incremental", f"--output={incremental}"]
    run(*incremental_args)
    assert sorted(incremental.rglob("*.abc")) == [incremental / "app.abc", incremental / "my/component.abc"]
    execute(incremental / "app.abc", incremental / "my/component.abc")

    # Both imports refer to one definition. Only the combined output and
    # the component's own incremental output may contain its implementation.
    check_component_owner(app, external=False)
    check_component_owner(incremental / "app.abc", external=True)
    check_component_owner(incremental / "my/component.abc", external=False)

    # A new source contributes only after the root lists it.
    third = root / "third.ets"
    third.write_text("module my.component part\nfunction answer(): int { return 12; }")
    original = first.read_text()
    needs_answer = original.replace("return 12;", "return answer();")
    first.write_text(needs_answer)
    run(*incremental_args, error="ESE0143: Cannot resolve name 'answer'.")
    first.write_text(needs_answer.replace('with "../api/view.ets"', 'with "../api/view.ets", "../third.ets"'))
    run(*incremental_args)
    execute(incremental / "app.abc", incremental / "my/component.abc")
    third.unlink()
    run(*incremental_args, error="ESY1024121")
    first.write_text(original)
    del project["include"], project["exclude"]
    project["files"] = ["entry.ets", *reversed(members)]
    config.write_text(json.dumps(project))

    args.append("--output=" + str(root / "probe.abc"))
    extra = root / "extra.ets"
    extra.write_text("module empty")
    run(*args, extra)
    extra.write_text("module empty export class Example {}")
    run(*args, extra, error="Unexpected token")
    extra.write_text("module my.component")
    run(*args, extra, error="ESY1024116")
    # Require both definitions. A search path alone does not compose them.
    extra.write_text("module my; import { render } from my.component; class component {}")
    run(*args, extra, error="ESE0369")
    body = second.read_text()
    second.write_text(body + "export const missing: int;")
    for mode in ([first], ["--simultaneous"]):
        errors = run(*args, *mode, error="ESY0100")
        assert errors.count("error E") == 1, errors
    unused = '// @SuppressWarnings("unchecked-cast")\n'
    second.write_text(unused + body)
    assert "W326047" in run(*args, first)
    second.write_text(body)
    first_body = first.read_text()
    first.write_text(unused + first_body)
    assert "W326047" in run(*args, first)
    first.write_text(first_body)
    second.write_text(body + "function hidden(): int { return 7; }")
    run(*args, first, error="ESE0130")
    for statement in ["console.log(1);", "let n = 1;", "const n = hidden();", "static { console.log(2); }"]:
        second.write_text(body + statement)
        run(*args, first)
    second.write_text(body)
    consumer = entry.read_text()
    for path in ["./ui", "./api"]:
        entry.write_text(consumer.replace("my.component", path))
        run(*args, entry, error="ESE0359")
    index = first.with_name("index.ets")
    index.write_text('module another.name\nexport {render} from "./view";')
    entry.write_text(consumer.replace("my.component", "./ui"))
    run(*args, entry)
    index.unlink()
    entry.write_text(consumer)
    helper = second.with_name("helper.ets")
    helper.write_text("module helper; export function value(): int { return 12; }")
    first.write_text(first_body.replace("return 12;", "return value();").replace(
        "function hidden", 'import {value} from "../api/helper";\nfunction hidden'))
    second.write_text(body.replace("2 - 1", "value() - 11"))
    run(*args, first)
    second.unlink()
    run(*args, first, error="api/view.ets")

    args.pop()
    project["files"] = ["entry.ets", "contract.d.ets"]
    config.write_text(json.dumps(project))
    entry.write_text(entry.read_text().replace("./ui/view", "./contract"))
    run(*args, entry, "--output=" + str(app))
    execute(app, lib)

    options["outDir"] = "consumer"
    config.write_text(json.dumps(project))
    run(*args)
    assert list((root / "consumer").rglob("*.abc")) == [root / "consumer/app.abc"]
    execute(root / "consumer/app.abc", lib)
    del options["outDir"]
    config.write_text(json.dumps(project))

    entry.write_text("function main(): void {}")
    text = run(*args, entry, "--output=" + str(app))
    assert "W1024112" in text and "'entry'" in text and "'entry.ets'" in text, text
    run(*args, entry, "--output=" + str(app), "--warnings-as-errors", error="W1024112")

    entry.write_text('// @SuppressWarnings("implicit-module-name")\nfunction main(): void {}')
    run(*args, entry, "--output=" + str(app), "--warnings-as-errors")

    project["files"] = ["entry.ets", "extra.ets"]
    options["outDir"] = "output"
    config.write_text(json.dumps(project))
    entry.write_text("module isolated; export class Nested {}")
    extra.write_text("module isolated.Nested")
    run(*args, error="ESE0369")

    entry.write_text("module ui.view")
    first.write_text("export class Example {}")
    project["files"] = ["entry.ets", "ui/view.ets"]
    options.update(rootDir=".", outDir="collision")
    config.write_text(json.dumps(project))
    run(*args, error="EAC1024117")
    assert not (root / "collision/ui/view.abc").exists()

    # The default include pattern must select only the root.
    local = root / "local"
    local.mkdir()
    config = local / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config)}))
    a, b = local / "one.ets", local / "two.ets"
    a.write_text('module shared with "./two.ets"\nexport function read(): int { return localValue(); }')
    b.write_text("module shared part\nfunction localValue(): int { return 1; }")
    run(compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={lib}", a)

    # A relative import reads the selected file even if an unrelated binary
    # left a declaration under the same filename in the shared cache.
    cache = root / "cache"
    cache.mkdir()
    (cache / "lib.etscache").write_text("export function unrelated(): int;")
    standalone = root / "standalone.json"
    standalone.write_text(json.dumps({"extends": str(base_config),
                                      "compilerOptions": {"cacheDir": str(cache)},
                                      "files": ["entry.ets"]}))
    source = root / "lib.ets"
    source.write_text("module some.library\nexport function read(): int { return 7; }")
    index = root / "index.ets"
    index.write_text('module library.api\nexport {read} from "./lib";')
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={standalone}", f"--output={app}", entry]
    entry.write_text('module app\nimport * as Api from "./index";\nconsole.log(Api.read());')
    run(*args)
    entry.write_text(entry.read_text().replace("Api.read()", "read()"))
    run(*args, error="ESE0143: Cannot resolve name 'read'.")
    entry.write_text('module app\nimport {read} from "./index";\nconsole.log(read());')
    run(*args)
    # Export contracts apply even when a client never requests the body.
    source.write_text("module some.library\nexport function read() { return 7; }")
    for path in [entry, source]:
        output = run(*args[:-1], path, error="ESE71336")
        assert output.count("ESE71336") == 1 and "[lib.ets:2:" in output, output
    source.write_text("module some.library\nexport function read(): int { return 7; }\n"
                      "export class Unused { value() { return 1; } }")
    output = run(*args, error="ESE71336")
    assert output.count("ESE71336") == 1 and "[lib.ets:3:" in output, output
    source.write_text("module some.library\nexport function read(): int { return missing(); }\n"
                      "export class C { constructor() {} private value() { return 1; } }")
    run(*args)
    # Parse-only emits the syntax dump even when the name cannot be bound.
    syntax = run(*args[:-1], source, "--parse-only", "--dump-ast")
    assert '"name": "missing"' in syntax and '"type": "Program"' in syntax, syntax
    run(*args[:-1], source, error="ESE0143")
    # A missing dependency prevents lowering but leaves the statement intact for tooling.
    phase = "plugins-after-parse"
    source.write_text('module some.library\ninitModule("./missing.ets");')
    dump = run(*args[:-1], source, "--exit-after-phase", phase, "--dump-after-phases", phase, error="F0019")
    tree, _ = json.JSONDecoder().raw_decode(dump.split("\n", 1)[1])
    statement, = tree["statements"]
    assert statement["expression"]["callee"]["name"] == "initModule", statement
    # Check the parsed tree before interface properties become accessors.
    source.write_text("module some.library\ninterface Fields { readonly run?: (input: int[]) => int; }")
    dump = run(*args[:-1], source, "--exit-after-phase", phase, "--dump-after-phases", phase)
    tree = json.loads(dump.split("\n", 1)[1])
    field, = tree["statements"][0]["body"]["body"]
    assert field["typeAnnotation"]["type"] == "FunctionType" and "typeAnnotation" not in field["key"], field
    # Local type declarations are rejected during parsing, even in an
    # imported body that the binder never enters.
    for local in ("interface Local {}", "enum Local { Value }"):
        source.write_text(f"module some.library\nexport function read(): int {{ {local} return 7; }}")
        output = run(*args, error="ESY0040")
        assert output.count("ESY0040") == 1 and "[lib.ets:2:" in output, output
    # A possible exception in an unused body must not change import validity.
    for body in (
        "let a = new int[1 - 2](3);",
        "let a = new int[1 - 2]((i: int) => i);",
        "const n: int = -1; let a = new int[n](3);",
        "let a = new int[1 < 2 ? -1 : 3 + 4](0);",
        "const zero: int = 0; let x = 1 % zero;",
    ):
        source.write_text("module some.library\nexport function read(): int { return 7; }\n"
                          f"function unused(): void {{ {body} }}")
        for path in (entry, source):
            run(*args[:-1], path)

    source.write_text("module some.library\nexport function read(): int { return 7; }\n"
                      "function unused(): void { const n: byte = 100 + 50; }")
    for path in (entry, source):
        output = run(*args[:-1], path, error="ESE0345")
        assert output.count("ESE0345") == 1 and "[lib.ets:3:36]" in output, output
    source.write_text("module some.library")
    run(*args, error="ESE0356")

    entry.write_text('module app\nfunction check(): void { +("foo"); +("bar"); }')
    output = run(*args, error="ESE0066")
    assert output.count("ESE0066") == 2 and "ESE0347" not in output, output
    entry.write_text("module app\nfunction take(value: float): void {}\n"
                     "function check(): void { take(16777216 + 1); }")
    output = run(*args, error="ESE0046")
    assert "[entry.ets:3:31]" in output, output
    entry.write_text("module app\nfunction count(): int { const enabled = false; return enabled ? 3 : 1; }")
    output = run(*args)
    assert "W0026" not in output, output
    entry.write_text("module app\nfunction count(): int { return false ? 3 : 1; }")
    output = run(*args)
    assert output.count("W0026") == 1, output
    entry.write_text("module app\n@interface Tag { value: int }\n@Tag(1 / 0) class Box {}")
    output = run(*args, error="ESE0012")
    assert output.count("ESE0012") == 1, output

    # Wildcard conflicts depend on the declarations reached, even if a
    # forwarding module renames a class or the client never mentions it.
    left, right = root / "left.ets", root / "right.ets"
    for origin in ("one", "two"):
        (root / f"{origin}.ets").write_text(f"module {origin}\nexport class Item {{}}")
    left.write_text('module left\nexport { Item as X } from "./one";')
    for first_path, second_path in [("left", "right"), ("right", "left")]:
        index.write_text(f'module gateway\nexport * from "./{first_path}";\n'
                         f'export * from "./{second_path}";\nexport class Other {{}}')
        right.write_text('module right\nimport { Item as Y } from "./one"; export { Y as X };')
        entry.write_text('module app\nimport { X } from "./index"; function identity(x: X): X { return x; }')
        run(*args)
        right.write_text('module right\nexport { Item as X } from "./two";')
        run(*args, error="ESE685267")
        entry.write_text('module app\nimport { Other } from "./index";')
        run(*args, error="ESE685267")

    # A cycle can return to the same module under a different name.
    left.write_text('module left\nexport { Y as X } from "./right"; export class Z {}')
    right.write_text('module right\nexport { Z as Y } from "./left";')
    entry.write_text('module app\nimport { X } from "./left"; function identity(x: X): X { return x; }')
    run(*args)
    right.write_text('module right\nexport { X as Y } from "./left";')
    run(*args, error="ESE0361")

    # Reopening a namespace in another part does not create another
    # namespace scope or permit a second static block.
    part = root / "ns.ets"
    part.write_text('module app part\nexport namespace N { export let n: int; static { n = 1 } }')
    entry.write_text('module app with "./ns.ets"\nexport namespace N { static { n = 2 } }')
    run(*args, error="ESY0034")
    part.unlink()

    # One interface can contain multiple modules that import each other by path.
    # A default method in a cached interface uses declaration-only syntax.
    opts = {"baseUrl": ".", "package": "@test/lib", "cacheDir": str(cache)}
    batch = {"extends": str(base_config), "compilerOptions": opts, "files": ["a.ets", "b.ets"]}
    standalone.write_text(json.dumps(batch))
    (root / "a.ets").write_text("""
export interface I { greet(): int { return 7; } }
export function read(): int { return 7; }
""")
    (root / "b.ets").write_text("""
import {I, read} from "./a";
export class B implements I {}
export class Token { value: int = 12; }
export class Reader<T> {
    saved: T | undefined;
    read(x: Token): int { return x.value; }
    read(x: string): int { return x.length; }
    echo<U extends T>(x: U): U { return x; }
    unused(x: T): T { return x; }
}
export namespace Nested {
    export class Token { value: int = 37; }
    export interface Source<T> { getValue(): T; }
    export class Box implements Source<Token> {
        getValue(): Token { return new Token(); }
    }
}
export function twice(): int { return read() * 2; }
""")
    index = lib.with_suffix(".etsd")
    run(*args[:-2], f"--declaration-output={index}", "--simultaneous", f"--output={lib}")
    del opts["package"]
    opts["dependencies"] = {"@test/lib": {"path": str(index)}}
    batch["files"] = ["entry.ets"]
    standalone.write_text(json.dumps(batch))
    entry.write_text("""module app
import {B, twice} from "@test/lib/b";
import {read} from "@test/lib/a";
console.log(new B().greet() + twice() + read());
""")
    run(*args)
    execute(app, lib, expected="28")

    # First use from another module must bind both the heritage clause and
    # the return type in Nested, even with homonyms in both outer scopes.
    entry.write_text("""module app
import {Nested as N} from "@test/lib/b";
class Token {}
interface Source<T> {}
function main(): void {
    const box: N.Source<N.Token> = new N.Box();
    console.log(box.getValue().value, new N.Box().getValue().value);
}
""")
    run(*args)
    execute(app, lib, expected="37 37")

    # A fully qualified module name still needs its parent for relative imports.
    opts["dependencies"]["@test/lib.b"] = {"path": str(index)}
    standalone.write_text(json.dumps(batch))
    entry.write_text('module app\nimport {B} from "@test/lib.b";\nconsole.log(new B().greet());')
    run(*args)
    execute(app, lib, expected="7")

    # Newer cache files from a different build cannot replace either the
    # requested module or a relative import within the chosen binary.
    cached = cache / "@test/lib"
    cached.mkdir(parents=True, exist_ok=True)
    (cached / "a.etscache").write_text("export interface Unrelated {}")
    (cached / "b.etscache").write_text("export class Unrelated {}")
    entry.write_text("""module app
import {B} from "@test/lib/b";
import {I} from "@test/lib/a";
const receiver: I = new B();
console.log(receiver.greet());
""")
    run(*args)
    execute(app, lib, expected="7")

    # A cached declaration cannot supply a module absent from the chosen interface.
    (cached / "absent.etscache").write_text("export class Missing {}")
    entry.write_text('module app\nimport {Missing} from "@test/lib/absent";')
    run(*args, error="F0014: Cannot determine a module name for '@test/lib/absent'.")

    # Resolve each group in the producer's scope. Neither the client's
    # homonym nor the order of the calls can affect the selected prototypes.
    for calls, expected in [('reader.read(reader.echo(new Item())), reader.read("ab")', "12 2"),
                            ('reader.read("ab"), reader.read(reader.echo(new Item()))', "2 12")]:
        entry.write_text(f"""module app
import {{Reader, Token as Item}} from "@test/lib/b";
class Token {{}}
function main(): void {{
    const reader = new Reader<Item>();
    console.log({calls});
}}
""")
        run(*args)
        run(runtime.with_name("ark_disasm"), app, app.with_suffix(".pa"))
        code = app.with_suffix(".pa").read_text()
        assert "Reader.unused" not in code, code
        execute(app, lib, expected=expected)

    # The named and namespace bindings share a declaration. Each application
    # substitutes its own argument for both the field and the method.
    for first, second, expected in [("r.saved!.value", "s.saved!.length", "12 3"),
                                    ("s.saved!.length", "r.saved!.value", "3 12")]:
        entry.write_text(f"""module app
import {{Reader as R, Token}} from "@test/lib/b";
import * as lib from "@test/lib/b";
function main(): void {{
    const r = new R<Token>();
    const s = new lib.Reader<string>();
    r.saved = r.echo(new Token());
    s.saved = s.echo("abc");
    console.log({first}, {second});
}}
""")
        run(*args)
        execute(app, lib, expected=expected)

    opts["dependencies"]["@test/lib"].update(mainFile="a", alias=["shortcut"])
    standalone.write_text(json.dumps(batch))
    for name in ("@test/lib", "shortcut"):
        entry.write_text(f'module app\nimport {{read}} from "{name}";\nconsole.log(read());')
        run(*args)
        execute(app, lib, expected="7")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config = root / "arktsconfig.json"
    lib, app = root / "lib.abc", root / "app.abc"
    src = root / "lib"
    (src / "view").mkdir(parents=True)
    (src / "view/index.ets").write_text("""
export interface Item { n?: int; twice(): int { return 42; } }
export class DefaultItem implements Item {
    protected layout(a: readonly int[], b: readonly Array<int>, c: readonly [int, int]): void {}
}
""")
    (src / "view/shape.svg.ets").write_text(
        'import { Item } from "./index";\nexport function read(x: Item): int { return x.n ?? x.twice(); }')
    project = {"extends": str(base_config), "compilerOptions": {"baseUrl": "lib", "package": "ui.widgets"},
               "files": ["lib/view/index.ets", "lib/view/shape.svg.ets"]}
    config.write_text(json.dumps(project))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]
    index = root / "lib.etsd"
    contract = publish(*args, "--simultaneous", output=lib, index=index)
    # No producer source is available. The three spellings must share the same Item.
    (src / "view/index.ets").unlink()
    (src / "view/shape.svg.ets").unlink()
    entry = root / "app.ets"
    entry.write_text("""module app
import {Item, DefaultItem} from "ui.widgets/view"
import {Item as Named} from "ui.widgets/view/index"
import {Item as Mapped} from "#item"
import {read} from "./lib/view/shape.svg"
class View extends DefaultItem {
    protected override layout(a: readonly int[], b: readonly Array<int>, c: readonly [int, int]): void {}
}
function main(): void {
    let value: Named = new View()
    let mapped: Mapped = value
    let alias: Item = mapped
    console.log(alias.n ?? read(alias), alias.twice())
}
""")
    project["files"] = ["app.ets"]
    project["compilerOptions"] = {"baseUrl": ".", "paths": {"ui.widgets": ["./lib"], "#item": ["./lib/view/index"]},
                                  "dependencies": {"ui.widgets": {"path": str(contract)}}}
    config.write_text(json.dumps(project))
    run(*args, entry, f"--output={app}")
    execute(app, lib, expected="42 42")
    original = app.read_bytes()
    project["compilerOptions"]["dependencies"]["ui.widgets"]["path"] = str(index)
    config.write_text(json.dumps(project))
    run(*args, entry, f"--output={app}")
    assert app.read_bytes() == original
    run(runtime.with_name("ark_disasm"), app, app.with_suffix(".pa"))
    members = [line for line in app.with_suffix(".pa").read_text().splitlines()
               if line.startswith(".function ") and (".Item.%%get-n(" in line or ".Item.twice(" in line)]
    assert len(members) == 2 and all("external" in line and "noimpl" not in line for line in members), members


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config, entry = root / "arktsconfig.json", root / "app.ets"
    lib, app, index = root / "lib.abc", root / "app.abc", root / "lib.etsd"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]
    src = root / "lib"
    src.mkdir()
    # The local default binding D must never resolve to the unrelated named export D.
    (src / "model.ets").write_text("""export default class Default { x: int = 10 }
export class D { x: int = 55 }
export class Named { x: int = 12 }
""")
    (src / "named.ets").write_text("""import D, {Named as N} from "./model"
export type Pick = D
export function make(): D { return new D() }
export function named(): N { return new N() }
""")
    (src / "namespace.ets").write_text("""import D, * as M from "./model"
export type Other = D
export type Item = M.Named
""")
    (src / "aliases.ets").write_text("""import {default as D, default as E} from "./model"
export type First = D
export type Second = E
""")
    factory = src / "factory.ets"
    factory.write_text("""export class Closed {
    private constructor() {}
    static create(): Closed { return new Closed() }
    value: int = 32
}
export class WithArg { private constructor(x: int) {} }
export class Base {
    value: int = 0
    private constructor() {}
    private constructor(s: string) {}
    protected constructor(x: Object) { this.value = 42 }
    read(x: int): int { return this.value + x }
}
""")
    sources = sorted(src.glob("*.ets"))

    def publish_library():
        project = {"extends": str(base_config), "files": [str(path) for path in sources],
                   "compilerOptions": {"baseUrl": str(src), "package": "lib"}}
        config.write_text(json.dumps(project))
        publish(*args, "--simultaneous", output=lib, index=index)
        return index.read_bytes()

    def check_client(dependencies):
        options = {"baseUrl": ".", "paths": {"lib": [str(src)]}, "dependencies": dependencies}
        config.write_text(json.dumps({"extends": str(base_config), "files": [str(entry)], "compilerOptions": options}))
        entry.write_text("""module app
import {Pick, make, named} from "lib/named"
import {Other, Item} from "lib/namespace"
import {First, Second} from "lib/aliases"
import {Closed, Base} from "lib/factory"
class Child extends Base {
    constructor() { super("public") }
    label(): int { return 7 }
    score: int = 9
}
function main(): void {
    let child = new Child()
    let read = child.read
    console.log(new Pick().x + named().x, make().x, new Other().x + new Item().x,
                new First().x + new Second().x, Closed.create().value, child.value, read(1), child.label(), child.score)
}
""")
        run(*args, entry, f"--output={app}")
        execute(app, lib, expected="22 10 22 20 32 42 43 7 9")
        image = app.read_bytes()
        failures = []
        for statement, error in (("function f(): void { new Closed() }", "ESE0204"),
                                 ("function f(): void { new WithArg() }", "ESE0204"),
                                 ("class Child extends Closed {}", "ESE0192"),
                                 ("function f(): Closed { return {value: 1} }", "ESE0291"),
                                 ("function f(a: Base): void { a.label }", "ESE0087"),
                                 ("function f(a: Base): void { a.score() }", "ESE0087"),
                                 ('function f(a: Base): void { a.read("x") }', "ESE0046")):
            entry.write_text('module app\nimport {Closed, WithArg, Base} from "lib/factory"\n' + statement)
            failures.append(run(*args, entry, f"--output={app}", error=error))
        return image, failures

    # Private edits cannot change lookup, diagnostics or code generation even with source dependencies.
    original = publish_library()
    before = check_client({})
    factory.write_text(factory.read_text().replace("private constructor(s: string) {}", """private constructor(n: int) {}
    private read(x: string): int { return 0 }
    private label: int = 0
    private score(): int { return 0 }"""))
    updated = publish_library()
    assert updated == original
    after = check_client({})
    for path in sources:
        path.unlink()
    standalone = check_client({"lib": {"path": str(index.with_suffix(".only.etsd"))}})
    combined = check_client({"lib": {"path": str(index)}})
    assert before == after == standalone == combined


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config = root / "arktsconfig.json"
    lib, app, index = root / "lib.abc", root / "app.abc", root / "lib.etsd"
    producer, client = root / "index.ets", root / "client.ets"
    project = {"extends": str(base_config), "compilerOptions": {"baseUrl": "."}, "files": [producer.name]}
    config.write_text(json.dumps(project))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]

    def produce(expression, result="int"):
        producer.write_text(f"module numbers.index\nexport function answer(): {result} {{ return {expression} }}")
        run(*args, "--simultaneous", f"--declaration-output={index}", f"--output={lib}")
        return index.read_bytes()

    original = produce("21 + 21")
    assert produce("41") == original
    assert produce("'42'", "string") != original
    # Neither a renamed local binding used only in the implementation nor a
    # different body changes the checked interface. An enum value does.
    helper = root / "helper.ets"
    helper.write_text("module numbers.helper\nexport function value(): int { return 42 }")
    project["files"].append(helper.name)
    config.write_text(json.dumps(project))

    def declare(alias, value):
        producer.write_text(f"""module numbers.index
import {{value as {alias}}} from "./helper"
export enum Code {{ Answer = {value} }}
export function answer(): int {{ return {alias}() }}
""")
        run(*args, "--simultaneous", f"--declaration-output={index}", f"--output={lib}")
        return index.read_bytes()

    with_enum = declare("first", 42)
    assert declare("second", 42) == with_enum
    assert declare("second", 7) != with_enum
    helper.unlink()
    project["files"].remove(helper.name)
    config.write_text(json.dumps(project))
    assert produce("42") == original
    abc = lib.read_bytes()
    run(*args, "--simultaneous", f"--output={lib}")
    assert lib.read_bytes() == abc
    contract = publish(*args, "--simultaneous", output=lib, index=index)
    producer.unlink()
    project["compilerOptions"]["dependencies"] = {"numbers": {"path": str(contract)}}
    project["files"] = [client.name]
    config.write_text(json.dumps(project))
    client.write_text('module app\nimport {answer} from "numbers/missing"')
    run(*args, client, f"--output={app}", error="F0014: Cannot determine a module name for 'numbers/missing'.")

    project["compilerOptions"]["dependencies"]["numbers"]["path"] = str(index)
    config.write_text(json.dumps(project))
    client.write_text('module app\nimport {answer} from "numbers"\nfunction main(): void { console.log(answer()) }')
    run(*args, client, f"--output={app}")
    execute(app, lib, expected="42")
    index.write_bytes(original[:10])
    run(*args, client, f"--output={app}", error="ESE702151")

    # An explicitly mapped source overlay remains an input to the client build.
    project["compilerOptions"].pop("dependencies")
    config.write_text(json.dumps(project))
    overlay = root / "source overlay.ets"
    overlay.write_text("export function answer(): int { return 42 }")
    client.write_text(client.read_text().replace('"numbers"', '"./source overlay"'))
    depfile = root / "app.d"
    run(*args, client, f"--output={app}", f"--source-depfile={depfile}")
    assert "source\\ overlay.ets" in depfile.read_text(), depfile.read_text()


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config = root / "arktsconfig.json"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]
    paths = {"ui": [str(root / "lib")], "ui/test": [str(root / "test")]}
    dependencies = {}

    def publish_package(name, file, text):
        source = root / file
        source.parent.mkdir()
        source.write_text(text)
        library = root / (source.stem + ".abc")
        index = library.with_suffix(".etsd")
        project = {"extends": str(base_config), "files": [file], "compilerOptions": {
            "baseUrl": str(source.parent), "package": name, "paths": paths, "dependencies": dependencies}}
        config.write_text(json.dumps(project))
        run(*args, "--simultaneous", f"--declaration-output={index}", f"--output={library}")
        source.unlink()
        dependencies[name] = {"path": str(index)}
        return library

    lib = publish_package("ui", "lib/types.ets", """export function answer(): int { return 42 }
export native function external(): int
""")
    wrapper = publish_package("ui/test", "test/suite.ets",
                              'import {answer, external} from "../lib/types"\nexport {answer, external}')
    entry, app = root / "entry.ets", root / "entry.abc"
    entry.write_text("""module app
import {answer, external} from "ui/test/suite"
export function invoke(): int { return external() }
function main(): void { console.log(answer()) }
""")
    config.write_text(json.dumps({"extends": str(base_config), "compilerOptions": {
        "baseUrl": ".", "paths": paths, "dependencies": dependencies}}))
    run(*args, entry, f"--output={app}")
    execute(app, lib, wrapper, expected="42")
    run(runtime.with_name("ark_disasm"), app, app.with_suffix(".pa"))
    lines = app.with_suffix(".pa").read_text().splitlines()
    assert any("ui.types.external(" in line and "native" in line for line in lines)


# Rebuild the model, the public API and the client independently. A new
# subtype edge changes assignability, but must preserve every old entry.
with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config = root / "arktsconfig.json"
    paths = {name: [str(root / name)] for name in ("model", "api")}
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]

    def project(libraries):
        return {"extends": str(base_config), "compilerOptions": {
            "baseUrl": ".", "paths": paths,
            "dependencies": {name: {"path": str(path.with_suffix(".etsd"))}
                             for name, path in libraries.items()}}}

    def publish_version(name, version, text, **libraries):
        src = root / name / "types.ets"
        src.parent.mkdir(exist_ok=True)
        src.write_text(text)
        abc = root / f"{name}{version}.abc"
        settings = project(libraries)
        settings["compilerOptions"].update(package=name, baseUrl=str(src.parent))
        settings["files"] = [str(src)]
        config.write_text(json.dumps(settings))
        run(*args, "--simultaneous", f"--output={abc}", f"--declaration-output={abc.with_suffix('.etsd')}")
        src.unlink()
        return abc

    api_source = """\
import {A, I, Tag} from "model/types"
export type Choice = A | I
export class Box { field: Choice = new A() }
export class Hook { apply(x: Choice): int { return 100 } }
export function dispatch(h: Hook): int { return h.apply(new A()) }
export function echo(x: Choice): Choice { return x }
export function first(x: FixedArray<I | A>): Choice { return x[0] }
export function bounded<T extends Choice>(x: T): T { return x }
export function erased(x: A | Tag<Object>): int { return 42 }
"""
    client = root / "app.ets"
    client.write_text("""\
module app
import {A, I} from "model/types"
import {Box, Hook, dispatch, echo, first, bounded, erased} from "api/types"
class Local extends Hook { override apply(x: I | A): int { return 200 } }
function main(): void {
    let a = new A()
    console.log(dispatch(new Local()), echo(a) instanceof A, first([a]) instanceof A,
                bounded<A>(a) instanceof A, new Box().field instanceof A, erased(a), a instanceof I)
}
""")

    def build_client(version, model, api):
        config.write_text(json.dumps(project({"model": model, "api": api})))
        app = root / f"app{version}.abc"
        run(*args, client, f"--output={app}")
        return app

    model_source = "export interface I {}\nexport interface Tag<T> {}\nexport final class A"
    before = publish_version("model", 1, model_source + " {}")
    old_api = publish_version("api", 1, api_source, model=before)
    old_client = build_client(1, before, old_api)
    execute(old_client, old_api, before, expected="200 true true true true 42 false")

    after = publish_version("model", 2, model_source + " implements I, Tag<string> {}")
    new_api = publish_version("api", 2, api_source, model=after)
    assert old_api.with_suffix(".etsd").read_bytes() == new_api.with_suffix(".etsd").read_bytes()
    for library in (old_api, new_api):
        execute(old_client, library, after, expected="200 true true true true 42 true")
        app = build_client(2, after, library)
        execute(app, library, after, expected="200 true true true true 42 true")


with tempfile.TemporaryDirectory(dir=work, prefix="project+[1]") as directory:
    root = Path(directory)
    config = root / "arktsconfig.json"
    args = [compiler, "--extension=ets", "--thread=0", "--arktsconfig=" + str(config)]
    base = root / "base.json"
    base.write_text(json.dumps({"extends": "./arktsconfig.json"}))
    config.write_text(json.dumps({"extends": "base.json"}))
    run(*args, error="EAC0002: The configuration files form a cycle through 'extends'.")
    for key, value in (("files", [None]), ("include", [42]), ("exclude", [""]), ("compilerOptions", False)):
        config.write_text(json.dumps({key: value}))
        run(*args, error=f"EAC0010: Invalid type for '{key}'.")

    for key, value in (("useEmptyPackage", 1), ("rootDir", False), ("dependencies", [])):
        config.write_text(json.dumps({"compilerOptions": {key: value}}))
        run(*args, error=f"EAC0010: Invalid type for '{key}'.")
    config.write_text(json.dumps({"compilerOptions": {"dependencies": {"lib": {}}}}))
    run(*args, error="EAC0004: Invalid entry in 'path' at key 'lib'.")

    # Patterns are relative to the config that declares them. Only ** crosses directories.
    for path, name in (("src/a", "direct"), ("src/deep/b", "nested"), ("lib/test/c", "excluded"),
                       ("lib/test2/d", "sibling"), ("lib/e", "top")):
        source = root / (path + ".ets")
        source.parent.mkdir(parents=True, exist_ok=True)
        source.write_text(f"module {name}\n")
    base.write_text(json.dumps({"extends": str(base_config), "include": ["src/*", "lib/**/*.ets"],
                                "exclude": ["lib/test"]}))
    config = root / "src/config.json"
    config.write_text(json.dumps({"extends": "../base.json", "compilerOptions": {"rootDir": "..", "outDir": "../out"}}))
    run(compiler, "--extension=ets", "--thread=0", "--arktsconfig=" + str(config))
    assert {file.stem for file in (root / "out").rglob("*.abc")} == {"direct", "sibling", "top"}


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config, entry = root / "arktsconfig.json", root / "entry.ets"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={root}/app.abc", entry]
    paths = {"lib": ["first", "last"], "pkg/*": ["last/*"], "longer": ["last"], "sub": ["last/sub"]}
    config.write_text(json.dumps({"extends": str(base_config), "files": ["entry.ets"],
                                  "compilerOptions": {"baseUrl": ".", "paths": paths}}))
    (root / "first").mkdir()
    (root / "last/sub").mkdir(parents=True)
    (root / "last/index.ets").write_text("module api\nexport function read(): int { return 7; }")
    (root / "last/sub/data.ets").write_text("export class Data {}")
    entry.write_text('module app\nimport {read} from "lib";\nimport {Data} from "pkg/sub/data";\n'
                     'const value = new Data();\nconsole.log(read());')
    run(*args)
    text = run(*args[:-1], root / "last/sub/data.ets")
    assert "'sub.data'" in text, text

    # Mapping a file with or without its extension must give the same
    # binary name. Equal basenames in distinct packages stay distinct.
    paths.update({"@left/contract": ["first/contract"], "@right/contract": ["last/contract.ets"]})
    config.write_text(json.dumps({"extends": str(base_config), "files": ["entry.ets"],
                                  "compilerOptions": {"baseUrl": ".", "paths": paths}}))
    for directory in ("first", "last"):
        (root / directory / "contract.ets").write_text("export class Item {}")
    entry.write_text("""module app
import {Item as Left} from "@left/contract";
import {Item as Right} from "@right/contract";
function make(x: Left): Right { return new Right(); }
""")
    run(*args)
    run(runtime.with_name("ark_disasm"), root / "app.abc", root / "app.pa")
    code = (root / "app.pa").read_text()
    assert ".record @left.contract.Item " in code and ".record @right.contract.Item " in code, code

    # A partial component cannot resolve to a file outside the mapped directory.
    (root / "firstary.ets").write_text("export class T {}")
    for name in ("library", "std/coreExtra"):
        entry.write_text(f'module app\nimport {{T}} from "{name}";')
        run(*args, error="F0016")

    entry.write_text('function main(): void {}')
    run(*args, "--ets-path=" + str(root / "first"), error="F0020")


    paths.clear()
    paths["pkg"] = ["first", "last"]
    config.write_text(json.dumps({"extends": str(base_config), "files": ["entry.ets"],
                                  "compilerOptions": {"baseUrl": ".", "paths": paths}}))
    (root / "first/index.ets").write_text("export function f(): int { return 1; }")
    (root / "last/index.ets").write_text("export function g(): int { return 2; }")
    entry.write_text('module app\nimport {f} from "./first";\nimport {g} from "./last";\nconsole.log(f() + g());')
    run(*args, error="F0018")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    entry, config = root / "entry.ets", root / "arktsconfig.json"
    app = root / "app.abc"
    config.write_text(json.dumps({"extends": str(base_config), "files": ["entry.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}", entry]
    (root / "values.ets").write_text("""module values
export function x(): int { return 1; }
export function y(): int { return 2; }
""")
    (root / "aliases.ets").write_text('module aliases\nexport {x as y, y as z} from "./values";')
    entry.write_text("""module app
import {x as y, y as z} from "./values";
import {y as first, z as second} from "./aliases";
console.log(y(), z(), first(), second());
""")
    config.write_text(json.dumps({"extends": str(base_config), "include": ["*.ets"]}))
    run(*args[:-1], "--simultaneous")
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets", "--compiler-enable-jit=false",
                 "--compiler-enable-osr=false", app, "app")
    assert output.strip() == "1 2 1 2", output

    config.write_text(json.dumps({"extends": str(base_config), "files": ["entry.ets"]}))
    left, right = root / "left.ets", root / "right.ets"
    # A nested wildcard also contributes to conflicts between functions.
    left.write_text('module left\nexport * from "./values";\nexport * from "./right";')
    right.write_text('module right\nexport * from "./generated";')
    (root / "generated.ets").write_text('module generated\nexport function x(s: string): string { return s; }')
    entry.write_text('module app\nimport {x} from "./left";\nconst result: int = x();')
    run(*args, error="ESE685267")
    right.write_text('module right\nexport * from "./values";')
    run(*args)

    left.write_text('module left\nexport * from "./right";')
    right.write_text('module right\nexport * from "./left";\nexport class Found {}')
    entry.write_text('module app\nimport {Found} from "./left";\nconst item = new Found();')
    run(*args)
    entry.write_text('module app\nimport {Missing} from "./left";')
    run(*args, error="ESE0356")
    entry.write_text('module app\nimport * from "./left";')
    run(*args, error="ESY0228")
    left.write_text('module left\nexport {Missing} from "./right";')
    right.write_text('module right\nexport {Missing} from "./left";')
    run(*args, error="ESE0361")

    left.write_text('module left\nimport {x} from "./values";')
    entry.write_text('module app\nimport {x} from "./left";')
    run(*args, error="ESE0356")
    right.write_text('module right\nexport default function one(): int { return 1; }')
    left.write_text('module left\nexport {missing} from "./right";')
    run(*args[:-1], left, error="ESE0361")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    config, entry = root / "arktsconfig.json", root / "entry.ets"
    app = root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}"]
    config.write_text(json.dumps({"extends": str(base_config), "include": ["*.ets"]}))
    entry.write_text("""module app with "./second.ets"
import {Type} from "arkruntime";
export namespace Outer {
    export namespace Empty {}
    export namespace Inner {
        export function read(): int { return count; }
        static { count += 1; }
    }
}
export function other(): int { return 99; }
console.log(Outer.Inner.read());
const cls = Type.of(new Outer.Inner.Item());
const linker = cls.getLinker();
console.log(linker.loadClass("app").isNamespace(), linker.loadClass("app.Outer.Empty").isNamespace(),
            linker.loadClass("app.Outer.Inner").isNamespace(), cls.isNamespace());
""")
    (root / "second.ets").write_text("""module app part
export namespace Outer {
    export namespace Inner {
        export class Item {}
        let count: int = 41;
    }
}
""")
    run(*args, entry)
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets", "--compiler-enable-jit=false",
                 "--compiler-enable-osr=false", app, "app")
    assert output.strip() == "42\ntrue true true false", output

    (root / "second.ets").write_text("""module values
export class Item {}
export function first(): int { return 1; }
export function second(): int { return 2; }
""")
    (root / "middle.ets").write_text('module middle\nexport * from "./second";')
    entry.write_text("""module app
import {first as task} from "values";
export {task};
export {Item as View, first, second} from "middle";
""")
    (root / "client.ets").write_text("""module client
import {View, first, second, task} from "app";
import {Item} from "values";
console.log(new View() instanceof Item, first(), second(), task());
""")
    run(*args, "--simultaneous")
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets", "--compiler-enable-jit=false",
                 "--compiler-enable-osr=false", app, "client")
    assert output.strip() == "true 1 2 1", output

    entry.write_text('module app\nimport {first} from "values";\nnamespace Empty { export {first}; }')
    run(*args, entry, error="ESE293854")

    entry.write_text("""module app
function x(): int { return 1; }
function y(): int { return 2; }
export {x as old, y as fresh};
export function size(values: int[] = [1, 2], n: int = values.length): int { return n; }
""")
    declaration = root / "app.d.ets"
    run(*args, "--generate-decl:enabled", f"--generate-decl:path={declaration}", entry)
    text = declaration.read_text()
    assert text.count("export { x as old, y as fresh };") == 1, text
    # Brackets keep their intrinsic meaning even if a consumer can see a different Array.
    assert "export function size(values?: int[], n?: int): int;" in text, text


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    app, entry = root / "app.abc", root / "app.ets"
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "files": ["app.ets", "other.ets", "contract.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}"]
    (root / "other.ets").write_text("module other\nexport interface Feature { tag?: string; }")
    (root / "contract.ets").write_text("""module contract
export interface Feature<T> { value?: T; }
export interface Left<T> extends Feature<T> {}
export interface Right<T> extends Feature<T> {}
export interface Both<T> extends Left<T>, Right<T> {}
""")
    entry.write_text("""module app
import {Feature as Unrelated} from "other";
import {Both as Contract, Feature} from "contract";
export class Row implements Contract<string> { value?: string; }
export class Label implements Unrelated { tag?: string; }
export class Direct implements Feature<string> { value?: string; tag?: int; }
function update(x: Feature<string>): void { x.value = "changed"; }
function main(): void {
    let row = new Row();
    update(row);
    console.log(row.value, new Direct().tag);
}
""")
    run(*args, "--simultaneous")
    execute(app, expected="changed undefined")
    # An unrelated interface of the same name must not change the written fields.
    declaration = root / "app.d.ets"
    run(*args, "--generate-decl:enabled", f"--generate-decl:path={declaration}", entry)
    text = declaration.read_text()
    assert text.count("public value?: (string | undefined);") == 2, text
    assert "public tag?: (int | undefined);" in text, text
    entry.write_text("module app\ninterface Duplicate { value?: string; value?: int; }")
    diagnostics = run(*args, entry, error="ESE0351")
    assert diagnostics.count("ESE0351") == 1, diagnostics

with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    app = root / "app.abc"
    entry = root / "entry.ets"
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "include": ["*.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}"]
    (root / "pair.ets").write_text("""module pair
let reads = 0;
function make(): [int, int, int] { reads++; return [reads, 0, reads]; }
const [a, hidden, b] = make();
export function show(): void { console.log(a, b, reads); }
""")
    entry.write_text('module app\nimport {show} from "pair";\nshow();')
    run(*args, "--simultaneous")
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets", "--compiler-enable-jit=false",
                 "--compiler-enable-osr=false", app, "app")
    assert output.strip() == "1 1 1", output
    entry.write_text('module app\nimport {hidden} from "pair";')
    run(*args, entry, error="ESE0355")

    (root / "pair.ets").write_text("module pair\nconst [a, b] = [1, 2];\nexport {a};")
    run(*args, root / "pair.ets", error="ESE71336")

    (root / "pair.ets").write_text("module pair\nexport const x: int = 1;\nconst y: int = 2;\nexport {y as x};")
    run(*args, root / "pair.ets", error="ESE0362")

    (root / "pair.ets").write_text("module pair\nexport function x(): int { return 1; }\nexport {x as y};")
    entry.write_text('module app\nimport * as Api from "pair";\nconst sum = Api.x() + Api.y();')
    run(*args, entry)

with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    app = root / "app.abc"
    entry = root / "entry.ets"
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "include": ["*.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}"]
    (root / "a.ets").write_text("""module lib.api with "./b.ets"
function make(): int { return used(); }
export {make as call};
export class Item {}
""")
    (root / "b.ets").write_text("module lib.api part\nfunction used(): int { return 73; }")
    (root / "direct.ets").write_text('module direct\nexport {call as answer, Item as View} from "./a";')
    (root / "local.ets").write_text("""module local
import {call as task, Item} from "lib.api";
export {task as answer, Item as View};
""")
    entry.write_text("""module app
import * as Api from "./a";
import * as Direct from "direct";
import * as Local from "local";
const item: Api.Item = new Local.View();
const view: Direct.View = item;
console.log(Api.call(), Direct.answer(), Local.answer());
""")
    run(*args, "--simultaneous")
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets", "--compiler-enable-jit=false",
                 "--compiler-enable-osr=false", app, "app")
    assert output.strip() == "73 73 73", output
    for name in ("direct", "local"):
        entry.write_text(f'module app\nimport * as Api from "{name}";\nApi.call();')
        run(*args, entry, error="ESE0087")

    # Each layer re-exports the same two modules. There are exponentially
    # many paths, but only one binding of Item and no binding of missing.
    for depth in range(24):
        exports = 'export * from "./a";' if depth == 0 else (
            f'export * from "./left{depth - 1}"; export * from "./right{depth - 1}";'
        )
        for side in ("left", "right"):
            (root / f"{side}{depth}.ets").write_text(f"module {side}{depth}\n{exports}")
    entry.write_text('module app\nimport * as Api from "./left23";\nconst item: Api.Item = new Api.Item();')
    run(*args, entry)
    entry.write_text('module app\nimport * as Api from "./left23";\nApi.missing();')
    run(*args, entry, error="ESE0087")

with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    app = root / "app.abc"
    entry = root / "entry.ets"
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "include": ["*.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}"]
    left, right, index = (root / name for name in ("left.ets", "right.ets", "index.ets"))
    # Explicit public names win independently of the order of the stars.
    # Neither a private declaration nor a default contributes the name X.
    entry.write_text("""module app
import { X } from "./index";
import * as ns from "./index";
function check(x: ns.X): string { return x.selected(); }
function main(): void { console.log(check(new X()), new ns.X().selected()); }
""")
    selected = 'class X { selected(): string { return "right"; } }'
    left.write_text('module left\nexport class X {}')
    right.write_text('module right\nexport ' + selected)
    stars = 'export * from "./left"; export * from "./right";'
    named = 'export { X } from "./right";'
    for exports in (named + stars, stars + named, 'export ' + selected + stars,
                    'import { X as Y } from "./right"; export { Y as X };' + stars,
                    'class X {} export * from "./right";',
                    'export default class X {} export * from "./right";'):
        index.write_text('module gateway\n' + exports)
        run(*args, entry)
        run(*args, "--simultaneous")
        execute(app, expected="right right")
    index.write_text('module gateway\n' + stars + 'export { X as Y } from "./right";')
    run(*args, entry, error="ESE685267")
    index.write_text('module gateway\nexport class X {}' + named)
    run(*args, entry, error="ESE0362")

    left.write_text('module left\nexport function read(): int { return 11; }')
    right.write_text('module right\nexport function read(): int { return 22; }')
    index.write_text('module gateway\n' + stars + 'export { read } from "./right";')
    entry.write_text("""module app
import { read } from "./index";
import * as ns from "./index";
console.log(read(), ns.read());
""")
    run(*args, "--simultaneous")
    execute(app, expected="22 22")
    index.write_text('module gateway\nexport { read } from "./right"; export { read } from "./right";')
    output = run(*args, entry)
    assert output.count("W0073") == 1, output

    # A cached wildcard lookup belongs to its source module. Importers
    # choose their own local names and still report their own errors.
    index.write_text('module gateway\nexport * from "./left";')
    (root / "other.ets").write_text('module other\nexport * from "./right";')
    client = root / "client.ets"
    client.write_text('module client\nimport { read as first } from "./index";\n'
                      'export function call(): int { return first(); }')
    entry.write_text("""module app
import { call } from "./client";
import { read as second } from "./index";
import { read as third } from "./other";
console.log(call(), second(), third());
""")
    run(*args, "--simultaneous")
    execute(app, expected="11 11 22")
    client.write_text('module client\nimport { missing } from "./index";')
    entry.write_text('module app\nimport { missing } from "./index";')
    output = run(*args, "--simultaneous", error="ESE0356")
    assert output.count("ESE0356") == 2 and "[client.ets:2:" in output and "[entry.ets:2:" in output, output

with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    app = root / "app.abc"
    entry = root / "entry.ets"
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "include": ["*.ets"]}))
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={app}"]

    (root / "source.ets").write_text("""module source
export default class Item { value: int = 9; }
export function read(): int { return 7; }
""")
    (root / "first.ets").write_text('module first\nimport {default as First} from "./source";\nexport First')
    (root / "second.ets").write_text('module second\nimport type {First as Second} from "./first";\nexport Second')
    (root / "api.ets").write_text('module api\nexport * as Library from "./source";')
    entry.write_text("""module app
import * as C from "./second";
import * as Api from "./api";
console.log(new C.Second().value, Api.Library.read());
""")
    # Compiling just the consumer can visit an export before its local import is bound.
    run(*args, entry)
    run(*args, "--simultaneous")
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets", "--compiler-enable-jit=false",
                 "--compiler-enable-osr=false", app, "app")
    assert output.strip() == "9 7", output
    entry.write_text('module app\nimport * as Api from "./api";\nApi.read();')
    run(*args, entry, error="ESE0087")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "app.ets"
    lib, app = root / "library.abc", root / "app.abc"
    source.write_text("""module library
export class Pick<T> {
    value: T;
    constructor make(x: int, v: T) { this.value = v; }
    constructor other(x: Object, v: T) { this.value = v; }
    constructor make(x: string, v: T) { throw new Error("unreachable"); }
}
""")
    entry.write_text("""module app
import { Pick } from "library";
function main(): void {
    console.log(new Pick<string>("a", "text").value, new Pick<int>("b", 7).value);
}
""")
    args = [compiler, "--extension=ets", "--thread=0"]
    index = lib.with_suffix(".etsd")
    run(*args, f"--arktsconfig={base_config}", f"--declaration-output={index}", source, f"--output={lib}")
    config = root / "arktsconfig.json"
    for binary in (False, True):
        # Both forms must keep the middle constructor ahead of the second make overload.
        options = {"dependencies": {"library": {"path": str(index)}}} if binary else {}
        sources = ["app.ets"] if binary else ["app.ets", "library.ets"]
        config.write_text(json.dumps({"extends": str(base_config), "compilerOptions": options, "files": sources}))
        run(*args, f"--arktsconfig={config}", entry, f"--output={app}")
        execute(app, lib, expected="text 7")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "app.ets"
    lib, app = root / "library.abc", root / "app.abc"
    # A field implementing a property is declared once. The generated getter and
    # setter still need to dispatch through that interface in a separate caller.
    source.write_text("""module library
export interface Counter { count: int; }
export class Own implements Counter { count: int = 1; }
export class Base { protected count: int = 2; }
export class Inherited extends Base implements Counter {}
""")
    entry.write_text("""module app
import { Counter, Own, Inherited } from "library";
function bump(value: Counter): void { value.count += 10; }
function main(): void {
    const own = new Own();
    const inherited = new Inherited();
    bump(own);
    bump(inherited);
    console.log(own.count, inherited.count);
}
""")
    args = [compiler, "--extension=ets", "--thread=0"]
    index = lib.with_suffix(".etsd")
    run(*args, f"--arktsconfig={base_config}", f"--declaration-output={index}", source, f"--output={lib}")
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "files": ["app.ets"],
                                  "compilerOptions": {"dependencies": {"library": {"path": str(index)}}}}))
    run(*args, f"--arktsconfig={config}", entry, f"--output={app}")
    execute(app, lib, expected="11 12")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "app.ets"
    lib, app = root / "library.abc", root / "app.abc"
    source.write_text("""module library
export class Pair {
    static value: int = 1;
    value: string = "ok";
    count: int = 1;
}
""")
    args = [compiler, "--extension=ets", "--thread=0"]
    index = lib.with_suffix(".etsd")
    run(*args, f"--arktsconfig={base_config}", f"--declaration-output={index}", source, f"--output={lib}")
    config = root / "arktsconfig.json"
    config.write_text(json.dumps({"extends": str(base_config), "files": ["app.ets"],
                                  "compilerOptions": {"dependencies": {"library": {"path": str(index)}}}}))
    cases = [("Pair.value", "1", ["i32"]),
             ("new Pair().value", "ok", ["std.core.String"]),
             ("Pair.value, new Pair().value", "1 ok", ["i32", "std.core.String"])]
    for expression, expected, types in cases:
        entry.write_text(f'module app\nimport {{ Pair }} from "library";\nconsole.log({expression});')
        run(*args, f"--arktsconfig={config}", entry, f"--output={app}")
        execute(app, lib, expected=expected)
        listing = app.with_suffix(".pa")
        run(runtime.with_name("ark_disasm"), app, listing)
        fields = [line for line in listing.read_text().splitlines() if " value <" in line]
        assert sorted(line.split()[0] for line in fields) == types, fields

    # The compiled interface must preserve the public field.
    entry.write_text('module app\nimport { Pair } from "library";\n'
                     'class Child extends Pair { override count: int = 2; }')
    run(*args, f"--arktsconfig={config}", entry, f"--output={app}",
        error="ESE1357366: Cannot redeclare public field 'count' inherited from 'Pair'.")

    # A constructor may assign the inherited slot without redeclaring it.
    entry.write_text("""module app
import { Pair } from "library";
class Child extends Pair { constructor() { super(); this.count = 2; } }
const child = new Child();
console.log(child.count);
child.count = 3;
console.log(child.count);
""")
    run(*args, f"--arktsconfig={config}", entry, f"--output={app}")
    execute(app, lib, expected="2\n3")


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "app.ets"
    lib, app = root / "library.abc", root / "app.abc"
    args = [compiler, "--extension=ets", "--thread=0"]
    source.write_text("""module library
export enum Steps { First = 20 + 20, Second, Third }
export enum Names: string { Initial = "start" }
""")
    entry.write_text("""module app
import { Steps as Values, Names } from "library";
const numbers: FixedArray<Values> = Values.values()
const labels: FixedArray<Names> = Names.values()
arktest.assertTrue(numbers[2] === Values.Third)
arktest.assertTrue(labels[0] === Names.Initial)
console.log(Values.Third.valueOf(), Names.Initial.valueOf());
""")
    index = lib.with_suffix(".etsd")
    run(*args, f"--arktsconfig={base_config}", f"--declaration-output={index}", source, f"--output={lib}")
    config = root / "arktsconfig.json"
    for binary in (False, True):
        options = {"dependencies": {"library": {"path": str(index)}}} if binary else {}
        sources = ["app.ets"] if binary else ["app.ets", "library.ets"]
        config.write_text(json.dumps({"extends": str(base_config), "compilerOptions": options, "files": sources}))
        run(*args, f"--arktsconfig={config}", entry, f"--output={app}")
        execute(app, lib, expected="42 start")

    source.write_text("""module library
function next(): int { return 7; }
export enum Steps: int { First = next(), Second, Third = 3, Fourth }
""")
    output = run(*args, f"--arktsconfig={base_config}", source, f"--output={lib}", error="ESE545720")
    assert output.count("ESE545720") == 2, output

    for base, member, error in (("int", "1 / 0", "ESE545720"), ("byte", "100 + 50", "ESE0345")):
        source.write_text(f"module library\nexport enum Steps: {base} {{ First = {member}, Second }}")
        output = run(*args, f"--arktsconfig={base_config}", source, f"--output={lib}", error=error)
        assert output.count(error) == 1 and output.count(" error ") == 1, output

    source.write_text("module library\nexport enum Steps: byte {\n  A = 128,\n  B = 100 + 50\n}")
    output = run(*args, f"--arktsconfig={base_config}", source, f"--output={lib}", error="ESE0345")
    assert output.count("ESE0345") == 2 and "ESE0342" not in output, output
    assert "[library.ets:3:7]" in output and "[library.ets:4:7]" in output, output


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "lib.ets", root / "app.ets"
    app, lib = root / "app.abc", root / "lib.abc"
    config = root / "arktsconfig.json"
    args = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}"]
    producer = """module library
export class Item { value: int = 6 * 7; }
export function get(): Item { return new Item(); }
export function value<T extends Item>(item: T): int { return item.value; }
"""
    source.write_text(producer)
    header = root / "contract.d.ets"
    header.write_text("""module library
export class Item { value: int; }
export function get(): Item;
export function value<T extends Item>(item: T): int;
""")
    config.write_text(json.dumps({"extends": str(base_config)}))
    index = lib.with_suffix(".etsd")
    run(*args, source, f"--declaration-output={index}", f"--output={lib}")

    # The same bound and return type must work whether the body is available or not.
    for imports, calls in (("get, value", "value(get()), get().value"),
                           ("value, get", "get().value, value(get())")):
        for path in ("./lib", "./contract", "library"):
            project = {"extends": str(base_config), "files": ["app.ets"]}
            if path == "library":
                project["compilerOptions"] = {"dependencies": {"library": {"path": str(index)}}}
            config.write_text(json.dumps(project))
            entry.write_text(f'module app\nimport {{ {imports} }} from "{path}";\n'
                             f'function main(): void {{ console.log({calls}); }}')
            run(*args, entry, f"--output={app}")
            execute(app, lib, expected="42 42")

    # A declaration can be parsed before its implementation. Both edges
    # must resolve to one Item even when one is a namespace re-export.
    published = root / "published.d.ets"
    run(*args, source, "--generate-decl:enabled", f"--generate-decl:path={published}", f"--output={lib}")
    facade = root / "facade.ets"
    facade.write_text('module facade\nexport * as API from "./published"\n')
    config.write_text(json.dumps({"extends": str(base_config), "files": ["app.ets"]}))
    run(*args, facade, f"--output={root / 'facade.abc'}")
    for first, second in (("./published", "./lib"), ("./lib", "./published")):
        entry.write_text(f'''module app
import {{ get }} from "{first}"
import {{ Item, value }} from "{second}"
import {{ API }} from "./facade"
function main(): void {{
    let item: Item = API.get()
    console.log(value(item), API.value(get()))
}}
''')
        run(*args, entry, "--ast-verifier:phases=each", f"--output={app}")
        execute(app, lib, root / "facade.abc", expected="42 42")

    # The handwritten contract permits receiving an Item, but does not publish a constructor.
    config.write_text(json.dumps({"extends": str(base_config), "files": ["app.ets"]}))
    for statement, error in (("function f(): Item { return new Item() }", "ESE0204"),
                             ("function f(): Item { return {value: 42} }", "ESE0291"),
                             ("class Child extends Item {}", "ESE0192")):
        entry.write_text('module app\nimport {Item} from "./contract"\n' + statement)
        run(*args, entry, f"--output={app}", error=error)
    header.write_text("module library\nexport class Item { constructor(); value: int; }")
    entry.write_text('module app\nimport {Item} from "./contract"\n'
                     'function main(): void { console.log(new Item().value) }')
    run(*args, entry, f"--output={app}")
    execute(app, lib, expected="42")

    entry.write_text('module app\nimport {get} from "./lib";\nfunction main() {console.log(get().value);}')
    # An ordinary name error in an unused body becomes required when that module is an input.
    broken = producer + "function unused(): void { missing(); }"
    source.write_text(broken)
    run(*args, entry, f"--output={app}")
    out = root / "out"
    out.mkdir()
    incremental = [*args, "--simultaneous", "--incremental", f"--output={out}"]
    run(*incremental)
    for files in (["lib.ets", "app.ets"], ["app.ets", "lib.ets"]):
        config.write_text(json.dumps({"extends": str(base_config), "files": files}))
        output = run(*incremental, error="ESE0143")
        assert output.count("ESE0143") == 1 and "missing" in output, output
        source.write_text(producer)
        run(*incremental)
        execute(out / "app.abc", out / "library.abc", expected="42")
        source.write_text(broken)


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    source, entry = root / "library.ets", root / "app.ets"
    lib, app = root / "library.abc", root / "app.abc"
    plain, index = root / "library.d.ets", root / "library.etsd"
    config = root / "arktsconfig.json"
    args = [compiler, "--extension=ets", "--thread=0", "--opt-level=0"]
    producer = [*args, f"--arktsconfig={base_config}", source, "--generate-decl:enabled",
                f"--generate-decl:path={plain}"]

    def publish_api():
        return publish(*producer, output=lib, index=index)

    def consumers():
        for files, dependency in (([source.name], {}), ([plain.name], {}), ([], {"path": str(contract)}),
                                  ([], {"path": str(index)})):
            options = {"dependencies": {"library": dependency}} if dependency else {}
            config.write_text(json.dumps({"extends": str(base_config), "compilerOptions": options,
                                          "files": [entry.name, *files]}))
            yield [*args, f"--arktsconfig={config}", entry, f"--output={app}"]

    source.write_text("""module library
class Internal { value: int = 42 }
export { Internal as Public }
export type Value = Internal
export function make(): Value { return new Internal() }
""")
    entry.write_text("""module app
import { Public, make } from "library"
function main(): void { let x: Public = make(); console.log(x.value) }
""")
    contract = publish_api()
    for consumer in consumers():
        run(*consumer)
        execute(app, lib, expected="42")

    # An unreferenced exported declaration must also be valid when imported as source.
    config.write_text(json.dumps({"extends": str(base_config), "compilerOptions": {},
                                  "files": [entry.name, source.name]}))
    entry.write_text('module app\nimport { run } from "library"\nfunction main(): void { run() }\n')
    consumer = [*args, f"--arktsconfig={config}", entry, f"--output={app}"]
    for hidden in (
        "class H {}\nexport type Alias = H",
        "class H {}\nexport type Alias = H\nexport function make(): Alias { return new H() }",
        "class H {}\nexport type Alias = [int, ((arg: H) => int) | undefined]",
        "class H {}\nexport type Alias = Object | H",
        "class H {}\nexport class C { constructor(arg: H) {} }",
        "class H {}\nexport default new H()",
        "class H {}\nexport default new Map<H, H>()",
        "@interface H {}\nexport class C { constructor(@H x: int) {} }",
        "@interface H {}\nexport function f(@H x: int): void {}",
        '@Retention("SOURCE") @interface H {}\nexport class C<@H T> {}',
        '@Retention("SOURCE") @interface H {}\nexport function f(x: @H string): void {}',
        "class H {}\nexport class C { protected f(): H { return new H() } }",
        "class H {}\nexport class C<T = H> {}",
        "class H {}\nexport class C { f(x: int): void {} f(x: H): void {} }",
        "class H {}\nfunction make(): H { return new H() }\nexport { make as create }",
        "interface H {}\nexport class C implements H {}",
        "interface H {}\nexport interface C extends H {}",
        "namespace H { export class Item {} }\nexport type Alias = H.Item",
        "export namespace N { class H {} export function f(): H { return new H() } }",
        "export class C {}\ntype H = C\nexport function f(x: H):void {}",
    ):
        source.write_text("module library\nexport function run(): void {}\n" + hidden + "\n")
        for cmd in ([*producer, f"--output={lib}", f"--declaration-output={index}"], consumer):
            output = run(*cmd, error="ESE1236581")
            assert output.count(" error ") == 1 and "type 'H'" in output and "library.ets:" in output, output

    for declaration in ("class C { value = 42 }", "class C { f() { return 42 } }",
                        "function C() { return 42 }", "let C = 42"):
        source.write_text(f"module library\nexport function run(): void {{}}\n{declaration}\nexport {{ C as Public }}")
        for cmd in ([*producer, f"--output={lib}", f"--declaration-output={index}"], consumer):
            output = run(*cmd, error="ESE71336")
            assert output.count(" error ") == 1, output

    source.write_text("""module library
class Local {}
namespace Private { export function make() { return new Local() } }
export class Public {
    private constructor(arg: Local) {}
    private detail(): Local { return new Local() }
    static run(): void { let local: Local = new Local() }
}
export type Recursive = Array<Recursive>
""")
    contract = publish_api()

    source.write_text("""module library
import { annotation } from "arkruntime"
@annotation.AccessRestriction(["library"])
@Retention("SOURCE")
export @interface LibraryOnly {}
@LibraryOnly
export let hiddenIndex: int = 0
export abstract class Base<T> {
    @LibraryOnly
    protected constructor() {}
    @LibraryOnly
    public f(x: T): T { return x }
}
export class Allowed extends Base<int> {}
""")
    contract = publish_api()
    for consumer in consumers():
        # The imported name is a use. The alias declares a spelling. A dotted
        # selector does not read that binding, but a computed index does.
        entry.write_text("""module app
import { hiddenIndex as index } from "library"
class Holder { index: int = 1 }
function use(values: int[], h: Holder): int {
    return values[index] + h.index
}
""")
        output = run(*consumer, "--exit-after-phase=CheckerPhase", error="ESE154780")
        assert output.count(" error ") == 2 and output.count("'hiddenIndex' is restricted by 'LibraryOnly'") == 2, output
        assert ":2:10]" in output and ":5:19]" in output, output
        imports = 'module app\nimport { Base, Allowed } from "library"\n'
        for usage, member in (
            ("class Child extends Base<int> {}", "constructor"),
            ("class Child extends Base<int> { constructor() { super() } }", "constructor"),
            ("function use(x: Base<int>): int { return x.f(1) }", "f"),
            ("function use(x: Allowed): int { return x.f(1) }", "f"),
        ):
            entry.write_text(imports + usage + "\n")
            output = run(*consumer, "--exit-after-phase=CheckerPhase", error="ESE154780")
            assert output.count(" error ") == 1 and f"'{member}' is restricted by 'LibraryOnly'" in output, output
        entry.write_text(imports + """function main(): void {
    let value: Base<int> = new Allowed()
    console.log(value instanceof Allowed)
}
""")
        run(*consumer)
        execute(app, lib, expected="true")

    for usage, annotation in (
        ("class Child extends reflect.Method {}", "BytecodeAPI"),
        ("class Child extends reflect.Field { constructor() { super() } }", "BytecodeAPI"),
        ("class Child extends BaseWeakRef<Object> { constructor() { super(new Object()) } }", "InternalAPI"),
    ):
        entry.write_text('module app\nimport { reflect } from "arkruntime"\n' + usage + "\n")
        output = run(*args, f"--arktsconfig={base_config}", entry, f"--output={app}",
                     "--exit-after-phase=CheckerPhase", error="ESE154780")
        assert output.count(" error ") == 1 and f"'constructor' is restricted by '{annotation}'" in output, output
