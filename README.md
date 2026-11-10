# ArkC static ArkTS monorepo

The source roots are `runtime/` (extracted from `arkcompiler_runtime_core/static_core`) and `frontend/` (extracted from `arkcompiler_ets_frontend/ets2panda`). No original sibling checkout is required. Upstream revisions are in `SOURCE.json`.

The dynamic-runtime repository root, dynamic `es2panda`, ArkGuard, old repository history and build products are omitted. CTS 6.0, deprecated templates, JS-interop tests and unaccepted runner entry points are omitted. CTS 7.0 and the retained native/frontend/functional/common/compiler test profiles remain. ArkUI3 workload sources and tooling are under `runtime/tests/arkui3/`. Native APIs used by those apps are retained; JS interop/hybrid mode is disabled.

Four shared libpandabase headers required outside the original static_core subtree are now local under `runtime/libarkbase/compat/`; the three wrapper includes were redirected there without changing their definitions.

## Build with mandatory coverage

Host prerequisites: plain `clang-format` on PATH, Linux x86-64, Clang/LLVM 18 (including profiling runtime, llvm-profdata-18 and llvm-cov-18), CMake, Ninja, ccache, Git, Ruby, Python 3/venv/pip, and native development libraries checked by CMake. ArkUI3 additionally needs Node/npm and its graphics/runtime dependencies.

```bash
./setup.sh
./build.sh
```

`build.sh` configures a fresh `build/cov` with the same 28 CMake options as the original coverage build, after source-path substitution. `build-options.json` records those arguments with `${REPO}` placeholders for the checkout path. FastVerify, assertions, debug information, LLVM source coverage, native JIT/AOT, bytecode optimization, tests and benchmarks are enabled. The separate LLVM backend and JS interop/hybrid features remain off. Assembly is not source-instrumented.

`runtime/third_party/` is an ignored dependency cache. Its manifest pins all 17 source dependencies to the revisions used for extraction; see `DEPENDENCIES.json`. A checkout without the cache uses the bootstrap to fetch and patch these dependencies. Node is no longer downloaded by default by the runtime bootstrap.

## CI acceptance

```bash
./setup.sh
./ci.sh --clean
```

This builds with LLVM coverage instrumentation, runs the full retained test matrix and additional plugin/linker/probe checks, then builds and executes the retained ArkUI3 workload. CI discards profile data; collection is a separate, explicit run. Exit status is nonzero if any required step fails. Results and exit codes are under `build/ci/`. The `--clean` option removes only this repository’s `build/cov` before the run; dependency and SDK caches remain reusable. `./ci.sh` also supports incremental verification. Coverage export is separate from CI. Setup uses the host command `clang-format`, with no version-specific formatter installation or alias. It also installs checksum-pinned LCOV 1.16 tools into `.venv/bin` for the runtime coverage-listener integration test.

## Test commands

```bash
./test.sh astchecker        # ETS diagnostics
./test.sh runtime           # compile, verify, interpreter execution
./test.sh plugin            # selected ets_test_suite CMake groups
./test.sh func              # functional algorithms
./test.sh brief             # all four, retain nonzero failure status
./test.sh full              # build + ninja tests + accepted runner matrix
```

Additional individual commands: `parser`, `recheck`, `warnings`, `srcdumper`, `checker`, `func-all`, `common`, `cts`, `probes`, `linker`, `jit-smoke`, and `aot-smoke`. `common` means the runner `unit-tests` suite (ets-common-tests plus strings); `cts` is always 7.0. The CLI functional-suite name is `ets-func-tests`.

```bash
./test.sh runtime --test-file=ArrayLiteral.ets
./test.sh --dry-run full
ARKC_JOBS=12 ./test.sh brief
```

`full` runs the native `tests` target, ETS astchecker/parser/recheck/warnings, srcdumper, compiler checker, and all of `ets-runtime`, `ets-func-tests`, `unit-tests`, and `ets-cts-7.0` in interpreter, JIT and AOT modes. The smaller runtime/functional/common suites force JIT; CTS uses the upstream JIT hotness threshold. It prepares the AOT standard library. Native/runner failures remain failures; they are not masked by changing tests or skip lists.

The full CTS profile runs about 31,673 cases in each of three configurations. The first coverage-instrumented interpreter run took 830 seconds on the development host, with zero new failures. The standard JIT run took 908 seconds with zero new failures; AOT timing is pending. Use `./test.sh cts` for interpreter-only CTS, or the brief profiles above for the frontend edit loop. The full profile retains all three CTS configurations.

Logs and command exit codes are under `build/cov/test-logs/`; runner reports are under `build/cov/urunner-work/<suite>/report/`. Modes run sequentially because generation/report directories are shared by suite. Archive reports before another mode when preserving per-test details. Excluded cases are not run; known-failure cases are run but do not count as new failures. Inspect those counts even when the runner exits zero.

## ArkUI3 integration

```bash
./apps.sh --tests --native
./apps.sh --run-tests --native
./apps.sh --package arktsx.chat --tests --native
```

The apps are built against this repository’s coverage compiler/public API, linker, runtime and stdlib. The matching checksum-pinned SDK 0.4.13 supplies Koala plugins/bindings and native assets; it is not rebuilt from source. The retained app snapshot includes the source compatibility changes and excludes unrelated server/presentation workspace members. SDK archives, package caches, generated bindings and outputs stay ignored. `build/arkui3-apps/results.json` records compile, native-packaging and host-test results separately. GUI interaction and external model/service availability are separate validation steps.

## Coverage reports

CI and ordinary `test.sh` / `apps.sh` runs write no LLVM profiles. Set `ARKC_COLLECT_PROFILES=1` only for a controlled collection; use a fresh build/output directory so old and unrelated test profiles cannot enter the result. The existing `coverage.sh` exporter is separate from CI but still scans broad historical test and app directories. It is **not** the frontend-only pruning baseline. Scope collection to the frontend suites, CTS interpreter, and ArkUI3 compilation before using its reports to remove code. Preserve both stackless and stackful frontend modes regardless of their measured coverage.

This selects test and app-workload profiles by each shared library’s ELF build ID, excluding the build-generator profile directory. It writes separate `<library>.profdata`, text reports, JSON summaries and `modules.json` under `build/cov/coverage/` for the frontend implementation/public API, runtime and native compiler. Shared-library counters are kept separate because merging inline/template variants across libraries produces incorrect coverage data. LLVM diagnostics cause a nonzero exit. Tests use LLVM online merging (`%m.profraw`) per command label to avoid producing hundreds of gigabytes of per-process profiles. Repeated runs accumulate counters; use a new output/profile directory for controlled measurements. Do not collect profiles across rebuilds without separating them. Investigate llvm-profdata/llvm-cov mismatch warnings before treating percentages as authoritative.
