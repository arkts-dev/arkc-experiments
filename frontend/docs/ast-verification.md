# AST verification on FastVerify

The [native driver results](#native-compiler-driver) cover retirement of the
generated compiler API and SDK Node adapter. The original measurements
below record the earlier AST migration. For the current plugin interface,
see [ArkTS compiler plugins](../public/README.md).

The final compiler in this comparison is [3b031ac28](https://github.com/arkts-dev/arkc-experiments/commit/3b031ac28c52660fb7705824905c0dab48ac0c42).
The baseline is [1e944b794](https://github.com/arkts-dev/arkc-experiments/commit/1e944b794b8d69b260b2122689be32cfe52ab946)
before the AST changes. See [AST ownership](ast-ownership.md) for phase contracts and remaining questions.

## Correctness

Each frontend batch passed the FastVerify build, native frontend and API
checks, standalone memo tests and `./test.sh brief`. After migrating the
memo plugin to the public API, I repeated the full matrix on the final
compiler. It ran in the stackless interpreter with JIT and OSR disabled.
The [cleanup instructions](../../README.md#frontend-cleanup-batches) describe
the build and interpreter profiles. Test lists, warning rules and
verification settings were unchanged.

A passing test in an ignore list counts once in the passed column. Known
failures ran and failed. Excluded tests did not run. The brief suite overlaps
the full profiles and is absent from the totals below.

| Suite | Listed | Passed | Of which ignored | Known failures | New failures | Excluded |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| AST diagnostics | 2,821 | 2,786 | 0 | 35 | 0 | 0 |
| Parser | 619 | 619 | 1 | 0 | 0 | 0 |
| Warnings | 24 | 24 | 0 | 0 | 0 | 0 |
| Source dumper | 3,310 | 3,272 | 44 | 38 | 0 | 0 |
| Runtime | 2,215 | 2,150 | 7 | 43 | 0 | 22 |
| Functional | 2,965 | 2,731 | 0 | 168 | 0 | 66 |
| Common | 231 | 221 | 0 | 7 | 0 | 3 |
| SDK | 130 | 130 | 0 | 0 | 0 | 0 |
| CTS 7.0 | 31,673 | 26,291 | 76 | 5,073 | 0 | 309 |
| Total | 43,988 | 38,224 | 128 | 5,364 | 0 | 400 |

Compared with the baseline, the AST profile added two passing checks.
The CTS known-failure set shrank by exactly five IDs. I checked the
actual failure IDs and passing records. Three
`override_optional_property_ef_neg` cases (0, 1, 2),
`override_required_property_with_an_optional_one_n` and
`handle_interface_constant_conflicts_case_22_n` now pass their diagnostic
comparisons. They remain on the existing ignore list. No other failure IDs
changed. For 18 remaining failures the first error changed. Replaying
the inputs with both compilers showed 16 invalid CTS programs lost
additional generated-member diagnostics, and two runtime inputs now
report a field type mismatch (ESE0319) instead of a generated override
error (ESE0136). The CTS generator still reports the two pre-existing invalid
`positive` tags on `export_as_by_old_name_n` and `export_as_twice_n`.

The following checks are outside the table. Their counts overlap some
language tests and cannot be summed into a single test count.

* Native frontend tests passed 430 checks in 29 binaries. Six disabled tests
  remained disabled. The API, ABI, runtime dependency and name checks passed.
* The run covered 266 interpreter targets, 97 module commands, linker context,
  76 probes, proxy tests, generic and binary declarations, coroutines and
  debugger attachment. Standalone plugin and native memo checks passed.
* Both ArkUI3 ANI checks passed. In 25 SDK compiler invocations, debugger
  breakpoints recorded one invocation of the native memo transform and one
  typed body pass per invocation. There is no callable recheck entry point.
* The final clean ArkUI3 run passed all 185 targets in 54 packages,
  including the 131 Preso tests.

The [interpreter-only workflow](../../README.md#frontend-cleanup-batches)
excludes the Ruby backend checker suite and mixed JIT and AOT aggregates.
There were no stackful, JIT or AOT runs.

The SDK was rebuilt from the pinned
[Linux x64 0.4.13 archive](https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/arkui3-sdk/0.4.13/arkui3-sdk-linux-x64.zip).
It includes the matching Koala packages. With the archive cached at
`build/arkui3-sdk-0.4.13.zip`, run
`python3 runtime/tests/arkui3/build-arkui3-sdk.py --clean`.
The [SDK builder](../../runtime/tests/arkui3/build-arkui3-sdk.py) checks the
archive hash before extraction. The original host in the download fallback
was unavailable here. The app suite ran in an isolated environment with
Vulkan disabled and no provider credentials. Live service requests and GPU
execution are outside the coverage.

### Public plugin API

Both the standalone plugin and the SDK Node adapter compiled with only
`frontend/public/include` on their compiler header search path. Compiler
dependency output listed [plugin.h](../public/include/arkts/plugin.h) and
[callable.h](../public/include/arkts/callable.h). The adapter also used
Node headers. The build no longer extracts checker flags from the compiler
compilation database.

I checked the undefined symbols in both binaries with `nm -D --undefined-only`
and `c++filt`. All 71 compiler imports in the standalone plugin and all 73
in the Node adapter belong to `ark::es2panda::plugin`. The two additional
imports are `FormatType` and `ArrayRank`. The adapter loaded in Node with
immediate symbol resolution. Two new native tests cover registration phases,
duplicate and failed registrations, delayed construction and single emission
of source bodies, including attempts to emit again inside a return callback.

The run immediately before the API migration used
[dafa55de5](https://github.com/arkts-dev/arkc-experiments/commit/dafa55de549b80be973457fa8694bda30686cf01).
The final run reproduced every known failure ID and the same recorded
diagnostic differences. All 157 ArkUI3 bytecode files matched that run
byte for byte. The differences from the original pre-AST baseline are
described below.

### What the full run caught

During development, detaching a source block exposed a closure owner
lookup that depended on the old parent chain. Lookup now follows lexical
scopes. The affected closure tests passed after the change. A separate
Billboard invocation rejected an output directory inside the compiler
build before running any tests. Its rerun used a sibling directory and
passed all four targets.

The first full run at `fa1d7c5d4` found two parser failures, one
functional failure, twelve CTS failures and two failing ArkUI3 targets.

* Traversing the import inside a selective re-export also installed the
  forwarded symbols as local bindings. The binder now leaves those names
  to re-export resolution. Tests cover a private name colliding with an
  export, local rejection of the forwarded alias and execution through
  the separate importing module.
* Moving a captured trailing closure into the staged argument list lost
  its structural parent. The IO test then failed to produce a typed body
  for `log-sink.test.main`. Compilation and the subsequent test command
  both failed. The transfer restores the parent. The complete IO test
  module compiled to the same bytes as on the baseline.
* An inherited protected field can back a public interface operation.
  Source lookup now finds the public accessor. Direct base access remains
  protected and a getter alone does not grant writes.
* Eleven CTS diagnostic comparisons expected errors on synthesized methods
  or a repeated error. Another five such comparisons were already failing
  on the baseline. All sixteen inputs still fail compilation as required.
  Their expected diagnostics now describe the field declaration. Both the
  [template](../../runtime/plugins/ets/tests/ets-templates) and
  [CTS](../../runtime/plugins/ets/tests/ets-cts-7.0) copies were updated.
  Independent checks compared the complete diagnostic lists for those cases.
  Existing tests for the value type, readonly and missing `undefined`
  writes still apply. The unresolved string literal type case fails in
  parsing and its expectation was left alone.

For writable properties, shorthand `?` and the explicit union
`T | undefined` both require storage that accepts `undefined`. Only
`?` provides default accessors under
[decision 63](../../OPEN_LANGUAGE_QUESTIONS.md#63-does-admitting-undefined-make-an-interface-property-optional).
The [field rules](../../OPEN_LANGUAGE_QUESTIONS.md#19-inherited-setters-and-implicit-field-implementations)
record two questions that the tests alone cannot settle.

### Bytecode and the HTTP test

I compared all 157 ArkUI3 bytecode files with the original inputs at
`c34bd8c3f`, before changing the HTTP client. 155 files matched byte for
byte. I rebuilt both differing modules with the saved compiler and reproduced
both baseline hashes.

* `arktsx.genuibench` has the same disassembly apart from the input filename.
* `arktsx.ui` has different numeric annotation IDs on 270 records and 15
  functions. The remaining instruction differences replace 13 virtual reads
  and three virtual writes with direct field operations. The fields are
  `ComponentDrawer.scope`, `ComponentDrawer.canvas`, `ComponentDrawer.resource`
  and `ScrollAdapterBase.onLayout`. Their concrete declarations take precedence
  over optional interface defaults. The source classes in this build provide
  no overriding accessors for those fields. Both compilers rejected an
  attempt to override a field with a getter. A separate interpreter probe
  on both compilers read and wrote the same overridden field through a
  base class and an interface.

That run passed 184 of 185 app targets. CDP failed in
`HttpStream.getStatusCode` on bytecode identical to the baseline. Starting
the request releases the lock. A fast completion could clear the promise
before the caller reread it. A [regression test](../../runtime/tests/arkui3/source/arktsx/http-client/test/linux/HttpClient.test.ets)
completes the transfer immediately, without a network request. It failed on
the original client and passed after the caller retained the pending promise.
All 19 CDP tests passed on three consecutive isolated runs.
[The HTTP change](https://github.com/arkts-dev/arkc-experiments/commit/dafa55de549b80be973457fa8694bda30686cf01)
affects the Linux implementation used by this SDK and its test. The complete
app suite was then rebuilt from clean outputs. The compiler, its shared
library and the standard library were unchanged. Relative to the compiler-only run,
only the HTTP client's Linux library and its test changed bytecode.
The clean run matched 153 of the original 157 files.

## Object sizes

Bytes per C++ object from `sizeof` on x86-64, using the compilation flags
of the FastVerify typed-body implementation. Out-of-line allocations such
as overload buffers and referenced children are excluded.

| Node | Before | After |
| --- | ---: | ---: |
| `AstNode` | 48 | 48 |
| `Expression` | 64 | 56 |
| `ClassDefinition` | 312 | 176 |
| `ClassProperty` | 104 | 88 |
| `MethodDefinition` | 112 | 88 |
| `ScriptFunction` | 128 | 128 |
| `Identifier` | 96 | 88 |
| `MemberExpression` | 120 | 88 |
| `CallExpression` | 120 | 112 |
| `ParameterExpression` | 112 | 80 |
| `TSTypeParameterInstantiation` | 88 | 72 |

## Paired compilation runs

The results below include the public plugin API. The
[earlier measurements](https://github.com/arkts-dev/arkc-experiments/blob/a23bb0d90b223fb546af9d89effef4b7bc35952f/frontend/docs/ast-verification.md#paired-compilation-runs)
cover the AST changes before that migration. Each series has its own paired
baseline measurements.

The baseline compiler, libraries and SDK adapter were saved before the
changes. Both compilers used the same inputs and machine. Each workload
had one warm-up per compiler and alternating execution order for successive
pairs. Each sample started a new process pinned to CPUs 1–5. Neither the
debugger nor the verification suites ran during timing. Perf counters were
enabled in both compilers.

The CLI cases used `--thread=0 --opt-level=2`. The inputs were an empty
file, 400 exported classes with declaration generation enabled, a function
returning an array of 8,192 integers, and the full standard library.
The five Preso rows use the SDK Node driver and each target's complete
simultaneous source list with plugins enabled. They measure compilation
of individual targets with prepared dependencies. The full SDK build,
packaging and runtime tests are outside those timings.

Wall time and process peak resident memory are medians. Wall time includes
startup, compilation and output. Peak RSS comes from Linux `wait4`.
The percentage is the median of within-pair wall time changes. The interval
is a descriptive 95% bootstrap interval for that median, with 10,000
resamples of pairs. Shared machine load can influence both compilers.

The arena columns measure bytes consumed from the start of the frontend
arena to its final cursor in separate debugger runs, once per compiler and
input. They include alignment and discarded allocations. They exclude
uncommitted address space, other heaps and allocations outside that arena.
Freed-byte counters are unsuitable for a comparison because the baseline
counted some vector deallocations in elements.

Each arrow runs from the baseline to the changed compiler. RSS and arena consumption are in MiB.

| Workload | Pairs | Wall ms | Paired change (95% interval) | Peak RSS | Arena | Arena change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty | 30 | 32.5 → 32.1 | -1.68% (-2.25, -0.84) | 28.2 → 27.4 | 10.41 → 9.40 | -9.65% |
| 400 declarations | 12 | 450.9 → 431.8 | -4.26% (-5.72, -2.50) | 37.0 → 36.0 | 15.94 → 14.71 | -7.71% |
| 8,192 elements | 12 | 78.7 → 79.0 | -0.22% (-0.87, +2.61) | 40.2 → 39.5 | 14.10 → 12.98 | -8.01% |
| Standard library | 8 | 5,392.9 → 5,382.2 | -0.14% (-1.32, +0.44) | 215.7 → 211.3 | 136.02 → 131.19 | -3.55% |
| Preso library | 10 | 2,998.0 → 2,983.9 | -0.43% (-0.79, -0.04) | 383.1 → 368.8 | 239.26 → 224.42 | -6.20% |
| Preso demo | 10 | 3,024.6 → 3,019.8 | -0.11% (-0.76, +0.36) | 410.5 → 394.1 | 269.63 → 252.53 | -6.34% |
| Preso creator | 10 | 1,111.2 → 1,105.0 | -0.53% (-1.00, +0.05) | 285.6 → 272.4 | 191.54 → 177.69 | -7.23% |
| Preso player | 10 | 1,163.3 → 1,154.8 | -0.63% (-1.09, -0.19) | 289.5 → 276.1 | 195.32 → 181.38 | -7.14% |
| Preso tests | 10 | 1,477.1 → 1,466.5 | -0.47% (-1.18, -0.07) | 308.4 → 294.5 | 207.45 → 193.02 | -6.95% |

### Time within a compilation

Medians are in milliseconds except the separate accessor phase (microseconds). CPU time combines user and kernel time. The CLI did not expose a separate parse timer.
Phase medians need not add to a wall-time median. Accessor generation
was part of source checking on the baseline. Its new column reports only
the separate phase on the changed compiler.

| Workload | CPU | Parse | Resolve identifiers | Source check | Accessors µs | Build typed bodies |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty | 32.3 → 31.9 | — | 0.89 → 0.87 | 0.98 → 0.97 | 1.19 | 0.01 → 0.01 |
| 400 declarations | 449.9 → 430.8 | — | 1.80 → 1.75 | 42.60 → 42.85 | 1.83 | 1.26 → 1.25 |
| 8,192 elements | 78.5 → 78.8 | — | 1.02 → 0.99 | 11.50 → 12.40 | 1.42 | 0.64 → 0.65 |
| Standard library | 5,383.8 → 5,378.3 | — | 25.90 → 25.45 | 1,300.00 → 1,300.00 | 1.62 | 130.00 → 130.50 |
| Preso library | 2,991.7 → 2,986.0 | 283.00 → 275.00 | 119.00 → 118.00 | 232.50 → 234.50 | 1.40 | 85.10 → 85.45 |
| Preso demo | 3,025.9 → 3,025.9 | 351.00 → 339.00 | 168.00 → 164.50 | 109.00 → 112.00 | 1.50 | 87.85 → 87.85 |
| Preso creator | 1,116.8 → 1,110.7 | 281.00 → 275.00 | 109.00 → 107.00 | 27.55 → 27.60 | 1.27 | 0.08 → 0.08 |
| Preso player | 1,167.2 → 1,160.7 | 282.50 → 272.50 | 110.00 → 108.00 | 33.35 → 33.20 | 1.37 | 2.92 → 2.84 |
| Preso tests | 1,481.9 → 1,470.9 | 294.00 → 286.00 | 121.00 → 118.50 | 69.55 → 69.70 | 1.58 | 15.50 → 14.90 |

The SDK driver also recorded the two memo hook durations. These medians
include plugin setup during the hook. Deferred operations execute later,
during typed body construction.

| Workload | After parse (ms) | After check (ms) |
| --- | ---: | ---: |
| Preso library | 1.70 → 1.65 | 5.57 → 5.81 |
| Preso demo | 1.17 → 1.15 | 3.70 → 3.93 |
| Preso creator | 0.92 → 0.88 | 0.41 → 0.41 |
| Preso player | 0.93 → 0.89 | 0.55 → 0.55 |
| Preso tests | 1.25 → 1.17 | 1.06 → 1.11 |

### Interpretation

Median peak RSS fell in all nine workloads. Preso used 13.3 to 16.4 MiB
less at peak and consumed 6.2% to 7.2% less arena space. Standard library
peak RSS fell by 4.4 MiB. The smaller arena totals also include abandoned
buffers. They cannot tell us the retained size of a live tree.

The timings do not establish a general speedup. Median paired changes for
the standard library and all five Preso workloads were below 0.7% in
magnitude. The declaration workload improved by 4.26% in this run. Its
earlier paired result was within 0.2% of the baseline.

Some individual operations took longer. For the 8,192-element array,
median source checking rose from 11.50 to 12.40 ms. Its wall-time interval
includes zero. The checked memo hook rose from 5.57 to 5.81 ms in the
Preso library and from 3.70 to 3.93 ms in the demo. These measurements
compare all changes together. They cannot isolate the cost of the new API.

All nine workloads produced byte-identical ABC files across the two
compilers and every timed pair. The generated declaration output also
matched on every run. These comparisons cover the benchmark inputs.
They are separate from the complete ArkUI3 bytecode comparison above.

## Native compiler driver

[1664c071d](https://github.com/arkts-dev/arkc-experiments/commit/1664c071d58e27790a3884878422903ec721e64d)
retired the generated compiler ABI. The SDK now starts the compiler with
an explicit source list. The native memo plugin uses the two
[public C++ headers](../public/README.md). Its only direct compiler library
dependency is `libes2panda-public.so`. All 71 imported compiler symbols
belong to `ark::es2panda::plugin`. A separate Linux packaging check compiled
and linked the plugin against the staged headers.

### Verification after retirement

I repeated the FastVerify matrix in the stackless interpreter with JIT and
OSR disabled. The comparison for this table is the [earlier AST run](#correctness).
The counts include 128 successful tests from ignore lists.

| Suite | Listed | Passed | Known failures | New failures | Excluded |
| --- | ---: | ---: | ---: | ---: | ---: |
| AST diagnostics | 2,826 | 2,791 | 35 | 0 | 0 |
| Parser | 619 | 619 | 0 | 0 | 0 |
| Warnings | 24 | 24 | 0 | 0 | 0 |
| Source dumper | 3,311 | 3,273 | 38 | 0 | 0 |
| Runtime | 2,216 | 2,151 | 43 | 0 | 22 |
| Functional | 2,965 | 2,731 | 168 | 0 | 66 |
| Common | 231 | 221 | 7 | 0 | 3 |
| SDK | 130 | 130 | 0 | 0 | 0 |
| CTS 7.0 | 31,673 | 26,291 | 5,073 | 0 | 309 |
| Total | 43,995 | 38,231 | 5,364 | 0 | 400 |

All seven additional checks passed. The known failure IDs matched in
every suite. A separate comparison of failure steps, exit codes and first
diagnostics reproduced the earlier results. The two CTS tag warnings
remain. During development, the new field rule exposed a CTS template
that used a field of type `null` to implement a property of type
`Object | null`. The positive template now declares the exact type in
both copies. Negative tests cover the original mismatch. See [field contracts](../../OPEN_LANGUAGE_QUESTIONS.md#19-inherited-setters-and-implicit-field-implementations).
No ignore or exclusion list changed.

* The 29 native test executables passed 418 tests. Six were disabled.
  The net decrease of 12 reflects removal of C API tests and replacement
  of checks that still apply with native fixtures. The API integration,
  naming, generator and runtime dependency checks passed.
* The 266 interpreter targets, coroutines, debugger attachment, 97 module
  commands, 76 probes, linker, proxy, generic and binary checks passed.
* The clean SDK build, ANI checks and all 185 ArkUI3 targets in 54 packages
  passed, including 131 Preso tests. Each of 25 traced SDK compilations
  ran one checker phase, one memo hook after checking and one typed body
  pass. All 157 ABC files matched the previous AST run byte for byte.

These results cover Linux x64 and the checked-in debug builds. Live
provider access and Vulkan were disabled. No workload requested JavaScript
debug erasure. The driver rejects that operation. I checked the GN source
lists against CMake but did not build with GN or cross-compile the SDK.

### Paired runs with the native driver

The baseline is the saved pre-AST compiler at `1e944b794`. These runs used
the same nine inputs as the [earlier benchmark](#paired-compilation-runs).
Both sides used their own uninstrumented SDK entry point for Preso and the
same source lists. The standalone CLI workloads used `--thread=0 --opt-level=2`.
I gave both copies of each configuration the benchmark output directory.
Each workload had one warm-up per compiler. I alternated the order of the
two fresh processes in each pair and left CPU placement to the OS.
Timing used a monotonic clock with the test workers stopped.

Wall times are medians. Changes are medians of the per-pair percentages
with 95% bootstrap intervals from 10,000 resamples. A negative change
means a shorter compile time.

| Workload | Pairs | Wall ms before → after | Paired change | 95% interval | Peak MiB before → after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty file | 30 | 32.80 → 31.77 | −3.12% | −3.39% to −1.85% | 28.2 → 27.0 |
| 400 declarations | 12 | 428.78 → 434.78 | +0.85% | −0.88% to +2.16% | 37.0 → 35.7 |
| 8,192 elements | 12 | 78.78 → 78.85 | +0.21% | −0.75% to +2.80% | 40.3 → 39.3 |
| Standard library | 8 | 5,378.03 → 5,371.14 | −0.10% | −0.73% to +0.61% | 215.6 → 211.1 |
| Preso library | 10 | 2,965.55 → 2,901.09 | −1.93% | −2.65% to −1.48% | 379.9 → 317.2 |
| Preso demo | 10 | 3,002.19 → 2,928.65 | −1.95% | −3.52% to −1.56% | 407.2 → 342.6 |
| Preso creator | 10 | 1,098.30 → 1,039.30 | −5.27% | −5.84% to −4.74% | 278.7 → 244.3 |
| Preso player | 10 | 1,156.88 → 1,093.90 | −5.30% | −5.58% to −5.06% | 286.1 → 249.5 |
| Preso tests | 10 | 1,472.17 → 1,409.63 | −4.18% | −5.67% to −3.08% | 305.0 → 261.8 |

For the standalone compiler, peak RSS is the high-water mark reported by
`wait4` in the timed runs. The new SDK uses a Node launcher and a separate
compiler. A single process's peak misses part of that cost. For Preso I
measured the whole process tree in four extra pairs per workload. I
sampled proportional set size (PSS) from Linux `smaps_rollup` at roughly
20 ms intervals, summed it across the live processes at each sample and
took the median of the observed peaks. PSS apportions shared pages among
processes that map them. Sampling can miss short peaks. Compare each row
with its own baseline.

The Preso workload medians fell by 1.93% to 5.30% in paired time and
34.4 to 64.6 MiB in sampled peak PSS. Timing intervals include zero for
the standard library, declaration generation and the large array. The
results include all compiler and SDK driver changes since the baseline.
They cannot isolate the effect of retiring the C API.

Both compilers produced identical ABC files across all 112 timed pairs
and the 20 extra memory pairs. The generated declarations matched in
every pair that produced them.
