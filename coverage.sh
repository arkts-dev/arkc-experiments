#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if (( $# == 0 )); then set -- plan; fi
exec "$ROOT/.venv/bin/python" "$ROOT/coverage.py" "$@"
