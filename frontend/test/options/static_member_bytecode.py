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

"""Check the actual emitted field, accessor and method instructions for union receivers."""
import pathlib
import re
import subprocess
import sys
import tempfile


def main():
    compiler, disassembler, source, work = map(pathlib.Path, sys.argv[1:])
    controls = {
        "readMixed": [r"ldobj\b[^\n]*UnionPlainFirst\.mixed", r"call\.virt\b[^\n]*UnionPlainSecond\.%%get-mixed"],
        "writeMixed": [r"stobj\b[^\n]*UnionPlainFirst\.mixed", r"call\.virt\b[^\n]*UnionPlainSecond\.%%set-mixed"],
        "callTotal": [r"call\.virt\.range\b[^\n]*UnionPlainFirst\.total",
                      r"call\.virt\.range\b[^\n]*UnionPlainSecond\.total"],
    }
    with tempfile.TemporaryDirectory(prefix="static-member-", dir=work) as directory:
        abc = pathlib.Path(directory) / "members.abc"
        assembly = abc.with_suffix(".pa")
        for stackless in ("false", "true"):
            subprocess.run([compiler, "--extension=ets", "--opt-level=0", f"--stackless-coros={stackless}",
                            f"--output={abc}", source], check=True, timeout=60)
            subprocess.run([disassembler, abc, assembly], check=True, timeout=60)
            text = assembly.read_text(encoding="utf-8")
            assert not re.search(r"^\s+(?:any\.|ets\.(?:ldobj|stobj|call)\.name)", text, re.MULTILINE)
            for method, expected in controls.items():
                body = re.search(rf"^\.function [^\n]*\.{method}\([^\n]*\{{\n(.*?)^\}}", text, re.M | re.S)
                assert body, f"Missing method {method} (stackless={stackless})"
                for pattern in expected:
                    assert re.search(pattern, body[1]), f"{method}: missing {pattern} (stackless={stackless})"
    print("Static field, accessor and method emission passed in both coroutine modes.")


if __name__ == "__main__":
    main()
