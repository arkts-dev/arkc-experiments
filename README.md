# ArkC static ArkTS monorepo

The source roots are `runtime/` (extracted from `arkcompiler_runtime_core/static_core`) and `frontend/` (extracted from `arkcompiler_ets_frontend/ets2panda`). No original sibling checkout is required. Upstream revisions are in `SOURCE.json`.

The dynamic-runtime repository root, dynamic `es2panda`, ArkGuard, old repository history and build products are omitted. CTS 6.0, deprecated templates, JS-interop tests and unaccepted runner entry points are omitted. CTS 7.0 and the retained native/frontend/functional/common/compiler test profiles remain. ArkUI3 workload sources and tooling are under `runtime/tests/arkui3/`. Native APIs used by those apps are retained. The project no longer ships bundled JS interop packages, the hybrid runtime, or their build options. The bundled SDK supplies only `@arkts.collections` and `@arkts.math.Decimal`. Device `@ohos.*` imports require an external platform SDK. The two retained modules preserve error names, codes and messages on `Error` without the former `@ohos.base.BusinessError` class.

Four shared libpandabase headers required outside the original static_core subtree are now local under `runtime/libarkbase/compat/`; the three wrapper includes were redirected there without changing their definitions.

## Concurrency

Use `async` and `await` for operations that can suspend. An awaited continuation resumes on its owning worker. A `Promise<T>` represents a result or a failure. Resolving with another promise or thenable adopts its outcome.

- `launch(() => work())` schedules a closure on the shared workers, which can include the main thread. `postToMain(() => update())` targets the main thread. Both return a promise that follows the callback result.
- `new Thread(action, name)` creates a dedicated thread for a synchronous action. Call `start()` once and `await thread.join()` to observe completion or failure. The action owns its shutdown protocol. A blocking loop needs a way to wake when asked to stop.
- `waitForCompletion(asyncCallback)` lets a synchronous host run queued jobs until completion. Other callbacks can run during the wait. `promise.awaitSync()` blocks the thread and can deadlock if that thread must settle the promise.
- Use `Mutex` for blocking acquisition and `await mutex.withLock(action)` on an `AsyncMutex` for suspending acquisition. The latter releases the lock after an asynchronous action finishes, including on failure.

Recompile applications with the matching standard library and VM. The worker and task-pool APIs, worker-group selectors and `AtomicFlag` have been removed. Use `AtomicBoolean` for a shared flag. The asynchronous mutex and concurrent queues no longer require a backend-specific namespace.

## Default FastVerify build

Host prerequisites: plain `clang-format` on PATH, Linux x86-64, Clang/LLVM 18, CMake, Ninja, ccache, Git, Ruby, Python 3/venv/pip, and native development libraries checked by CMake. ArkUI3 additionally needs Node/npm and its graphics/runtime dependencies.

```bash
./setup.sh
./build.sh
```

`build.sh` configures `build/default` as FastVerify without coverage instrumentation and exports compile commands. `build-options.json` records those arguments with `${REPO}` placeholders for the checkout path. Assertions, debug information, native JIT/AOT, bytecode optimization, tests and benchmarks are enabled. FastVerify disables the optional LLVM backend.

`runtime/third_party/` is an ignored dependency cache. Its manifest pins all 17 source dependencies to the revisions used for extraction; see `DEPENDENCIES.json`. A checkout without the cache uses the bootstrap to fetch and patch these dependencies. Node is no longer downloaded by default by the runtime bootstrap.

## CI acceptance

```bash
./setup.sh
./ci.sh --clean
```

This builds without coverage instrumentation, runs the full retained test matrix and additional plugin/linker/probe checks, then builds and executes the retained ArkUI3 workload. Exit status is nonzero if any required step fails. Results and exit codes are under `build/ci/`. The `--clean` option removes only this repository’s `build/default` before the run; dependency and SDK caches remain reusable. `./ci.sh` also supports incremental verification. Coverage collection requires an explicit separate build. Setup uses the host command `clang-format`, with no version-specific formatter installation or alias. It also installs checksum-pinned LCOV 1.16 tools into `.venv/bin` for the runtime coverage-listener integration test.

## Bytecode optimizer threads

For a single large compilation with spare CPU cores, use `es2panda --opt-level=1 --bco-optimizer=--threads=4`.
The limit includes the calling thread. Zero and one run serially, with one as the default. Keep the default when the build already runs a compiler per core. The optimizer also runs serially with pass statistics, dumps, tracing, events or verbose logging. The frontend `--thread` option controls instruction encoding independently. Semantic checking stays single-threaded.

## Test commands

```bash
./test.sh names             # fast AS/JS implementation-prefix audit
./test.sh astchecker        # ETS diagnostics
./test.sh runtime           # compile, verify, interpreter execution
./test.sh plugin            # core fixtures + selected interpreter tests
./test.sh func              # functional algorithms
./test.sh brief             # name audit + four profiles, retain nonzero failure status
./test.sh full              # build + ninja tests + accepted runner matrix
```

Additional individual commands: `parser`, `warnings`, `srcdumper`, `checker`, `func-all`, `common`, `cts`, `probes`, `linker`, `jit-smoke`, and `aot-smoke`. `common` means the runner `unit-tests` suite (ets-common-tests plus strings); `cts` is always 7.0. The CLI functional-suite name is `ets-func-tests`.

```bash
./test.sh runtime --test-file=ArrayLiteral.ets
./test.sh cts --work-dir-runner="$PWD/build/validation/int"
./test.sh --dry-run full
ARKC_JOBS=12 ./test.sh brief
```

Use `--work-dir-runner` to isolate a runner invocation. The runner appends the suite name, and CTS metadata configurations expand their paths under the same root. `--work-dir` overrides only the suite output directory; it does not relocate the `${WORK_DIR}` paths used by those configurations.

`full` runs the native `tests` target, ETS astchecker/parser/warnings, srcdumper, compiler checker, and all of `ets-runtime`, `ets-func-tests`, `unit-tests`, and `ets-cts-7.0` in interpreter, JIT and AOT modes. The smaller runtime/functional/common suites force JIT; CTS uses the upstream JIT hotness threshold. It prepares the AOT standard library. Native/runner failures remain failures; they are not masked by changing tests or skip lists.

The full CTS profile runs about 31,673 cases in each of three configurations. CTS uses es2panda/BCO optimization level 0 by default in all three workflows. Use `./test.sh cts` for interpreter-only CTS, or the brief profiles above for the frontend edit loop. The full profile retains all three CTS configurations.

Logs and command exit codes are under `build/default/test-logs/`; runner reports are under `build/default/urunner-work/<suite>/report/`. Modes run sequentially because generation/report directories are shared by suite. Archive reports before another mode when preserving per-test details. Excluded cases are not run; known-failure cases are run but do not count as new failures. Inspect those counts even when the runner exits zero.

## Frontend cleanup batches

Group related removals with their parser/binder consumers, API retirements, build wiring, and includes. Finish that dependency cleanup before regenerating or rebuilding. Remove deleted-header references immediately and periodically sweep touched files with compiler-backed unused-include diagnostics using `build/default/compile_commands.json`. Keep necessary direct includes explicit.

For native frontend tests, build `es2panda_gtests_build` before running `es2panda_gtests`. The build-only target compiles the shared fixtures once and prepares the compiler and standard library; individual test executables carry the same prerequisites. Keep file-local checker helpers in their consuming `.cpp` as `static` functions, and include concrete types only where their definitions are needed.

Finish configuration and all object/library builds before starting suites or apps. Never rebuild or reconfigure concurrently with their execution: relinking a loaded shared library can produce loader errors and invalidate results. Independent test suites may run concurrently.

After the initial configured build, use this incremental check sequence once per batch:

```bash
export PATH="$PWD/.venv/bin:$PATH"
cmake --build build/default --parallel "${ARKC_JOBS:-24}" -- -k0
./test.sh names
./test.sh astchecker
./test.sh runtime
./test.sh func
ninja -C build/default -j"${ARKC_JOBS:-24}" es2panda-api-abi-test \
  es2panda-runtime-boundary-test \
  ets_test_suite_coroutines_int ets_debug_session_attach_test_suite_int
```

For SDK/API changes, add a focused clean ArkUI3 integration check:

```bash
ARK_OPTS="--compiler-enable-jit=false --compiler-enable-osr=false" \
  ./apps.sh --clean --tests --run-tests --native \
  --package arktsx.a2ui.billboard --output "$PWD/build/cleanup-apps"
```

Frontend dead-code cleanup does not run JIT or AOT tests, including final validation. Avoid `./ci.sh`, `./test.sh full`, `./test.sh checker` (its Ruby harness invokes backend JIT/AOT checks), and mixed-mode Ninja aggregates for this work. Extend final checks with `parser`, `warnings`, `srcdumper`, `func-all`, and `common` as needed; run CTS 7.0 once with `./test.sh cts` (interpreter only). Verification uses stackless coroutines. Retain binary metadata and comparable selectable features regardless of coverage. An execution solely from a unit test does not establish production use.

`./test.sh names` rejects AS/JS-prefixed implementation identifiers, dynamic/gradual/gradula remnants, retired `any.*` instruction helpers, obsolete TS type mappings/flags, and removed allocator/phase aliases in frontend C++ source and headers. It also rejects a restored `frontend/linter` directory. Native shared-library filename macros remain supported for compiler plugins. When the build is configured it also checks generated frontend C++ files, including keyword classes and signature metadata. The Ninja equivalent is `es2panda-legacy-names-test`. Comments, strings/test fixtures, and ordinary AST/async/ASCII/assignment/JSON/sanitizer vocabulary and arithmetic-shift opcodes are skipped. The retired `Language` enum and its per-node/import state are absent. The `brief` profile runs this audit first; its plugin step uses the explicitly interpreter-only `es2panda-brief-plugin-int` target.

The `es2panda-api-abi-test` target compiles the memo plugin against the [handwritten C++ headers](frontend/public/README.md), loads it through the compiler and runs its fixtures in the interpreter. Rebuild plugins with the compiler when the interface changes.

The Linux/Ninja `es2panda-runtime-boundary-test` checks the actual runtime prerequisite compile commands, recorded header dependencies, and ELF shared-library dependencies. It fails if frontend sources, headers, or libraries enter `libarkruntime.so`; its JSON report is `build/default/tools/es2panda/test/abi/runtime-boundary.json`. This is a dependency audit and executes no language tests.

## ArkUI3 integration

```bash
./apps.sh --tests --native
./apps.sh --run-tests --native
./apps.sh --package arktsx.chat --tests --native
```

The apps use this repository's compiler, linker, runtime and stdlib. Setup installs Meson for the native bindings. The checksummed ArkUI3 SDK 0.4.13 supplies the build tools and native assets. The [memo plugin](runtime/tests/arkui3/memo-plugin) runs natively. JavaScript transforms, including debug erasure, are unsupported and fail the build when requested. The [Koala dependencies](runtime/tests/arkui3/source/koalaui) and resource generator build from local source. The SDK bootstrap verifies its generated ANI bindings against the pinned archive and preserves locally regenerated bindings.

The [Ninja generator](runtime/tests/arkui3/declaration-build.cjs) resolves each target's declaration inputs and memo settings from the SDK configs before writing the build graph. Source edits then run `es2panda --simultaneous -- file...` directly. Regenerate the graph through the SDK after changing package or plugin settings. External configs, custom flags and long file lists use the [response-file driver](runtime/tests/arkui3/compiler-driver.js). Both paths preserve the declaration timestamp when the public interface stays unchanged.

`build/arkui3-apps/results.json` records compilation, native packaging and host tests separately. GUI interaction and external service availability require separate verification.

ArkUI3 builds use `--warnings-as-errors=true`. The compiler applies line-specific `@SuppressWarnings` directives before enforcing this policy. An unused suppression emits a warning and fails the build. SDK setup checks both accepted and rejected cases with the local compiler driver. The build also rejects warnings from dependency installation, resource generation and native packaging, even when those tools exit successfully.

## Coverage reports

The default FastVerify build has no coverage instrumentation. Coverage collection requires a separately configured instrumented build. For an instrumented build, run:

```bash
./coverage.sh plan
./coverage.sh collect --out build/frontend-baseline
./coverage.sh report --out build/frontend-baseline
```

The collector uses a fresh output directory and checks the completed CI statuses, ArkUI3 results, committed source identities, and build timestamps. CI records source identities before building. Collection records command arrays, exits, source revision, configuration, and before/after binary hashes in its manifest. Existing output directories are rejected by `collect`. After a failed stage, `./coverage.sh resume --out build/frontend-baseline` checks source, binary and fixture identities, keeps completed stages, archives the failed attempt outside the report inputs, and runs the remaining stages. CTS metadata requires its work directory to be named `ets-cts-7.0`. Run another collection in a new directory after rebuilding.

The workload includes ETS astchecker, parser, warnings, source dumper, compiler checker, runtime, functional and common suites; CTS 7.0 uses the interpreter. The plugin/linker/probe targets are audited for forbidden test execution. Their recorded custom actions, including every frontend fixture compilation, are replayed without rebuilding or reconfiguring the validated compiler. ArkUI3 compiles all retained targets and executes its ETS host tests. Production compilation through the public API is part of the app workload.

C++ unit tests, interop/declgen tests, and LSP tests are excluded. Source dumper uses CLI flags and remains included. The common runner suite named `unit-tests` contains ETS tests, and probe targets ending in `_cpp` select the C++ interpreter for assembly tests; neither is a C++ unit-test suite.

Reports under `build/frontend-baseline/reports/` contain separate frontend implementation, public API and CLI profiles, text reports, full function/region JSON, summaries, and module identities. Additional frozen component images are reported when matching profiles exist; images with no profiles are identified explicitly. The identical CLI/stdlib-bootstrap executable images share one report, which does not prove that both invocation paths ran. Only fresh profiles from this collection are considered, selected by each frozen library's ELF build ID. Counters from different shared libraries are never merged together. LLVM diagnostics make export fail; investigate them before using the data.

The compiler and VM use stackless coroutines by default. Verification uses one stackless standard library across all execution modes. The optional stackful implementation is outside the verification matrix. Coverage identifies candidates; remove code only after tracing its callers and dependencies. Keep questionable core-language paths, mark them with explanatory code comments, and investigate them after removing clearly unused components.

## Frontend CI and compatibility

The [handwritten C++ API](frontend/public/README.md) is the compiler plugin interface. Its native integration check builds and runs the repository's memo plugin against the public headers. The generated C table, IDL, Node adapter and staged compilation driver have been retired. Plugins must be rebuilt with a compatible C++ toolchain. The compiler owns phase progression and all AST storage.

Run `./ci.sh --frontend` for frontend CI: FastVerify with profile collection disabled, retained native frontend tests/ABI guards, all selected ETS runner suites with interpreter execution, and every ArkUI3 compile/test target. CTS runs once in interpreter mode. ArkUI3 host tests run against freshly built SDK and application targets. The frontend and functional suites run first, followed by a clean ArkUI3 build and interpreter CTS. Reports: `build/ci-frontend/status.tsv`.
