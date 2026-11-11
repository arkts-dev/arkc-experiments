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

"""Check the retained static ArkTS CLI and reject retired language entry points."""
import pathlib
import subprocess
import sys
import tempfile

compiler = pathlib.Path(sys.argv[1]).resolve()
work = pathlib.Path(sys.argv[2])
work.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix="language-profile-", dir=work) as directory:
    directory = pathlib.Path(directory)
    source = directory / "main.ets"
    source.write_text("function main(): void {}\n", encoding="utf-8")
    for explicit in [False, True]:
        output = directory / ("explicit.abc" if explicit else "default.abc")
        args = [str(compiler), str(source), "--output=" + str(output)]
        if explicit:
            args.append("--extension=ets")
        result = subprocess.run(args, capture_output=True, text=True, timeout=60)
        assert result.returncode == 0, result.stdout + result.stderr
        assert output.stat().st_size > 0, "Retained ArkTS compilation produced no bytecode"

    debug_output = directory / "debug.abc"
    result = subprocess.run([str(compiler), str(source), "--debug-info", "--output=" + str(debug_output)],
                            capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
    assert debug_output.stat().st_size > 0, "Normal debug-info compilation produced no bytecode"

    for extension in ["js", "ts", "as"]:
        for explicit in [False, True]:
            input_file = source if explicit else directory / ("main." + extension)
            if not explicit:
                input_file.write_text(source.read_text(encoding="utf-8"), encoding="utf-8")
            output = directory / (extension + ("-explicit" if explicit else "-inferred") + ".abc")
            args = [str(compiler), str(input_file), "--output=" + str(output)]
            if explicit:
                args.append("--extension=" + extension)
            result = subprocess.run(args, capture_output=True, text=True, timeout=60)
            assert result.returncode > 0, "Retired language accepted or crashed: " + " ".join(args)
            assert result.stdout or result.stderr, "Missing diagnostic for retired language"
            assert not output.exists(), "Retired language produced bytecode"
    for index, flag in enumerate(["--debugger-eval", "--debugger-eval:line=1",
                                  "--debugger-eval:source=source.ets", "--debugger-eval:panda-files=source.abc"]):
        output = directory / ("retired-debug-" + str(index) + ".abc")
        result = subprocess.run([str(compiler), str(source), "--output=" + str(output), flag],
                                capture_output=True, text=True, timeout=60)
        assert result.returncode > 0, "Retired debugger option accepted or crashed: " + flag
        assert "debugger-eval" in result.stdout + result.stderr, "Missing retired-option diagnostic"
        assert not output.exists(), "Retired debugger option produced bytecode"

    for index, flag in enumerate(["--eval-mode=none", "--eval-mode=direct",
                                  "--eval-mode=function", "--dump-debug-info"]):
        output = directory / ("retired-mode-" + str(index) + ".abc")
        result = subprocess.run([str(compiler), str(source), "--output=" + str(output), flag],
                                capture_output=True, text=True, timeout=60)
        assert result.returncode > 0, "Retired option accepted or crashed: " + flag
        assert flag.split("=")[0][2:] in result.stdout + result.stderr, "Missing retired-option diagnostic"
        assert not output.exists(), "Retired option produced bytecode"

print("Retained language compilation and retired-entry checks passed.")
