#!/usr/bin/env python3

# Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

"""Install one graphics variant under its loader-visible name.

Meson names a shared library's output after its target, so the extra backend
variants (headless, rosen, android-graphics) are built as
`libGraphicsNativeModule_<variant>.so` and copied here to
`<prefix>/<variant dir>/libGraphicsNativeModule.so` — the name PandaVM loads.

Usage (from meson.add_install_script):
    install-variant.py <built library> <variant dir> <file name>
"""

import os
import shutil
import sys


def main():
    if len(sys.argv) != 4:
        sys.exit("usage: install-variant.py <library> <variant dir> <file name>")
    source, variant_dir, file_name = sys.argv[1], sys.argv[2], sys.argv[3]

    prefix = os.environ.get("MESON_INSTALL_DESTDIR_PREFIX")
    if not prefix:
        sys.exit("install-variant.py must run as a meson install script")
    destination_dir = os.path.join(prefix, variant_dir) if variant_dir else prefix
    os.makedirs(destination_dir, exist_ok=True)

    destination = os.path.join(destination_dir, file_name)
    if os.path.islink(destination) or os.path.exists(destination):
        os.remove(destination)
    shutil.copyfile(source, destination)


main()
