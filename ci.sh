#!/usr/bin/env bash
# Run all recorded static ArkTS and ArkUI3 checks.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
BUILD=$(realpath -m -- "${ARKC_BUILD:-$ROOT/build/cov}")
if [[ ${1:-} == --help ]]; then
  echo "Usage: ./ci.sh [--clean]"; exit 0
fi
if (( $# )); then
  [[ $# == 1 && $1 == --clean ]] || { echo "Usage: ./ci.sh [--clean]" >&2; exit 2; }
  [[ "$BUILD" == "$ROOT/build/cov" && ! -L "$BUILD" ]] || { echo "Clean is restricted to build/cov" >&2; exit 2; }
  rm -rf -- "$BUILD"
fi
[[ -x "$ROOT/.venv/bin/python" ]] || { echo "Run ./setup.sh first" >&2; exit 2; }
export ARKC_BUILD="$BUILD"
export CCACHE_DIR="${CCACHE_DIR:-$BUILD/ccache}"
export ARKC_COLLECT_PROFILES=0
export LLVM_PROFILE_FILE=/dev/null
export BUILD_JOBS="${ARKC_JOBS:-24}"
REPORT="$ROOT/build/ci"
mkdir -p "$REPORT"
"$ROOT/.venv/bin/python" "$ROOT/coverage.py" record-ci-input --ci-build "$BUILD"
: > "$REPORT/status.tsv"
failed=0
step() {
  local label=$1; shift
  echo "=== $label ==="
  local code=0
  "$@" 2>&1 | tee "$REPORT/$label.log" || code=$?
  printf '%s\t%s\n' "$label" "$code" | tee -a "$REPORT/status.tsv"
  (( code==0 )) || failed=1
  return "$code"
}
step build ./build.sh || exit 1
# full covers native tests, diagnostics, and executable suites in INT/JIT/AOT.
step full ./test.sh full || true
for group in plugin linker probes jit-smoke aot-smoke; do
  step "$group" ./test.sh "$group" || true
done
if step arkui3-sdk ./runtime/tests/arkui3/build-arkui3-sdk.py --clean; then
  step arkui3 ./runtime/tests/arkui3/build-arkui3-apps.py --clean --run-tests --native --output build/arkui3-ci || true
fi
cat "$REPORT/status.tsv"
exit "$failed"
