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

"""Check published AST tag numbers and their mapping to internal nodes."""
import argparse
import json
import pathlib
import re
import subprocess
import sys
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
    root = args.source.resolve()
    rename = json.loads((args.source / "public/compat_names.json").read_text())
    registry = json.loads((root / "public/abi_ast_node_tags.json").read_text())
    published = registry["tags"]
    removed = set(registry["retired"])
    golden = [{"cpp": rename.get(tag, tag), "c": "AST_NODE_TYPE_" + tag, "value": value}
              for tag, value in published]
    internal = [row for row, (tag, _) in zip(golden, published) if tag not in removed]
    mapping = (root / "ir/astNodeMapping.h").read_text()
    canonical = "AST_NODE_MAPPING_IMPL" if "#define AST_NODE_MAPPING_IMPL(" in mapping else "AST_NODE_MAPPING"
    sys.path.insert(0, str(root / "public/headers_parser"))
    from parse_define import parse_define_macros  # pylint: disable=import-outside-toplevel

    start = mapping.index("#define " + canonical + "(")
    end, table = parse_define_macros(mapping, start)
    _, patterns = parse_define_macros(mapping, mapping.index("#define AST_NODE_REINTERPRET_MAPPING("))
    tags = [row[0] for row in table["values"]]
    tags += [tag for row in patterns["values"] for tag in row[:2]]
    assert tags == [row["cpp"] for row in internal], "Internal AST tag roster changed"
    retired = set(re.findall(r"(?m)^\s*RETIRED\(\s*(\w+),", mapping[start:end]))
    active = [row for row in internal if row["cpp"] not in retired]

    cpp = enum_definition((root / "ir/astNode.h").read_text(), "enum class AstNodeType")
    public = enum_definition(args.generated_enums.read_text(), "enum Es2pandaAstNodeType")
    names = re.findall(r"(?m)^\s*(AST_NODE_TYPE_\w+)\b", public)
    assert names == [row["c"] for row in golden], "Generated C API AST tag roster changed"
    # A removed node keeps its C tag. Live nodes on either side of the gap
    # must round-trip through the generated conversions, independent of order.
    impl = args.generated_enums.with_name("es2panda_lib_impl.inc").read_text()
    pairs = {(row["cpp"], row["c"]) for row in internal}
    to_public = re.findall(r"case ir::AstNodeType::(\w+):\s+return Es2pandaAstNodeType::(\w+);", impl)
    to_internal = re.findall(r"case Es2pandaAstNodeType::(\w+):\s+return ir::AstNodeType::(\w+);", impl)
    assert set(to_public) == pairs
    assert {(node, tag) for tag, node in to_internal} == pairs
    code = ['#include <cstdint>', '#include "ir/astNodeMapping.h"', cpp, public]
    for row in golden:
        code.append(f'static_assert({row["c"]} == {row["value"]}, "Published AST tag changed: {row["c"]}");')
    for index, row in enumerate(internal):
        code.append(f'static_assert(static_cast<unsigned>(AstNodeType::{row["cpp"]}) == {index});')
    macro = "ACTIVE_AST_NODE_MAPPING" if "#define ACTIVE_AST_NODE_MAPPING(" in mapping else "AST_NODE_MAPPING"
    code += [
        '#define TAG_VALUE(tag, node) AstNodeType::tag,',
        '#define PATTERN_VALUES(tag1, tag2, base, pattern) AstNodeType::tag1, AstNodeType::tag2,',
        'constexpr AstNodeType activeTags[] = {',
        macro + '(TAG_VALUE)',
        'AST_NODE_REINTERPRET_MAPPING(PATTERN_VALUES)',
        '};',
        '#undef TAG_VALUE',
        '#undef PATTERN_VALUES',
        f'static_assert(sizeof(activeTags) / sizeof(activeTags[0]) == {len(active)});',
    ]
    for index, row in enumerate(active):
        code.append(f'static_assert(activeTags[{index}] == AstNodeType::{row["cpp"]});')
    args.work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ast-tag-abi-", dir=args.work) as directory:
        source = pathlib.Path(directory) / "tags.cpp"
        source.write_text("\n".join(code) + "\n")
        result = subprocess.run(
            [args.compiler, "-std=c++17", "-fsyntax-only", "-I" + str(root), str(source)],
            capture_output=True, text=True, check=False,
        )
        assert result.returncode == 0, result.stdout + result.stderr
    print(f"AST tag ABI passed ({len(golden)} published tags, {len(active)} active classes).")


if __name__ == "__main__":
    main()
