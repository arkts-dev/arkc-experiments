#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
export ARKC_BUILD="${ARKC_BUILD:-$ROOT/build/default}"
export PATH="$ROOT/.venv/bin:$PATH"
python3 "$ROOT/runtime/tests/arkui3/build-arkui3-sdk.py"
exec python3 "$ROOT/runtime/tests/arkui3/build-arkui3-apps.py" "$@"
