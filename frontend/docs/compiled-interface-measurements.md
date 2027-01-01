# Compiling against ETSD

The [interface changes](declaration-compilation.md#what-an-interface-preserves)
help most when a small client uses a small fraction of a large API.
Billboard compiled 1.245× faster and used 4.56 MiB less peak memory.
The UI framework took 12 ms longer in a 2.75 s build and produced a
1.68× larger interface. Its executable stayed byte-identical.

## Release O1

Linux x64, `85b2bcf05` → `146169ce9`. Both compilers used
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
| Empty file | 11.29 → 9.43 | 1.197× | 11 | 16.96 → 16.88 | 296 | — |
| ArkUI3 Billboard app | 60.75 → 48.79 | 1.245× | 11 | 34.65 → 30.09 | 21,504 | 248 → 344 |
| ArkUI3 Media demo | 56.81 → 48.48 | 1.172× | 11 | 31.45 → 28.84 | 23,768 | 1,008 → 1,396 |
| ArkUI3 Preso demo | 542.46 → 526.29 | 1.031× | 11 | 79.43 → 77.50 | 682,376 | 2,780 → 3,852 |
| ArkUI3 Chat app | 539.47 → 527.87 | 1.022× | 10 | 75.15 → 73.10 | 426,792 | 19,160 → 33,216 |
| ArkUI3 UI demo | 743.90 → 728.62 | 1.021× | 10 | 92.81 → 91.12 | 732,060 | 12,476 → 15,900 |
| ArkUI3 QR library | 324.33 → 322.98 | 1.004× | 8 | 36.81 → 36.04 | 118,156 | 17,160 → 25,752 |
| ArkUI3 graphics library | 457.36 → 452.69 | 1.010× | 10 | 56.20 → 55.50 | 359,292 | 253,968 → 290,372 |
| ArkUI3 UI framework | 2,750.15 → 2,762.39 | 0.996× | 3 | 206.48 → 206.07 | 1,686,812 | 362,936 → 611,168 |

Every ABC in the table matched byte for byte across both revisions
and all runs. The ETSD sizes include the ranges used for lookup and
the identities of forwarded declarations and overloads. The standard
library moved from a 1,234,308-byte executable with declarations to an
870,740-byte executable plus a 390,880-byte interface. Distributing both
costs 27,312 more bytes. Only the executable is needed at runtime.

The UI framework has 249 modules in both builds. Its declaration text
grew from 348,991 to 384,778 bytes, in part because wildcard exports now
list the selected names. The remaining bytes grew from 13,945 to 226,390.
The new index contains 1,296 declaration ranges and 2,456 re-exports,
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
standard library. Modules also have a root for their imports, export
clauses, namespace containers and declarations outside the index.

| Client | Parsed units | Bytes in those units | Pending entries | Identifiers in all trees |
| --- | ---: | ---: | ---: | ---: |
| Empty file | 90 | 55,663 | 480 | 4,241 → 6,615 |
| Billboard | 239 | 126,438 | 3,303 | 31,614 → 23,385 |
| Chat | 631 | 277,759 | 3,135 | 75,756 → 67,467 |
| UI framework | 460 | 300,205 | 776 | 194,047 → 192,560 |

The empty file still needs compiler built-ins. Loading a class now parses
its members in full, which explains the higher identifier count. Parsing
also happens during name resolution. In three profiled runs, median
`ParseSources` time fell from 1.86 to 0.15 ms while `ResolveIdentifiers`
rose from 0.32 to 1.96 ms. Timing just the parser overstates the saving.

## Growth of an unused namespace

Compile a library exporting `namespace Nested` with `ready(): int` and
zero to 4,000 exported classes. Each class has an integer field and
a method taking and returning an integer. Rebuild the library for each
size, then time only a client that calls `console.log(library.Nested.ready())`.
Use the same settings and paired runs as above.

| Unused classes | Wall time, ms | Peak RSS, MiB | Class definitions in client trees | Library ETSD, bytes |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 11.77 → 10.03 | 17.13 → 17.04 | 216 → 90 | 160 → 236 |
| 100 | 13.81 → 10.99 | 17.15 → 17.05 | 316 → 90 | 9,752 → 14,236 |
| 1,000 | 13.93 → 10.27 | 17.30 → 17.08 | 1,216 → 90 | 97,052 → 141,136 |
| 4,000 | 19.96 → 11.06 | 19.54 → 17.29 | 4,216 → 90 | 391,052 → 567,136 |

The consumer parsed 94 units with 1,052 method definitions and 6,878
identifiers across all its trees at every size. Every client ABC matched.
Reading and validating the interface and indexing names still cost time
and memory. At 4,000 classes, the new compiler added 1.03 ms and 0.25 MiB
over its own zero-class baseline.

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
