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


"""Compile a module through its members, its project and its declaration file."""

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


def execute(entry, *libraries):
    args = ["--panda-files=" + str(lib) for lib in libraries]
    output = run(runtime, "--boot-panda-files=" + str(stdlib), "--load-runtimes=ets",
                 "--compiler-enable-jit=false", "--compiler-enable-osr=false", *args, entry, "app")
    assert output.strip() == "ready\n25 13", output


with tempfile.TemporaryDirectory(dir=work) as directory:
    root = Path(directory)
    first, second = root / "ui/view.ets", root / "api/view.ets"
    entry = root / "entry.ets"
    first.parent.mkdir()
    second.parent.mkdir()
    first.write_text("""module my.component
function hidden(): int { return 12; }
export function render(): int { return hidden() + second(); }
console.log("ready");
""")
    second.write_text("""module my.component
const one = 2 - 1;
function second(): int { return hidden() + one; }
export function greet(): int { return second(); }
""")
    entry.write_text("""module app
import {render} from "my.component";
import {greet} from "./api/view";
function main(): void { console.log(render(), greet()); }
""")
    config = root / "arktsconfig.json"
    members = ["ui/view.ets", "api/view.ets"]
    options = {"baseUrl": ".", "modules": {"my.component": members}}
    project = {"extends": str(base_config), "compilerOptions": options}
    config.write_text(json.dumps(project))
    args = [compiler, "--extension=ets", "--thread=0", "--arktsconfig=" + str(config)]
    lib = root / "lib.abc"
    app = root / "app.abc"
    run(*args, entry, "--output=" + str(app))
    declaration = root / "contract.d.ets"
    for source in [first, second]:
        run(*args, source, "--output=" + str(lib), "--generate-decl:enabled",
            "--generate-decl:path=" + str(declaration))
        assert "module my.component\n" in declaration.read_text()
        execute(app, lib)

    project["files"] = ["entry.ets", *reversed(members)]
    options["outDir"] = "output"
    config.write_text(json.dumps(project))
    run(*args)
    out = root / "output"
    assert sorted(out.rglob("*.abc")) == [out / "entry.abc", out / "ui/view.abc"]
    execute(out / "entry.abc", out / "ui/view.abc")
    run(*args, "--simultaneous", "--output=" + str(app))
    execute(app)
    del options["outDir"]
    del project["files"]
    config.write_text(json.dumps(project))

    args.append("--output=" + str(root / "probe.abc"))
    extra = root / "extra.ets"
    extra.write_text("module empty")
    run(*args, extra)
    extra.write_text("module empty export class Example {}")
    run(*args, extra, error="Unexpected token")
    extra.write_text("module my.component")
    run(*args, extra, error="ESY1024116")
    extra.write_text("module my; class component {}")
    run(*args, extra, error="ESE0369")
    members.append("api/../ui/view.ets")
    config.write_text(json.dumps(project))
    run(*args, first, error="EAC1024115")
    members.pop()
    config.write_text(json.dumps(project))

    body = second.read_text()
    second.write_text(body + "function hidden(): int { return 7; }")
    run(*args, first, error="ESE0130")
    for statement in ["console.log(1);", "let n = 1;", "const n = hidden();", "static { console.log(2); }"]:
        second.write_text(body + statement)
        run(*args, first, error="ESY1024114")
    second.write_text(body.replace("my.component", "other"))
    run(*args, first, error="ESY1024113")
    second.write_text(body.replace("module my.component", ""))
    run(*args, first, error="ESY1024113")
    second.write_text(body.replace("module my.component", 'module my.component; import {render} from "../ui/view";'))
    run(*args, first, error="itself")
    second.write_text(body)
    consumer = entry.read_text()
    for path in ["./ui", "./api"]:
        entry.write_text(consumer.replace("my.component", path))
        run(*args, entry, error="ESE0356")
    entry.write_text(consumer)
    helper = second.with_name("helper.ets")
    helper.write_text("module helper; export function value(): int { return 12; }")
    second.write_text(body.replace("const one", 'import {value} from "./helper"; const one'))
    first.write_text(first.read_text().replace("return 12;", "return value();"))
    run(*args, first)
    second.unlink()
    run(*args, first, error="api/view.ets")

    args.pop()
    options["modules"] = {"my.component": ["contract.d.ets"]}
    config.write_text(json.dumps(project))
    entry.write_text(entry.read_text().replace("./api/view", "./contract"))
    run(*args, entry, "--output=" + str(app))
    execute(app, lib)

    entry.write_text("function main(): void {}")
    text = run(*args, entry, "--output=" + str(app))
    assert "W1024112" in text and "'entry'" in text and "'entry.ets'" in text, text
    run(*args, entry, "--output=" + str(app), "--warnings-as-errors", error="W1024112")

    entry.write_text('// @SuppressWarnings("implicit-module-name")\nfunction main(): void {}')
    run(*args, entry, "--output=" + str(app), "--warnings-as-errors")

    project["files"] = ["entry.ets", "extra.ets"]
    options["outDir"] = "output"
    del options["modules"]
    config.write_text(json.dumps(project))
    entry.write_text("module isolated; export class Nested {}")
    for name in ["isolated", "isolated.Nested"]:
        extra.write_text(f"module {name};")
        run(*args, error="same runtime name")
