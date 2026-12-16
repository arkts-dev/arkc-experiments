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

"""Adapt warning provenance in the ArkUI3 0.4.13 bootstrap memo plugin."""

import hashlib
from pathlib import Path
import subprocess


_BUNDLES = (
    'node_modules/@koalaui/memo-plugin-ng/lib/entry.js',
    'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/memo-plugin-ng/lib/entry.js',
)
_ORIGINAL_SHA256 = '2d71b1ac7d2beaa1e4b12e1545e1704d72449bc4cda53eaa988bb195c74309f1'
_ADAPTED_SHA256 = '250cca96f0ff9e90be08ac96d9b2d3bacc7df0dc6c186f930fb19e7ed82c3cce'


def adapt_memo_diagnostics(sdk: Path) -> list[str]:
    """Patch both bundle copies in the extracted bootstrap SDK; return their relative paths."""
    sdk = sdk.resolve()
    patch = Path(__file__).resolve().parent / 'patches' / 'arkui3-0.4.13-memo-diagnostics.patch'
    pending = []
    for relative in _BUNDLES:
        bundle = sdk / relative
        if not bundle.is_file() or bundle.resolve() != bundle:
            raise RuntimeError(f'Missing or redirected pinned SDK memo bundle: {bundle}')
        actual = hashlib.sha256(bundle.read_bytes()).hexdigest()
        if actual == _ADAPTED_SHA256:
            continue
        if actual != _ORIGINAL_SHA256:
            raise RuntimeError(f'Unexpected pinned SDK memo bundle SHA256: {bundle}: {actual}')
        adapted = subprocess.run(
            ['patch', '--batch', '--forward', '--fuzz=0', '--silent', '--reject-file=-',
             '--output=-', str(bundle), str(patch)], check=True, stdout=subprocess.PIPE).stdout
        if hashlib.sha256(adapted).hexdigest() != _ADAPTED_SHA256:
            raise RuntimeError(f'Unexpected pinned SDK memo patch result: {bundle}')
        pending.append((bundle, adapted))

    # Verify both copies before changing either one.
    for bundle, adapted in pending:
        bundle.write_bytes(adapted)
    return list(_BUNDLES)
