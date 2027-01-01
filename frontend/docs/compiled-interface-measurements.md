# Compiling against ETSD

The [interface changes](declaration-compilation.md#what-an-interface-preserves)
help most when a small client uses a small fraction of a large API.
Billboard compiled 1.345× faster and used 5.72 MiB less peak memory.
The UI framework took 2.77 s on both compilers and produced a
1.78× larger interface. Its executable stayed byte-identical.

## Release O1

Linux x64, `85b2bcf05` → `d420c9e55`. Both compilers used
`--opt-level=1 --thread=0`. Each built its own standard library and
dependency graph before timing. The ArkUI3 inputs came from the same
45 build targets, including their dependencies. Each measurement covers
one compiler invocation, including optimization and output. It excludes
building dependencies, invoking Ninja and linking the application.

Each cell gives the median of 11 paired runs after one warm-up pair.
Order alternated. The launcher used elapsed time and the compiler child's
peak RSS from `wait4`. The time ratio divides the old median by the new
one. Wins count pairs in which the new compiler finished sooner.

| Target | Wall time, ms | Ratio | Wins | Peak RSS, MiB | ABC, bytes | ETSD, bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty file | 11.15 → 9.43 | 1.182× | 11 | 16.91 → 16.88 | 296 | — |
| ArkUI3 Billboard app | 60.85 → 45.23 | 1.345× | 11 | 34.65 → 28.93 | 21,504 | 248 → 344 |
| ArkUI3 Media demo | 56.76 → 45.60 | 1.245× | 11 | 31.59 → 27.80 | 23,768 | 1,008 → 1,592 |
| ArkUI3 Preso demo | 542.42 → 528.26 | 1.027× | 11 | 79.51 → 76.34 | 682,376 | 2,780 → 4,248 |
| ArkUI3 Chat app | 540.09 → 522.96 | 1.033× | 11 | 75.18 → 71.82 | 426,792 | 19,160 → 35,900 |
| ArkUI3 UI demo | 743.88 → 729.55 | 1.020× | 7 | 92.85 → 90.25 | 732,060 | 12,476 → 17,884 |
| ArkUI3 QR library | 324.77 → 325.25 | 0.998× | 4 | 36.65 → 36.06 | 118,156 | 17,160 → 27,028 |
| ArkUI3 graphics library | 457.44 → 455.29 | 1.005× | 7 | 56.11 → 55.56 | 359,292 | 253,968 → 304,804 |
| ArkUI3 UI framework | 2,768.31 → 2,768.32 | 1.000× | 6 | 206.57 → 205.70 | 1,686,812 | 362,936 → 647,500 |

The ABCs for all 45 targets in the dependency graph matched byte for
byte across revisions. All 198 timed outputs matched their counterparts.
The ETSD sizes include the ranges used for lookup and
the identities of forwarded declarations and overloads. The standard
library moved from a 1,234,308-byte executable with declarations to an
870,740-byte executable plus a 388,136-byte interface. Distributing both
costs 24,568 more bytes. Only the executable is needed at runtime.

The UI framework has 249 modules in both builds. Its declaration text
grew from 348,991 to 384,778 bytes, in part because wildcard exports now
list the selected names. The remaining bytes grew from 13,945 to 262,722.
The index contains 1,299 declaration ranges, 903 imports and 2,456 re-exports,
1,180 of them in `arktsx.ui.index`. The 1,156 signature references share
430 distinct strings containing 77,066 bytes.

A separate check copied only the interfaces to a fresh dependency tree,
repointed the configs and traced `open`, `openat` and `openat2` in the
compiler and its children. Each invocation opened between one and 29
ETSD files. None opened an ABC for reading. All nine outputs matched the
timed runs. Handwritten platform declarations were still available.

## What the parser did

Separate runs with `--dump-perf-metrics` provide the counts below.
Each parsed unit holds a complete declaration or overload group.
Pending entries have a name and a text range. The counts include the
standard library. The node counts include module requests and all loaded
declaration units. A namespace and its children load independently.

| Client | Parsed units | Bytes in those units | Pending entries | Identifiers in all trees |
| --- | ---: | ---: | ---: | ---: |
| Empty file | 93 | 56,121 | 466 | 4,241 → 6,603 |
| Billboard | 244 | 127,225 | 3,301 | 31,614 → 16,965 |
| Chat | 637 | 279,038 | 3,132 | 75,756 → 60,603 |
| UI framework | 466 | 301,275 | 768 | 194,047 → 191,197 |

The empty file still needs compiler built-ins. Loading a class now parses
its members in full, which explains the higher identifier count. Parsing
also happens during name resolution. In three profiled runs, median
`ParseSources` time fell from 1.74 to 0.10 ms while `ResolveIdentifiers`
rose from 0.31 to 1.89 ms. Timing just the parser overstates the saving.

## Growth of an unused namespace

Compile a library exporting `namespace Nested` with `ready(): int` and
zero to 4,000 exported classes. Each class has an integer field and
a method taking and returning an integer. Rebuild the library for each
size, then time only a client that calls `console.log(library.Nested.ready())`.
Use the same settings and paired runs as above.

| Unused classes | Wall time, ms | Peak RSS, MiB | Class definitions in client trees | Library ETSD, bytes |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 11.55 → 9.86 | 17.03 → 17.06 | 216 → 80 | 160 → 292 |
| 100 | 11.89 → 9.88 | 17.14 → 17.05 | 316 → 80 | 9,752 → 14,292 |
| 1,000 | 13.51 → 10.13 | 17.25 → 17.08 | 1,216 → 80 | 97,052 → 141,192 |
| 4,000 | 19.92 → 11.05 | 19.51 → 17.31 | 4,216 → 80 | 391,052 → 567,192 |

The consumer parsed 98 units with 1,052 method definitions and 6,866
identifiers across all its trees at every size. Every client ABC matched.
Reading and validating the interface and indexing names still cost time
and memory. At 4,000 classes, the new compiler added 1.20 ms and 0.25 MiB
over its own zero-class baseline.

## Imports and re-exports

This comparison starts at `146169ce9`, which already used ETSD and loaded
individual declarations. The client compiled `export default (api.get().n)`.
One library re-exported its provider with `export *`. The other imported
types under aliases in a single clause and used each in a public return
type. The client never referenced the extra names.

| Extra names | Wall time, ms | Peak RSS, MiB | Identifiers | API ETSD, bytes |
| --- | ---: | ---: | ---: | ---: |
| 4,000 wildcard exports | 13.62 → 11.52 | 17.37 → 17.33 | 10,638 → 6,624 | 195,184 → 211,216 |
| 4,000 named imports | 16.45 → 13.04 | 18.42 → 17.90 | 14,637 → 6,624 | 403,768 → 607,432 |

Both clients were faster in all 11 pairs at 4,000 names. Within each
case the ABC matched across revisions and all sizes. Every AST node
count stayed constant at zero, 150 and 4,000 extra names on the new
compiler. Each separate clause still needs its own module request.
At zero extra names the new compiler used about 0.5 MiB more peak RSS.

Across the standard library and 45 ArkUI3 targets, indexing 4,963 forwarded
names added 28,552 bytes. Indexing 2,763 named imports added 79,000 more.
An independent comparison against the printed declarations checked all
2,855 clause offsets, names and aliases. The 1,074 module texts matched
the build before these two index changes.

## FastVerify interpreter checks

The [stackless interpreter workflow](../../README.md#frontend-cleanup-batches)
ran with JIT and OSR disabled. The table includes ignored tests that passed
in the pass column. Exclusions were never executed.

| Suite | Listed | Passed | Known failures | New failures | Excluded |
| --- | ---: | ---: | ---: | ---: | ---: |
| Parser | 619 | 618 | 1 | 0 | 0 |
| AST diagnostics | 2,841 | 2,809 | 32 | 0 | 0 |
| Runtime | 2,256 | 2,192 | 42 | 0 | 22 |
| Functional | 2,965 | 2,731 | 168 | 0 | 66 |
| Warnings | 24 | 24 | 0 | 0 | 0 |
| Common | 231 | 221 | 7 | 0 | 3 |
| SDK | 130 | 130 | 0 | 0 | 0 |
| Source dumper | 3,353 | 3,327 | 26 | 0 | 0 |
| CTS 7.0 at O0 | 31,700 | 26,618 | 4,778 | 0 | 304 |
| **Total** | **44,119** | **38,670** | **5,054** | **0** | **395** |

All 43,724 executed cases matched their individual outcomes on the
previous ETSD compiler, `146169ce9`.

The first CTS run exposed a call to the unexported
`arktest.failingAssertion` in a helper that the character comparison
test never ran. The test now exercises its four original comparisons,
checks `undefined` and uses `arktest.expectThrow` to check casts of
`null` and a boxed integer. All seven cases passed at O0 and O1.

Of the passes, 419 were on ignore lists. The count increased by 40.
All 40 were CTS build-system cases under `24.build_system/binary-metadata`.
Those fixtures now compile clients against ETSD. The legacy fixture name
does not imply coverage of embedded metadata. No ignore lists changed.

The separate native run passed 431 frontend tests in 21 executables,
compiler option tests, plugin ABI checks and the runtime dependency check.
The [interface tests](../test/options/interfaces.py) also remove the producer
source and ABC, compile a client from ETSD, then restore the executable
to test dispatch through a generic interface at O0 and O1. A separate
case checks that multibyte names leave both the printed declaration and
diagnostic columns intact.

Nine additional graphs tested cycles of 6, 24 and 96 forwarding modules.
Each module used `export *` on its successor and two other modules chosen
at random. Three modules each re-exported a different library function.
One simultaneous build and three interface-only builds with shuffled
source order produced identical ETSD for each graph. A client compiled
without the executable, then called all three functions through every
module in the cycle under the interpreter.

## ArkUI3

The clean SDK 0.4.13 build passed **185 of 185 targets in 54 packages**.
These included 37 test runs, 32 test apps and the binary memo fixture.
No live provider keys were supplied. The Ark executable was unchanged.

The first two runs passed 184 targets. The Node inspector lost the
promise it was awaiting in the CDP test. The same failure occurred
three times in 144 evaluations with Node alone. The fixture now retains
the promise in the debuggee until evaluation returns, checks for 99
and clears the reference. All 19 CDP tests passed five times in a row
before the clean run.

The [incremental test](../../runtime/tests/arkui3/test-declarations.cjs)
initially expected the forwarding interface to stay identical after a
return type change. Decoding the two files showed that only the published
return type had changed. The test now checks that change and separately
requires an unchanged forwarding interface after an edit to a class
field type. Both edits must rebuild the client. Five fresh runs passed
with the direct compiler command and the response-file driver.
