#!/usr/bin/env bash
# Static ArkTS profiles; see README.md.
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
BUILD=${ARKC_BUILD:-"$ROOT/build/default"}
PYTHON=${ARKC_PYTHON:-"$ROOT/.venv/bin/python"}
JOBS=${ARKC_JOBS:-24}
RUNNER="$ROOT/runtime/tests/tests-u-runner-2/main.py"
DRY_RUN=0
if [[ ${1:-} == --dry-run ]]; then DRY_RUN=1; shift; fi
COMMAND=${1:-help}
if (( $# )); then shift; fi

usage() {
  cat <<'HELP'
Usage: ./test.sh [--dry-run] COMMAND [runner-options...]

Preparation:
  setup          Create workspace-local Python environment and install runner dependencies
  build          Build the configured toolchain

Brief profiles (interpreter for runner execution):
  names          Fast AS/JS implementation-prefix audit
  astchecker     ETS syntax/type/diagnostic tests
  runtime        Complete frontend runtime regression suite
  plugin         Core, unions, functions, object-literal interpreter groups
  func           Functional algorithms only
  brief          Run the name audit and four brief profiles; collect failures

Full profile and individual checks:
  full           Build; ninja tests; diagnostics; runtime/func/common/CTS 7.0 in INT/JIT/AOT
  func-all       Complete functional suite, interpreter
  sdk            Retained SDK modules, interpreter (build etssdk first)
  common         Common tests via runner unit-tests, interpreter
  cts            CTS 7.0, interpreter
  parser         Legacy ETS parser/compiler tests
  warnings       ETS warnings tests
  srcdumper      Source round-trip checks
  checker        Compiler checker suite
  linker         Broad linker CMake group
  probes         equals and any_never assembly/runtime probes
  jit-smoke      ArrayLiteral.ets with forced JIT, isolated work directory
  aot-smoke      Prepare AOT stdlib, then ArrayLiteral.ets in AOT mode

Run setup once, build after source changes, then select a profile. Full builds automatically.
Unexpected failures return nonzero; runner known-failure lists remain visible.
ARKC_BUILD, ARKC_PYTHON and ARKC_JOBS override defaults.
Logs: BUILD/test-logs; --dry-run prints commands without running or writing.
Trailing runner options apply only to individual runner commands, not brief/full/native commands.
HELP
}

if [[ "$COMMAND" == help || "$COMMAND" == --help || "$COMMAND" == -h ]]; then
  usage; exit 0
fi
case "$COMMAND" in
  setup|build|names|astchecker|runtime|plugin|func|brief|full|func-all|sdk|common|cts|parser|warnings|srcdumper|checker|linker|probes|jit-smoke|aot-smoke) ;;
  *) usage >&2; exit 2 ;;
esac
if (( $# )); then
  case "$COMMAND" in
    setup|build|names|plugin|brief|full|linker|probes)
      echo "Trailing options are unsupported for $COMMAND" >&2; exit 2 ;;
  esac
fi
if [[ ! "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
  echo "ARKC_JOBS must be a positive integer" >&2; exit 2
fi
# Resolve overrides before changing directory for the runner.
BUILD=$(realpath -m -- "$BUILD")
# Preserve the venv executable path: resolving its symlink loses venv packages.
PYTHON=$(realpath -ms -- "$PYTHON")
if (( ! DRY_RUN )); then
  export PATH="$ROOT/.venv/bin:$PATH"
  mkdir -p "$BUILD/test-logs"
fi
COLLECT_PROFILES=${ARKC_COLLECT_PROFILES:-0}
[[ "$COLLECT_PROFILES" == 0 || "$COLLECT_PROFILES" == 1 ]] || { echo "ARKC_COLLECT_PROFILES must be 0 or 1" >&2; exit 2; }
if (( COLLECT_PROFILES )); then
  (( DRY_RUN )) || mkdir -p "$BUILD/profiles/test-checks"
  export LLVM_PROFILE_FILE="$BUILD/profiles/test-checks/%m-%p.profraw"
else
  export LLVM_PROFILE_FILE=/dev/null
fi

run_logged() {
  local label=$1; shift
  if (( DRY_RUN )); then
    printf '[%s] ' "$label"; printf '%q ' "$@"; printf '\n'
    return 0
  fi
  echo "Running $label; log: $BUILD/test-logs/$label.log"
  local profile=/dev/null
  if (( COLLECT_PROFILES )); then
    mkdir -p "$BUILD/profiles/tests/$label"
    profile="$BUILD/profiles/tests/$label/%m.profraw"
  fi
  LLVM_PROFILE_FILE="$profile" "$@" 2>&1 | tee "$BUILD/test-logs/$label.log"
  local result=${PIPESTATUS[0]}
  printf '%s\t%s\n' "$label" "$result" >> "$BUILD/test-logs/status.tsv"
  return "$result"
}

ur() {
  local label=$1 workflow=$2 suite=$3; shift 3
  if (( ! DRY_RUN )); then
    [[ -x "$PYTHON" ]] || { echo "Run ./test.sh setup first" >&2; return 2; }
    [[ -f "$BUILD/.urunner.env" ]] || { echo "Missing $BUILD/.urunner.env; configure the build first" >&2; return 2; }
  fi
  (
    if (( ! DRY_RUN )); then cd "$BUILD" || exit 2; fi
    run_logged "$label" "$PYTHON" -B "$RUNNER" "$workflow" "$suite" \
      --processes="$JOBS" --force-generate --enable-time-report --detailed-report "$@"
  )
}

profile() {
  local name=$1; shift
  case "$name" in
    build) run_logged build "$ROOT/build.sh" ;;
    names)
      local generated_args=()
      [[ ! -f "$BUILD/tools/es2panda/generated/keywords.h" ]] || generated_args=(--generated-keywords "$BUILD/tools/es2panda/generated/keywords.h")
      run_logged brief-names "$PYTHON" -B "$ROOT/frontend/test/abi/legacy_names.py" --source "$ROOT/frontend" "${generated_args[@]}" ;;
    astchecker) ur brief-astchecker es2panda-verifier astchecker --filter='ast/*/ets/*' "$@" ;;
    runtime) ur brief-runtime panda-int ets-runtime "$@" ;;
    plugin) run_logged brief-plugin ninja -C "$BUILD" -j"$JOBS" es2panda-brief-plugin-int ;;
    func) ur brief-func panda-int ets-func-tests --filter='ets_func_tests/algorithms/*' "$@" ;;
    func-all) ur func-all panda-int ets-func-tests "$@" ;;
    sdk) ur sdk panda-int ets-sdk "$@" ;;
    common) ur common panda-int unit-tests "$@" ;;
    cts) ur cts-7.0 panda-int ets-cts-7.0 --opt-level=0 "$@" ;;
    parser) ur parser es2panda-verifier parser --filter='*/ets/*' "$@" ;;
    warnings) ur warnings es2panda-verifier ets-warnings-tests "$@" ;;
    srcdumper) ur srcdumper run-srcdumper srcdumper "$@" ;;
    checker) ur checker checker compiler_checker_suite "$@" ;;
    linker) run_logged linker ninja -C "$BUILD" -j"$JOBS" ets_test_suite_linker ;;
    probes) run_logged probes ninja -C "$BUILD" -j"$JOBS" ets_tests_equals ets_tests_any_never ;;
    jit-smoke) ur jit-smoke panda-jit ets-runtime --test-file=ArrayLiteral.ets \
      --work-dir="$BUILD/urunner-jit-smoke" --ark-args=--compiler-hotness-threshold=0 "$@" ;;
    aot-smoke)
      run_logged aot-stdlib ninja -C "$BUILD" -j"$JOBS" ets-compile-stdlib-default || return $?
      ur aot-smoke panda-aot ets-runtime --test-file=ArrayLiteral.ets \
        --work-dir="$BUILD/urunner-aot-smoke" "$@" ;;
  esac
}

case "$COMMAND" in
  setup)
    run_logged setup "$ROOT/setup.sh"
    exit $? ;;
  brief)
    profile names || exit $?
    failed=0
    for name in astchecker runtime plugin func; do profile "$name" || failed=1; done
    exit "$failed" ;;
  full)
    profile build || exit $?
    failed=0
    run_logged full-ninja ninja -C "$BUILD" -j"$JOBS" -k0 tests || failed=1
    for name in astchecker parser warnings srcdumper checker; do
      profile "$name" || failed=1
    done
    aot_ready=1
    run_logged aot-stdlib ninja -C "$BUILD" -j"$JOBS" ets-compile-stdlib-default || { failed=1; aot_ready=0; }
    for workflow in panda-int panda-jit panda-aot; do
      if [[ "$workflow" == panda-aot ]] && (( ! aot_ready )); then
        echo "Skipping AOT suites: stdlib prerequisite failed" >&2; continue
      fi
      for suite in ets-runtime ets-func-tests unit-tests ets-cts-7.0; do
        extra=()
        # CTS uses standard JIT hotness; force JIT only in smaller regression suites.
        [[ "$workflow" == panda-jit && "$suite" != ets-cts-7.0 ]] && extra+=(--ark-args=--compiler-hotness-threshold=0)
        [[ "$suite" == ets-cts-7.0 ]] && extra+=(--opt-level=0)
        ur "full-$workflow-$suite" "$workflow" "$suite" "${extra[@]}" || failed=1
      done
    done
    exit "$failed" ;;
  *) profile "$COMMAND" "$@"; exit $? ;;
esac
