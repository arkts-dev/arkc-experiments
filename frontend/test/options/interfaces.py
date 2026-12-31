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


def execute(*libraries):
    output = run(runtime, f"--boot-panda-files={stdlib}", "--load-runtimes=ets",
                 "--compiler-enable-jit=false", "--compiler-enable-osr=false",
                 *(f"--panda-files={root / lib}" for lib in libraries), root / "app.abc", "app")
    assert output.strip() == "42", output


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
