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
"""Find retired language prefixes without matching AST, async, JSON or fixtures."""
import argparse
import pathlib
import re

# These are ordinary compiler vocabulary or external sanitizer macros, not languages.
VOCABULARY = ("ASYNC", "ASSERT", "ASSIGN", "ASCII", "ASAN", "ASM", "ASSEMBL", "ASHR", "JSON")
# This diagnostic describes the ArkTS 'as const' expression, not AssemblyScript.
CORE_NAMES = {"AS_CONST_USAGE"}
NON_CODE = re.compile(
    r'R"(?P<delimiter>[^ ()\\\t\r\n]{0,16})\([\s\S]*?\)(?P=delimiter)"'
    r'|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|//[^\n]*|/\*[\s\S]*?\*/'
)
IDENTIFIER = re.compile(r"\b(?:AS|JS)[A-Za-z_0-9]+\b")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=pathlib.Path, required=True)
    parser.add_argument("--generated-keywords", type=pathlib.Path)
    args = parser.parse_args()
    files = sorted(p for p in args.source.rglob("*") if p.suffix in (".cpp", ".h"))
    if args.generated_keywords:
        generated = args.generated_keywords.parent
        files.extend(sorted(p for p in generated.rglob("*") if p.suffix in (".cpp", ".h")))
    failures = []
    for path in files:
        source = NON_CODE.sub(lambda match: "\n" * match.group().count("\n"), path.read_text())
        for match in IDENTIFIER.finditer(source):
            name = match.group()
            ast_name = name.startswith("AST") and (len(name) == 3 or name[3].isupper() or name[3] == "_")
            if ast_name or name.startswith(VOCABULARY) or name in CORE_NAMES:
                continue
            line = source.count("\n", 0, match.start()) + 1
            failures.append(f"{path}:{line}: retired language prefix: {name}")
    if failures:
        raise SystemExit("\n".join(failures))
    print(f"Legacy language name check passed ({len(files)} C++ source/header files).")


if __name__ == "__main__":
    main()
