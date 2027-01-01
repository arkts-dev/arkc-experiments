# Lowerings, binding and checked constants

This comparison starts at [78753d8a2](https://github.com/arkts-dev/arkc-experiments/commit/78753d8a2407065d12591ca50fa5efc1888eba40)
and ends at [645988bbc](https://github.com/arkts-dev/arkc-experiments/commit/645988bbc22fc249ce1bba206fdb4eb4d18388aa). Both compilers use the native driver from the
[previous verification](ast-verification.md#native-compiler-driver).
See [frontend phases](lowering-phases.md) for the execution order.

## Interpreter verification

Linux x64 FastVerify with assertions and stackless coroutines. JIT and OSR
were disabled. Each suite used the optimization level selected by
[test.sh](../../test.sh). CTS 7.0 used `--opt-level=0`. The other eight
suites in the table used level 2. The compiler build finished before the
suites ran. See the [verification commands](../../README.md#frontend-cleanup-batches).
The table counts a passing ignored case as a pass and lists it separately
in the fourth column.

| Suite | Listed | Passed | Of which ignored | Known failures | New failures | Excluded |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| AST diagnostics | 2,825 | 2,790 | 0 | 35 | 0 | 0 |
| Parser | 619 | 619 | 1 | 0 | 0 | 0 |
| Warnings | 24 | 24 | 0 | 0 | 0 | 0 |
| Source dumper | 3,315 | 3,284 | 51 | 31 | 0 | 0 |
| Runtime | 2,220 | 2,155 | 7 | 43 | 0 | 22 |
| Functional | 2,965 | 2,731 | 0 | 168 | 0 | 66 |
| Common | 231 | 221 | 0 | 7 | 0 | 3 |
| SDK | 130 | 130 | 0 | 0 | 0 | 0 |
| CTS 7.0 | 31,673 | 26,297 | 82 | 5,067 | 0 | 309 |
| Total | 44,002 | 38,251 | 141 | 5,351 | 0 | 400 |

The reference listed 43,995 cases, with 38,231 passes, 5,364 known
failures and the same 400 exclusions. Four new runtime inputs also run
in the source dumper. Character interpolation moved from a negative AST
case to runtime coverage. CTS now exercises interpolation of U+0000 as a
positive case (`siexp_31` replaces `siexp_n_8`).

All remaining known failures belonged to the reference set. Thirteen
previously failing cases passed with the ignore lists unchanged. Seven
were source dumps of template strings. Six were in CTS, covering character
interpolation, an interface conflict and four enum diagnostics. CTS still
warned about two existing `positive` tags.

* I compared failure stages, exits, first diagnostic codes and locations
  with the saved reports. Three invalid enums named `Enum` now report the
  existing name conflict (ESE0350) first. Invalid initializers no longer
  generate a malformed class. Replaying the other location differences
  directly against the saved compiler found one change. The hexadecimal
  `float_to_double.lets_const_hex` case reports eight affected sites.
  Previously six sites also produced a duplicate on the type annotation.
* The historical replay lacked details for the known source dump failure
  `too_many_plus_1.ets`. Two intermediate runs with ten workers timed
  out printing its original AST. Both compilers finished in isolated
  replays with the same runner. The final source-dumper suite used
  four workers, the same test lists and the same 30-second limit. It
  completed the dump. The source, reparsed output and 1,796,120,587-byte
  AST file matched the reference byte for byte. Both compilers failed
  to reparse the deeply parenthesized source and then hit Python's
  recursion limit in the dump comparison. The cause of the timeouts
  under heavier load remains unresolved.

* The frontend ran 421 enabled native tests across 29 executables. Six
  remained disabled. The disassembler passed 34 tests with two disabled.
  The public plugin ABI, runtime boundary and generator checks passed.
* The run covered 266 interpreter targets, 97 module commands, linker
  context, 76 probes, proxy dispatch, generic and binary declarations,
  standalone memo fixtures, coroutines, debugger attachment and ANI.
  The binary annotation-array fixture still rejects imported enum members
  with ESE0012. Its four diagnostics match the reference. This is a known
  CTS failure. Native annotation tests check the widths and values of
  locally produced enum metadata.
* With a generic bound and an inferred member read, the module test used
  source, a handwritten declaration and embedded declarations in both
  request orders. It then promoted the dependency to an incremental input.
  An unresolved reference in the unused body failed once in either file
  order. Correcting it restored the two-module program and its result.
* All 185 ArkUI3 targets in 54 packages passed, including 131 Preso tests,
  360 graphics tests and the binary memo test. The clean application
  build used SDK 0.4.13, the locally built tools and no live provider
  credentials. The CPU path passed all 42 computer vision tests.
  An earlier run allowed Vulkan auto-detection and failed face detection.
  This result covers CPU inference only.
* All 25 instrumented memo compilations entered the checker, the checked
  memo hook and typed body construction once each. The compiler, public
  library, memo plugin, runtime and boot ABC hashes stayed fixed during
  verification.

One intermediate debugger attachment run hit an interpreter mode assertion.
The same worker and utility bytecode matched the reference. Both configurations
passed 45 isolated launches each. The cause remains unresolved.

## What changed in the generated code and diagnostics

* The syntax snapshots now expose original expressions. I compared the 72
  recovered subexpressions in 24 snapshots with their pre-lowering syntax
  and checked 308 source ranges in 12 initialized-array snapshots.
* Integer operations on `byte` and `short` use the promoted width. Conversion
  to a declared type follows the operation. Tests cover signed zero, NaN
  bits, integer wrapping, shifts, powers and type-directed overload selection.
  A nonrepresentable integer expression such as `16777216 + 1` cannot silently
  become a `float` argument. A real argument that fits exactly can select the
  first applicable `float` overload, including zero and negative values.
* A failed enum initializer no longer needs a second inference error.
  The range tests check the initializer location and avoid the built-in
  `Enum` name. A value outside `long` syntax fails in the literal reader.
  A runtime enum member still needs an established base.
* In separate comparisons all 90 local conversion cases matched the saved
  compiler. Of 121 numeric context cases, the only acceptance change was
  the inexact float argument above. A second set of 37 cases compiled as
  input and as dependency exposed a compiler abort on `true && read()`.
  The typed builder now selects the required operand while preserving the
  call. A runtime numerator divided by a literal zero still executes once
  before the integer exception. The same holds for remainder.
* Grouped string addition preserves calls, conversion order and exceptions.
  A reproducer that logged `1342` now logs `1234`. The interpreter checks
  literal and parameter interpolation including U+0000. See
  [open language questions](../../OPEN_LANGUAGE_QUESTIONS.md).
* I compiled six producer and caller fixtures across the saved and current
  compilers. Both callers ran against current source, generated declaration
  files and embedded ABC declarations. A producer with an implementing
  field used to embed its generated accessors alongside the field, causing
  ESE0351. Affected old ABCs require rebuilding. Dispatch through an
  interface also works for an inherited protected field.
  At the time of this comparison, the experimental ABC metadata format
  handled the class and enum fixture. Both revisions failed on interfaces.
  [Standalone ETSD files](declaration-compilation.md) have since replaced
  both ABC formats.
* All 10,433 standard-library function signatures and all record declarations
  match. The one changed function, `BigInt.parseFromString`, keeps the
  error string in a local instead of loading it separately at five throw
  sites. Limiting reconstruction to omitted captures keeps ordinary local
  loads out of loops in `BigInt.toStringPowerOfTwo` and `Formatter.format`.
* I compared 157 ArkUI3 ABCs against the reference. 86 matched byte
  for byte, and 49 differed only in line comments in verbose disassembly.
  The latter include the Preso demo, library and player. The creator was
  byte-identical. Two Preso test functions changed string loads or register
  use. The rest of the comparison below covers all 22 files with further
  differences.
  * Four generated closures in UI, A2UI and the graphics tests no longer
    store a constant primitive. This changed eight generated signatures
    (the constructor and invocation for each) and the corresponding capture
    fields. All other method signatures and record declarations matched.
  * 189 functions with common signatures changed in plain disassembly.
    I compared the ordered call target names, control instructions and
    loaded strings. The 31 with changed call targets differed only in
    `StringBuilder.concatStrings` and `StringBuilder.toString` calls.
    Two constructors, `A2UIMapOptions` and `WeatherOptions`, lost four
    redundant checks after constructing a `Double` already admitted by
    the target union. Of the rest, 132 changed string loads and 24
    preserved all three sequences. This comparison does not establish
    instruction equivalence. The interpreter checks behavior separately.

For an independent check I disabled optional nonliteral arithmetic and
branch folding in a temporary build. Required type and metadata decisions,
representation-changing casts and canonical NaNs stayed enabled. Evaluating
`0.0 / 0.0` at runtime can produce a different NaN sign bit. The check
exposed a stack overflow in physical lowering. Longer chains exposed
recursion in enum evaluation, flow analysis, typed body construction,
verification and emission.

With the normal 8 MiB stack, the reference compiled 24,000 constant terms but
crashed at 10,000 terms starting with a parameter. An intermediate build
also crashed at 24,000 constant terms because the original expressions
now reach the checker. The final compiler evaluates both forms at 10,000,
16,384 and 24,000 terms with and without optional folding. The enum
test gives the implicit successor 24,001 after a 24,000-term sum.
The module regression checks all three paths with 24,000 alternating
additions and subtractions. This tests left-associated operations only.

A separate set of 376 generated expressions exercised numeric promotion,
bitwise and logical operators, `bigint` and calls with side effects. I
compared the compiler before the stack fixes with the final compiler and
the temporary build. Diagnostics, program output and ABCs all matched.

Disabling optional folding also exposed a bug in `enum E: byte { A = ~16 }`.
The complement used the contextual byte type. Recording the checked
operator type makes both paths apply `~` at `int` width. A native test
discards the folded value and checks the conversion in the typed body.

I compiled 312 generated constant, interpolation, numeric overload and
enum cases at level 2 with the temporary and normal builds. Compiler
messages, runtime results and exit codes agreed after removing elapsed
milliseconds. Both rejected 147 cases, compiled 93 without a main method
and ran 72. Of those, 70 exited successfully. Two known failures
(`siexp_4` and `siexp_21`) expect numeric payloads where
[Enum.toString](../../runtime/plugins/ets/stdlib/std/core/Enum.ets)
returns a member name.

## End-to-end measurements

Each timed pair ran in fresh processes, alternating order after one warm-up
per side. Both sides used the same source manifests, compiler flags and SDK
configuration. I checked the saved compiler and source hashes. Profiling,
building and test workers were idle. Times in milliseconds are medians.
Changes are medians of the paired percentages with 95% bootstrap intervals
from 10,000 resamples. Intervals crossing zero are inconclusive.

| Workload | Pairs | Wall ms | Paired wall change | CPU ms | Paired CPU change | Peak RSS MiB | Tree PSS MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| empty | 30 | 31.77 → 28.72 | -9.80% [-10.46, -9.22] | 31.62 → 28.58 | -9.82% [-10.65, -9.25] | 27.1 → 26.8 | — |
| declarations | 12 | 448.01 → 425.85 | -4.51% [-5.69, -3.79] | 446.49 → 425.02 | -4.44% [-5.64, -3.71] | 35.8 → 35.5 | — |
| large-list | 12 | 78.96 → 73.46 | -6.49% [-9.22, -5.74] | 78.78 → 73.17 | -6.77% [-7.97, -5.80] | 39.4 → 38.9 | — |
| stdlib | 8 | 5,390.02 → 7,066.93 | +31.11% [+30.21, +32.04] | 5,381.26 → 7,051.74 | +31.04% [+30.28, +31.79] | 211.3 → 211.3 | — |
| preso-lib | 10 | 2,891.17 → 3,312.15 | +14.32% [+13.71, +15.14] | 2,884.82 → 3,300.93 | +14.15% [+13.51, +15.08] | 283.7 → 278.2 | 321.0 → 315.5 |
| preso-demo | 10 | 2,927.68 → 2,436.73 | -16.55% [-17.45, -15.98] | 2,928.41 → 2,437.55 | -16.55% [-17.44, -15.93] | 308.2 → 301.7 | 342.6 → 336.7 |
| preso-creator | 10 | 1,033.40 → 634.44 | -38.73% [-39.33, -37.84] | 1,033.28 → 635.71 | -38.58% [-39.08, -38.26] | 207.5 → 199.1 | 245.2 → 236.7 |
| preso-player | 10 | 1,092.09 → 707.75 | -35.17% [-35.39, -34.76] | 1,093.16 → 708.81 | -35.13% [-35.35, -34.73] | 213.3 → 205.7 | 249.6 → 243.2 |
| preso-test | 10 | 1,398.35 → 1,129.12 | -19.43% [-19.72, -18.96] | 1,399.61 → 1,125.77 | -19.58% [-20.05, -19.02] | 227.9 → 222.5 | 264.6 → 254.6 |

Peak RSS is the maximum reported by `wait4` for a child, including the
largest child of a driver. Whole-tree PSS uses four separate pairs per
Preso workload sampled every 20 ms. Sampling can miss short peaks.

All five Preso workloads used less memory. The demo saved 491 ms between
the two medians. **Two builds regressed end to end.** The Preso library
took 14.32% longer and the standard library took 31.11% longer by paired
wall time. Both spent less time in frontend phases. Their additional
time was concentrated in bytecode optimization (BCO).

Three extra pairs per library with compiler phase tracing gave the
following medians in milliseconds. Program emission is separate from
the frontend total. The last column is a diagnostic control.

| Workload | Frontend phases | Program emission | BCO | BCO with fixed allocator thresholds |
| --- | ---: | ---: | ---: | ---: |
| Standard library | 1,890 → 1,820 | 139 → 148 | 3,050 → 4,990 | 3,070 → 3,060 |
| Preso library | 1,380 → 991 | 102 → 106 | 1,210 → 2,050 | 1,220 → 1,220 |

Both builds used byte-identical `libarkcompiler.so` and
`libarkbytecodeopt.so`. Before the stack fixes, syscall traces at
[e4ec3158b](https://github.com/arkts-dev/arkc-experiments/commit/e4ec3158b8c9aba0bd6875c597d65908aa6ecc65)
showed `brk` calls rising from 566 to 314,747 for the standard library
and from 453 to 144,955 for the Preso library. A CPU profile located
repeated allocation and release in the optimizer's graph checks.

For the last column I ran three more pairs with glibc's
`MALLOC_MMAP_THRESHOLD_` and `MALLOC_TRIM_THRESHOLD_` both set to 16 MiB
in the measured processes. The final compiler produced the same two
ABCs as with the defaults. This points to an interaction between earlier
allocation history and BCO. The frontend can change the allocator state
before BCO starts. The control does not isolate a particular allocation.
The regular measurements above use the defaults. Neither the allocator
configuration nor the optimizer was changed.

## Work on the Preso demo

The driver selected 15 source inputs alongside 841 other source modules,
two handwritten declaration programs and a synthetic root. Phase times
are medians from ten separate traces per compiler. Nested entries overlap
their parents. Both phase totals include input parsing. Only the current
compiler reports its duration separately.

| Timed scope | Reference ms | Current ms |
| --- | ---: | ---: |
| All phases including parsing | 1,440.00 | 937.00 |
| Input parsing | — | 344.00 |
| Top-level statements | 88.25 | 88.65 |
| Additional source parsing | — | 79.80 |
| Declaration preparation | — | 8.61 |
| Ambient declarations | 55.70 | — |
| Array syntax | 32.55 | — |
| Optional chains | 64.15 | — |
| Expression-bodied arrows | 56.65 | — |
| Interface properties | 38.60 | — |
| Initialized arrays | 33.40 | — |
| Combined syntax lowering | — | 78.65 |
| Scope construction | 68.45 | 71.00 |
| Enum declarations | 46.60 | 12.80 |
| Constant rewriting | 140.50 | — |
| String rewriting | 34.25 | — |
| Module ordering | — | 0.19 |
| Name resolution | 161.50 | 58.60 |
| Checking | 107.50 | 118.50 |
| Typed bodies | 84.30 | 86.50 |
| Object literals | 15.40 | 14.95 |
| Method bridges | 7.39 | 7.30 |
| Unboxing | 37.25 | 37.55 |
| Program emission | 83.65 | 84.90 |
| Binary generation | 1,340.00 | 1,360.00 |
| Bytecode optimization | 1,255.00 | 1,270.00 |

The 503 ms reduction in the demo's frontend includes a drop from
161.50 to 58.60 ms for name resolution. The six former syntax passes
together took 281.05 ms, compared with 78.65 ms for the shared walk and
its verification. That sum uses individual medians. Constant and string
rewriting had cost another 174.75 ms. The checker now spends 11.00 ms more,
scope construction 2.55 ms more and typed body construction 2.20 ms more.
Together those three phases now do some of the work that ran before binding.

Across all ten traces on each side, `@phases` reported 252 → 245 MB of
compiler heap allocations and 8 → 7 MB freed. Scope construction rose
from 27 to 29 MB allocated. The checker reported 7 MB and typed body
construction 27 MB in both builds. These rounded counters track the
compiler heap. They exclude standard container storage allocated outside
it. The process measurements above cover both.

### Structural checks

An instrumented build found 2,178 interface fields that also attached
their annotation to the field name. This repeated 6,004 node visits in
source dependencies. The parser now gives the annotation to the property
alone. The [parsed-tree test](../test/options/modules.py) observes this
before accessor generation can hide the problem.

Two demo runs checked the live child edges in each program at eight points
from the parsed hook to diagnostic finalization. Every edge led to a child
whose parent pointed back to the owner. Every child was visited once
within its program. The ordered sequences of 1,374,075 parent and child
pairs were identical across `ResolveIdentifiers` and again across
`CheckerPhase`. These checks cover structural edges exposed by `Iterate`.

| Live nodes | Before syntax lowering | Newly reachable | No longer reachable | At scope construction |
| --- | ---: | ---: | ---: | ---: |
| Input sources | 46,502 | 48 | 1 | 46,549 |
| Other source modules | 1,175,887 | 77,629 | 12,251 | 1,241,265 |
| Handwritten declarations | 578 | 16 | 4 | 590 |

The table measures changes in reachable addresses during syntax and default
parameter lowering. A newly reachable node can already have been allocated.
The synthetic root contributes another 11 nodes at scope construction.

### Work on source dependencies

The following counters use separate instrumented compilations. The
nearest enclosing field or variable initializer takes precedence over its
surrounding body. A function inside an initializer starts a new boundary.

| Operation | Declarations and other | Initializers | Function bodies |
| --- | ---: | ---: | ---: |
| Syntax callbacks | 399,031 | 134,922 | 641,934 |
| Live nodes before scopes | 433,866 | 142,888 | 664,511 |
| Binder reference requests | 287,186 | 27,451 | 891 |
| Semantic analyzer checks | 4,010 | 1 | 0 |
| Pending constant expressions | 4 | 7,441 | 20,564 |

* At the binding checkpoint, the same 8,359 import requests covered 2,480
  distinct program and name pairs. Lookup steps fell from 170,958 to
  55,174. Wildcard edges queued fell from 269,360 to 74,439. The cache
  lives for one import pass. Alias resolution, cycles, misses and
  validation of unused re-exports still run in their original contexts.
* The reference binder searched 838,557 nodes in skipped functions for
  local type declarations. None were present. The parser already rejects
  local interfaces and enums. The current binder declines 22,385 external
  bodies without a second recursive search. The counts measure different
  operations.
* Of 115,390 variable type queries for bindings declared in other source
  modules, 526 reached declaration resolution for 181 distinct bindings.
  The corresponding input counts were 6,665 queries and 24 resolutions for
  24 bindings. The unreachable-code diagnostic queue stayed empty in the
  demo. No deferred binary methods were involved in this source graph.
* The old constant pass visited 1,309,663 nodes across the compilation,
  built 208,235 graph entries and applied 1,517 replacements, 125 in inputs.
  The new checker attempted 351 operations in inputs and recorded 145
  facts including conversions and identifier reads. These counts describe
  different work. For other source modules it considered 28,009 candidates
  plus 21 dimensions. Of those candidates 2,412 had values. The largest
  temporary value table held 522 entries. Each module releases its table
  after validation.

Five additional instrumented demo runs separated execution and verification.
Syntax lowering took 51.80 ms and its independent postcondition took
26.46 ms. Source dependency scope work took 71.77 ms, including
32.46 ms inside functions. Import binding in these modules took
10.41 ms and reference traversal took 33.68 ms. Their pending
constant and dimension checks took 6.99 ms, excluding module
initialization checks. These component times overlap the phase totals.
The extra node and ownership counters were off.

A duplicate local declaration in an unused body still fails an import.
Dropping all body scopes loses that diagnostic. Restricting constant
validation to declarations also changes acceptance. See
[question 90](../../OPEN_LANGUAGE_QUESTIONS.md#90-which-errors-must-an-importer-report-in-an-unused-source-body).

### Why the remaining walks are separate

* Object literal lowering used 1.39 ms to scan emitted declarations
  for exported types. It processed 1,151 object literal sites recorded
  during body construction. Creating an implementation can introduce
  another body.
* Bridge selection collected 1,227 definitions in 1.35 ms. It needs
  the resulting class set and the selected virtual targets before it
  constructs adapters.
* Physical lowering normalized declarations in 4.26 ms and lowered
  blocks in 18.45 ms. It needs the adapter signatures. Source
  bodies are detached during normalization. Verification of 3,764 bodies
  took 10.70 ms. The visits have different inputs and dependencies.
  Combining them would require more scheduling state.

## Scaling fixtures

Five timed pairs per cell, one warm-up per compiler and size. Cells show
median wall milliseconds. Small effects in these short runs are descriptive.

| Fixture | 16 | 64 | 192 |
| --- | ---: | ---: | ---: |
| deep | 33.20 → 30.47 | 38.84 → 34.44 | 58.72 → 43.96 |
| wide | 33.64 → 30.61 | 38.64 → 35.08 | 55.18 → 46.12 |
| bodies | 33.63 → 30.31 | 34.57 → 31.42 | 37.02 → 33.31 |
| local | 31.99 → 30.63 | 33.19 → 31.59 | 36.31 → 33.76 |
| quiet | 34.20 → 30.97 | 37.22 → 33.33 | 44.39 → 38.06 |
| dense | 35.66 → 31.27 | 41.13 → 34.59 | 57.51 → 43.59 |
| chain | 39.60 → 36.61 | 42.55 → 39.67 | 55.13 → 51.31 |
| cycle | 32.04 → 28.89 | 32.45 → 29.51 | 34.11 → 30.43 |
| source | 33.69 → 30.60 | 34.12 → 31.28 | 34.24 → 30.90 |
| binary | 33.58 → 31.10 | 34.10 → 30.24 | 33.88 → 30.51 |

Deep and wide graphs import repeated aliases through wildcard re-exports.
The function fixtures include a valid nested namespace and a rejected
local interface. The syntax fixtures use eight dependencies with zero or
one optional chain per function. Constant chains, a cycle and source and
binary consumers exercise producer ownership. Compiler exits, diagnostics and the hashes of emitted files, including
producer ABCs, agreed in all 30 comparisons.

The long constant expression is a memory tradeoff. In seven additional
pairs the median peak RSS for 8,192 constant terms rose from 35,404 to
37,968 KiB. A separate trace placed the peak increase in checking.
The checker now sees the original chain and retains 8,191 operation
results. Previously the whole expression reached checking as one literal.
The compiler heap counter alone fell from 11 to 10 MB. It misses memory
outside that heap, including the checker’s standard containers. The two
outputs were byte-identical at 564 bytes.

With a parameter followed by 4,095 additions there were no constant
results to retain. The median peak fell from 38,428 to 33,644 KiB. The
572-byte ABC was byte-identical. Both measurements use the same stack
limit and compiler options as the corresponding reference run.

A separate parse-only stress case used 512 implicit enum members. Across
seven pairs the median peak fell from 120,612 to 26,968 KiB. The old parser
cloned the predecessor expression for every missing initializer.
