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

"""Check plugin-owned wire values without constraining compiler enum state."""
import argparse
import json
import pathlib
import re
import subprocess
import tempfile


def enum_definition(text, name):
    start = text.index(name)
    return text[start:text.index("\n};", start) + 3]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=pathlib.Path, required=True)
    parser.add_argument("--generated-enums", type=pathlib.Path, required=True)
    parser.add_argument("--compiler", required=True)
    parser.add_argument("--work", type=pathlib.Path, required=True)
    args = parser.parse_args()
    rename = json.loads((args.source / "public/compat_names.json").read_text())
    golden = json.loads((args.source / "public/abi_type_tags.json").read_text())
    enum_members = json.loads((args.source / "public/compat_enum_members.json").read_text())
    public_names = {source: published for published, source in rename.items()}

    def public_flag(name, flag):
        for published, _ in golden.get(name, []):
            source = enum_members.get(name, {}).get(published, rename.get(published, published))
            if source == flag:
                return published
        return public_names.get(flag, flag)

    code = ["#include <cstddef>", "#include <cstdint>"]
    legacy = json.loads((args.source / "public/abi_legacy_enums.json").read_text())
    generated = args.generated_enums.read_text()
    idl = args.generated_enums.with_name("es2panda_lib.idl").read_text()
    # Compiler enum values and retired members are deliberately unconstrained.
    # Only plugin-owned wire definitions must retain their published meanings.
    for name, definition in legacy.items():
        flags = definition.get("flags")
        if flags is None:
            values = dict(definition["values"])
            flags = list(values)
        else:
            values = {flag: (0 if index == 0 else 1 << (index - 1))
                      for index, flag in enumerate(flags)}
            for union in definition.get("flag_unions", []):
                value = 0
                for member in union["flags"]:
                    value |= values[member]
                values[union["name"]] = value
        public_name = public_names.get(name, name)
        if definition["kind"] == "flags" and len(flags) > 32:
            assert f"typedef uint64_t Es2panda{public_name};" in generated
            assert f"typedef u64 Es2panda{public_name};" in idl
            continue
        code.append(enum_definition(generated, "enum Es2panda" + public_name))
        prefix = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1_\2", public_name)
        prefix = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", prefix).upper()
        for member, number in values.items():
            symbol = f"{prefix}_{public_flag(name, member)}"
            code.append(f'static_assert({symbol} == {number}U, "C API enum {symbol} changed");')
            assert f"i32 {symbol} = {number};" in idl, f"IDL enum {symbol} changed"
    # Check the frozen ID list independently of the implementation's dense IDs.
    assert legacy["GlobalTypeId"]["values"] == golden["GlobalTypeId"]
    args.work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="type-tag-abi-", dir=args.work) as directory:
        source = pathlib.Path(directory) / "types.cpp"
        source.write_text("\n".join(code) + "\n")
        result = subprocess.run([args.compiler, "-std=c++17", "-fsyntax-only", str(source)],
                                capture_output=True, text=True, check=False)
        assert result.returncode == 0, result.stdout + result.stderr
    print(f"Published plugin type numbers passed ({len(golden['GlobalTypeId'])} IDs, "
          f"{len(legacy)} compatibility definitions).")


if __name__ == "__main__":
    main()
