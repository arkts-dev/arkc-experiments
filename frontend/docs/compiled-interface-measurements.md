# Compiling against ETSD

The [interface changes](declaration-compilation.md#what-an-interface-preserves)
help most when a small client uses a small fraction of a large API.
Billboard compiled 1.369× faster and used 5.83 MiB less peak memory.
Preso and Chat each saved about 20 ms. QR and the UI framework showed
little change in elapsed time. The UI framework produced a 1.77× larger
interface. Publishing the HTTP client's platform API cost 13.64 ms more.

## Release O1

Linux x64, `85b2bcf05` → `0b62719d0`. Both compilers used
`--opt-level=1 --thread=0`. Each built its own standard library and
dependency graph before timing. The ArkUI3 inputs came from the same
46 build targets, including their dependencies. Each table row covers
one compiler invocation, including optimization and output. It excludes
building dependencies, invoking Ninja and linking the application.

Each cell gives the median of 11 paired runs after one warm-up pair.
Order alternated. The launcher used elapsed time and the compiler child's
peak RSS from `wait4`. The time ratio divides the old median by the new
one. Wins count pairs in which the new compiler finished sooner.

| Target | Wall time, ms | Ratio | Wins | Peak RSS, MiB | ABC, bytes | ETSD, bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty file | 11.20 → 9.33 | 1.200× | 11 | 16.86 → 16.88 | 296 | — |
| ArkUI3 Billboard app | 60.92 → 44.52 | 1.369× | 11 | 34.61 → 28.78 | 21,504 | 248 → 344 |
| ArkUI3 Media demo | 57.50 → 44.76 | 1.285× | 11 | 31.54 → 27.66 | 23,768 → 23,716 | 1,008 → 1,580 |
| ArkUI3 Preso demo | 545.04 → 525.59 | 1.037× | 11 | 79.48 → 76.11 | 682,376 | 2,780 → 4,220 |
| ArkUI3 Chat app | 541.55 → 520.53 | 1.040× | 11 | 75.18 → 71.60 | 426,792 | 19,160 → 35,700 |
| ArkUI3 UI demo | 749.90 → 722.47 | 1.038× | 11 | 92.86 → 90.06 | 732,060 → 732,036 | 12,476 → 17,676 |
| ArkUI3 QR library | 324.34 → 323.80 | 1.002× | 7 | 36.71 → 36.04 | 118,156 | 17,160 → 26,832 |
| ArkUI3 graphics library | 460.47 → 454.20 | 1.014× | 8 | 56.10 → 55.45 | 359,292 | 253,968 → 301,568 |
| ArkUI3 UI framework | 2,748.14 → 2,751.74 | 0.999× | 6 | 206.54 → 205.52 | 1,686,812 → 1,686,724 | 362,936 → 643,948 |

The HTTP client library is a separate producer. Six of these workloads
previously read its sources because the common executable omits platform
implementations. The [driver](../../runtime/tests/arkui3/compiler-driver.js)
now publishes all eight modules with a second, interface-only invocation.
Across 11 pairs the median sum of compiler times rose from 25.24 to
38.88 ms. The interface-only pass took 17.0 ms. Peak RSS fell from
18.53 to 18.02 MiB and the interface grew from 4,708 to 10,096 bytes.

Of 46 ABCs, 38 matched byte for byte. In the other eight, verbose
disassembly differed only in line tables for 121 generated object-literal
methods. The old compiler could attribute a getter to a line in the
dependency declaration if the byte offsets happened to overlap.
The [regression test](../test/options/interfaces.py) changes only the
spacing inside a literal and checks that the two client ABCs match.

The standard library moved from a 1,234,308-byte executable with declarations
to an 870,740-byte executable plus a 385,512-byte interface. Distributing
both costs 21,944 more bytes. Only the executable is needed at runtime.

The UI framework has 249 modules in both builds. Its declaration text
grew from 348,991 to 381,185 bytes, in part because wildcard exports now
list the selected names. The remaining bytes grew from 13,945 to 262,763.
The index contains 1,299 declaration ranges, 903 imports and 2,456 re-exports,
1,180 of them in `arktsx.ui.index`. The 1,156 signature references share
430 distinct strings containing 77,066 bytes.

A separate check copied only the interfaces to a fresh dependency tree,
repointed the configs and traced `open`, `openat` and `openat2` in the
compiler and its children. Each invocation opened between one and 30
ETSD files. None read a dependency ABC or a source file outside the
listed inputs. All nine outputs matched the timed runs.
This result covers ETSD inputs. Legacy ABC configurations and the
experimental metadata flags can still open executable files.

## What the parser did

Separate runs with `--dump-perf-metrics` provide the counts below.
Each parsed unit holds a complete declaration or overload group.
Pending entries have a name and a text range. The counts include the
standard library. The node counts include module requests and all loaded
declaration units. A namespace and its children load independently.

| Client | Parsed units | Bytes in those units | Pending entries | Identifiers in all trees |
| --- | ---: | ---: | ---: | ---: |
| Empty file | 93 | 55,350 | 466 | 4,241 → 6,603 |
| Billboard | 247 | 128,548 | 3,315 | 31,614 → 16,314 |
| Chat | 641 | 279,474 | 3,145 | 75,756 → 59,966 |
| UI framework | 470 | 301,327 | 781 | 194,047 → 190,560 |

The empty file still needs compiler built-ins. Loading a class now parses
its members in full, which explains the higher identifier count. Parsing
also happens during name resolution. In three profiled runs, median
`ParseSources` time fell from 1.72 to 0.09 ms while `ResolveIdentifiers`
rose from 0.31 to 1.87 ms. Timing just the parser overstates the saving.

## Growth of an unused namespace

Compile a library exporting `namespace Nested` with `ready(): int` and
zero to 4,000 exported classes. Each class has an integer field and
a method taking and returning an integer. Rebuild the library for each
size, then time only a client that calls `console.log(library.Nested.ready())`.
Use the same settings and paired runs as above.

| Unused classes | Wall time, ms | Peak RSS, MiB | Class definitions in client trees | Library ETSD, bytes |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 11.59 → 9.84 | 17.02 → 17.02 | 216 → 80 | 160 → 288 |
| 100 | 11.73 → 9.89 | 17.02 → 17.08 | 316 → 80 | 9,752 → 13,988 |
| 1,000 | 13.86 → 10.31 | 17.25 → 17.09 | 1,216 → 80 | 97,052 → 138,188 |
| 4,000 | 19.98 → 10.97 | 19.49 → 17.33 | 4,216 → 80 | 391,052 → 555,188 |

The consumer parsed 98 units with 1,052 method definitions and 6,866
identifiers across all its trees at every size. Every client ABC matched.
Reading and validating the interface and indexing names still cost time
and memory. At 4,000 classes, the new compiler added 1.13 ms and 0.30 MiB
over its own zero-class baseline.

## Imports and re-exports

This comparison starts at `146169ce9`, which already used ETSD and loaded
individual declarations. The client compiled `export default (api.get().n)`.
One library re-exported its provider with `export *`. The other imported
types under aliases in a single clause and used each in a public return
type. The client never referenced the extra names.

| Extra names | Wall time, ms | Peak RSS, MiB | Identifiers | API ETSD, bytes |
| --- | ---: | ---: | ---: | ---: |
| 4,000 wildcard exports | 13.71 → 11.54 | 17.32 → 17.29 | 10,638 → 6,624 | 195,184 → 211,216 |
| 4,000 named imports | 16.37 → 12.97 | 18.36 → 17.95 | 14,637 → 6,624 | 403,768 → 603,428 |

Both clients were faster in all 11 pairs at 4,000 names. Within each
case the ABC matched across revisions and all sizes. Every AST node
count stayed constant at zero, 150 and 4,000 extra names on the new
compiler. Each separate clause still needs its own module request.
At zero extra names the new compiler used about 0.6 MiB more peak RSS.

Across the standard library and 46 ArkUI3 targets, 2,344,976 bytes of
ETSD cover 1,082 modules, 4,668 declaration ranges and 2,874 clauses.
All 4,984 forwarded names and 2,782 imports matched the spellings and
aliases in the text. Four additional re-exports use local export lists.

## Recompiling the declarations

For each ArkUI3 target, a separate check extracted the declaration text
from ETSD into a tree of `.d.ets` files. It preserved the package paths,
dependency interfaces and memo plugin settings. Compiling these 1,071
modules with `--declarations-only` reproduced all 46 ETSD files byte
for byte. The 11 standard-library modules passed a separate syntax
check with `--parse-only`.

The extraction check used ordinary warning settings. Rechecking the
printed text produced 632 warnings for optional interface properties and
nine for definite assignment. The declarations omit source suppression
comments. Rebuilding the extracted HTTP client declarations with
`--warnings-as-errors=true` failed and produced no output. The SDK builds
the original sources with warnings as errors.

The [regression tests](../test/options/interfaces.py) cover three
failures found by recompiling the declarations.

* The printer omitted the braces of an empty class or namespace. A class
  with only a private constructor also has an empty public declaration.
* In the UI framework, `theme.d.ets` requests `"./ohos-theme.ets"`. The
  resolver now finds the corresponding declaration when the source is absent.
* The HTTP client lost `default` on `shutdown()`. The printer now preserves
  the modifier when a declaration has no body. A client test calls an
  inherited default and its override through a generic interface at O0 and O1.

The producer and client still need matching memo plugin settings.
Omitting the plugin during the Preso library check led to 13 missing
overload diagnostics. Enabling it restored the published signatures.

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

The same tests compare ETSD from a full build, an interface-only build
and a rebuild of the printed declarations across 15 serialization and
import fixtures. Three supplied import clients also run against their
original executables at O0 and O1.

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

A separate check replayed all 157 generated SDK configurations at
`407bcbb07`. It redirected 2,450 dependency entries and the standard
library to a directory containing only ETSD files. The 159 compiler
invocations included two extra passes for the platform declarations.
File-open traces showed no dependency ABC reads and no source reads
outside each producer's inputs. All 157 executables and 157 interfaces
matched the clean build byte for byte. All 46 interfaces used for the
Release benchmarks matched their FastVerify counterparts.

The previous clean build also passed. Tracing that build showed five
common HTTP sources being read by the Linux implementation. Switching
to the common interface and importing the defining modules directly
left every executable identical. The only ETSD change was to two import
paths in the Linux HTTP library.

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
The platform cases also change a header outside the executable's import
graph. Its ETSD must change, the client executable must stay identical
and a subsequent build must have no work to do.
