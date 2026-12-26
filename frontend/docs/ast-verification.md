# AST verification on FastVerify

These results compare the compiler on `main` at [c34bd8c3f](https://github.com/arkts-dev/arkc-experiments/commit/c34bd8c3f252dee17ed881216aa512c0afd991f1)
with [1e944b794](https://github.com/arkts-dev/arkc-experiments/commit/1e944b794b8d69b260b2122689be32cfe52ab946)
before the AST changes. See [AST ownership](ast-ownership.md) for phase contracts and remaining questions.

## Correctness

The eight implementation commits each passed the FastVerify build, native
frontend and API checks, standalone memo tests and `./test.sh brief`.
The final run used the stackless interpreter with JIT and OSR disabled.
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

* Native frontend tests passed 428 checks in 29 binaries. Six disabled tests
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
| Empty | 30 | 32.5 → 31.9 | -1.93% (-2.5, -1.3) | 28.2 → 27.2 | 10.41 → 9.40 | -9.65% |
| 400 declarations | 12 | 433.3 → 429.9 | -0.18% (-2.0, +2.3) | 37.0 → 35.9 | 15.94 → 14.71 | -7.71% |
| 8,192 elements | 12 | 78.2 → 78.9 | +0.90% (-0.9, +3.0) | 40.2 → 39.3 | 14.10 → 12.98 | -8.01% |
| Standard library | 8 | 5,354.9 → 5,366.1 | -0.03% (-0.5, +0.7) | 215.6 → 211.2 | 136.02 → 131.19 | -3.55% |
| Preso library | 10 | 2,965.4 → 2,964.4 | -0.05% (-0.5, +0.1) | 383.2 → 368.7 | 239.26 → 224.41 | -6.20% |
| Preso demo | 10 | 3,010.2 → 3,011.8 | -0.14% (-0.7, +0.6) | 410.5 → 394.0 | 269.63 → 252.53 | -6.34% |
| Preso creator | 10 | 1,108.8 → 1,101.7 | +0.05% (-1.1, +0.5) | 285.6 → 272.2 | 191.54 → 177.69 | -7.23% |
| Preso player | 10 | 1,166.1 → 1,157.0 | -0.82% (-1.5, -0.2) | 289.6 → 276.0 | 195.32 → 181.38 | -7.14% |
| Preso tests | 10 | 1,477.8 → 1,463.6 | -1.17% (-1.7, -0.1) | 308.4 → 294.5 | 207.45 → 193.02 | -6.95% |

### Time within a compilation

Medians are in milliseconds except the separate accessor phase (microseconds). CPU time combines user and kernel time. The CLI did not expose a separate parse timer.
Phase medians need not add to a wall-time median. Accessor generation
was part of source checking on the baseline. Its new column reports only
the separate phase on the changed compiler.

| Workload | CPU | Parse | Resolve identifiers | Source check | Accessors µs | Build typed bodies |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty | 32.3 → 31.7 | — | 0.89 → 0.87 | 0.98 → 0.96 | 1.16 | 0.01 → 0.01 |
| 400 declarations | 432.3 → 428.9 | — | 1.82 → 1.79 | 42.90 → 43.15 | 1.79 | 1.25 → 1.25 |
| 8,192 elements | 77.9 → 77.9 | — | 1.00 → 1.00 | 11.30 → 12.45 | 1.38 | 0.64 → 0.65 |
| Standard library | 5,347.5 → 5,359.8 | — | 25.80 → 25.55 | 1,290.00 → 1,310.00 | 1.81 | 129.00 → 129.50 |
| Preso library | 2,963.5 → 2,962.8 | 283.00 → 273.50 | 117.50 → 116.00 | 230.00 → 234.00 | 1.26 | 82.80 → 81.55 |
| Preso demo | 3,012.4 → 3,017.7 | 349.50 → 337.50 | 165.50 → 163.00 | 108.00 → 112.00 | 1.34 | 87.20 → 85.40 |
| Preso creator | 1,114.1 → 1,107.6 | 281.00 → 273.00 | 109.00 → 108.00 | 27.50 → 28.05 | 1.21 | 0.08 → 0.08 |
| Preso player | 1,169.8 → 1,161.6 | 283.00 → 274.00 | 110.00 → 108.50 | 33.50 → 33.95 | 1.22 | 2.89 → 2.80 |
| Preso tests | 1,483.2 → 1,469.0 | 295.50 → 286.50 | 120.50 → 119.00 | 69.60 → 70.15 | 1.27 | 15.20 → 14.70 |

### Interpretation

The consistent improvement was memory usage. Median peak RSS fell in
every workload. Preso used 13.4 to 16.5 MiB less at peak and consumed
6.2% to 7.2% less arena space. Standard library peak RSS fell by 4.4 MiB.
The smaller arena totals also include abandoned buffers. They cannot tell
us the retained size of a live tree.

The timings do not establish a general speedup. Standard library and
Preso library paired wall times were within 0.05% of the baseline.
The empty, player and test inputs had small improvements in this run.
The other six intervals include zero. In particular the 8,192-element
case spent more time in checking, from 11.30 to 12.45 ms, with a paired
wall-time change of +0.90%. Most Preso inputs also spent slightly longer
in checking. The aggregate comparison cannot isolate the cost of each
part of the implementation.

All nine workloads produced byte-identical ABC files across the two
compilers and every timed pair. The generated declaration output also
matched on every run. These comparisons cover the benchmark inputs.
They are separate from the complete ArkUI3 bytecode comparison above.
