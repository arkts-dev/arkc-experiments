#!/usr/bin/env python3
# -*- coding: utf-8 -*-

# Copyright (c) 2025 Huawei Device Co., Ltd.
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

"""Compare frontend library source paths in CMake and GN."""
from pathlib import Path
import re
import sys


def sources(root, file, declaration):
    match = re.search(declaration, file.read_text(encoding="utf-8"), flags=re.DOTALL)
    if not match:
        raise ValueError(f"Missing source list in {file}")
    entries = re.sub(r"#[^\n]*", "", match.group(1))
    paths = re.findall(r'[\w./-]+\.cpp\b', entries)
    if not paths:
        raise ValueError(f"Empty source list in {file}")
    return {(file.parent / path).resolve().relative_to(root) for path in paths}


def compare(root, cmake, cmake_list, gn_list):
    cmake_paths = sources(root, root / cmake, rf"set\(\s*{cmake_list}\s+(.*?)\)")
    gn_paths = sources(root, root / "BUILD.gn", rf"\b{gn_list}\s*=\s*\[(.*?)\]")
    for missing in sorted(cmake_paths - gn_paths):
        print(f"Missing from {gn_list} in BUILD.gn: {missing}")
    for missing in sorted(gn_paths - cmake_paths):
        print(f"Missing from {cmake_list} in {cmake}: {missing}")
    return cmake_paths == gn_paths


if __name__ == "__main__":
    root = Path(sys.argv[1]).resolve()
    core = compare(root, "CMakeLists.txt", "ES2PANDA_LIB_SRC", "libes2panda_sources")
    public = compare(root, "public/CMakeLists.txt", "ES2PANDA_PUBLIC_SOURCES", "libes2panda_public_sources")
    sys.exit(0 if core and public else 1)
