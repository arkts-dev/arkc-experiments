#!/usr/bin/env bash
# Run all recorded static ArkTS and ArkUI3 checks.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
BUILD=$(realpath -m -- "${ARKC_BUILD:-$ROOT/build/default}")
FRONTEND=0
CLEAN=0
for argument in "$@"; do
  case "$argument" in
    --frontend) FRONTEND=1 ;;
    --clean) CLEAN=1 ;;
    --help) echo "Usage: ./ci.sh [--frontend] [--clean]"; exit 0 ;;
    *) echo "Usage: ./ci.sh [--frontend] [--clean]" >&2; exit 2 ;;
  esac
done
if (( CLEAN )); then
  [[ "$BUILD" == "$ROOT/build/default" && ! -L "$BUILD" ]] || { echo "Clean is restricted to build/default" >&2; exit 2; }
  rm -rf -- "$BUILD"
fi
[[ -x "$ROOT/.venv/bin/python" ]] || { echo "Run ./setup.sh first" >&2; exit 2; }
export ARKC_BUILD="$BUILD"
export CCACHE_DIR="${CCACHE_DIR:-$BUILD/ccache}"
export ARKC_COLLECT_PROFILES=0
export LLVM_PROFILE_FILE=/dev/null
export BUILD_JOBS="${ARKC_JOBS:-24}"
REPORT="$ROOT/build/ci"
(( FRONTEND )) && REPORT="$ROOT/build/ci-frontend"
export PATH="$ROOT/.venv/bin:$PATH"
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
if (( FRONTEND )); then
  # Complete every native build before launching language tests or app compilation.
  step frontend-native ninja -C "$BUILD" -j"$BUILD_JOBS" -k0 es2panda_gtests \
    es2panda-api-abi-test es2panda-runtime-boundary-test es2panda-legacy-names-test \
    es2panda-language-profile-test \
    ets_test_suite_coroutines_launch_yield_stackful_default_workers_one-ets-int \
    ets_test_suite_coroutines_launch_yield_stackless_default_workers_auto-ets-int || failed=1
  if (( failed )); then cat "$REPORT/status.tsv"; exit 1; fi
  for group in astchecker parser warnings srcdumper runtime plugin func-all common; do
    step "$group" ./test.sh "$group" || failed=1
  done
  if step arkui3-sdk ./runtime/tests/arkui3/build-arkui3-sdk.py --clean; then
    step arkui3 ./runtime/tests/arkui3/build-arkui3-apps.py \
      --clean --tests --native --output build/arkui3-ci-frontend || failed=1
  fi
  step cts-interpreter ./test.sh cts || failed=1
  cat "$REPORT/status.tsv"
  exit "$failed"
fi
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
