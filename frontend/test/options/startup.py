#!/usr/bin/env python3
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Check class initialization and explicit application entry points."""

from pathlib import Path
import re
import subprocess
import sys
import tempfile


compiler, disassembler, runtime, stdlib, config, work = map(Path, sys.argv[1:])


def run(*args, status=0):
    result = subprocess.run(args, text=True, capture_output=True, timeout=60)
    if status is None:
        assert result.returncode > 0, (args, result)
    else:
        assert result.returncode == status, (args, result)
    return result.stdout.strip(), result.stderr


with tempfile.TemporaryDirectory(dir=work) as directory:
    source = Path(directory) / "demo.ets"
    abc = source.with_suffix(".abc")
    assembly = source.with_suffix(".pa")

    def build(text, warning=None):
        source.write_text("module demo\n" + text, encoding="utf-8")
        command = [compiler, "--extension=ets", "--thread=0", f"--arktsconfig={config}", f"--output={abc}"]
        out, err = run(*command, source)
        if warning:
            assert warning in out + err, (out, err)
            run(*command[:-1], "--warnings-as-errors", f"--output={source.with_suffix('.strict.abc')}", source, status=None)

    def launch(target="demo", mode=None, args=(), status=0):
        flags = [f"--start={mode}"] if mode else []
        out, err = run(runtime, "--load-runtimes=ets", f"--boot-panda-files={stdlib}", "--compiler-enable-jit=false",
                       "--compiler-enable-osr=false", *flags, abc, target, "--", *args, status=status)
        return out

    build('console.log("init");')
    run(disassembler, abc, assembly)
    assert not re.search(r"^\.function .*demo\.main\(", assembly.read_text(), re.M)
    assert launch() == "init"
    assert launch(mode="init") == "init"
    for target in ("demo::main", "missing", "demo:", "demo::"):
        launch(target, status=None)
    launch(mode="main", status=None)

    build('console.log("init"); function main(args: FixedArray<string>): int { console.log(args[0]); return 7; }')
    for target, mode in (("demo", None), ("demo", "main"), ("demo::main", None)):
        assert launch(target, mode, ("arg",), status=7) == "init\narg"
    assert launch(mode="init") == "init"
    launch("demo::main", mode="init", status=None)
    launch(mode="other", status=None)

    build("function start(): int { return 9; }")
    assert launch() == ""
    launch("demo::start", status=9)
    build("async function main(): Promise<int> { return 8; }")
    launch(status=8)
    build('throw new Error("failed init");')
    launch(status=None)
    build('function main(): void { throw new Error("failed main"); }')
    launch(status=None)

    build('console.log(main(3)); function main(i: int): int { return i; }', "W0135")
    assert launch(status=None) == ""
    assert launch(mode="init") == "3"
    build('function main(): string { return "text"; }', "W0088")
    launch(status=None)
    build('function main(): void {} function main(xs: FixedArray<string>): void {}', "W0373")
    launch(status=None)
    build('async function main(): Promise<string> { return "text"; }', "W1097099")
    launch(status=None)
    build('function main(...args: FixedArray<string>): void { console.log(args.length); }', "W0134")
    assert launch(args=("one", "two")) == "2"
    build("export class Only {}")
    assert launch() == ""
