# Frontend memory audit

The [follow-up audit](empty-and-billboard.md) measures the subsequent
import, emitter, scope and type changes against this version.

The largest saving on the UI framework came from sizing immutable TIR
values by operation. In a project build the main defect was retaining
declaration text across independent inputs.

## Release measurements

The [baseline](https://github.com/arkts-dev/arkc-experiments/commit/89968d9fabfae201c66be5e68e640401ed3d8372)
and [revised compiler](https://github.com/arkts-dev/arkc-experiments/commit/b170f460dec539085333861bc99520f82a32b116)
ran on Linux x86-64 in Release mode with BCO O1 and `--thread=0`.
Each row shows medians of seven alternating pairs after one warm-up pair.
Each compiler ran in a fresh process with the same source, dependencies,
plugin settings and output paths. Elapsed time and peak RSS include
binary generation and O1. Linux `wait4` supplied peak RSS. Store counts
come from separate runs with [memory reporting](memory.md) enabled.

| Input | Before ms | After ms | Before MiB | After MiB | RSS before / after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty file | 21.6 | 21.9 | 24.45 | 23.84 | 1.03× |
| ArkUI3 Billboard demo | 101.1 | 101.2 | 60.77 | 58.43 | 1.04× |
| ArkUI3 Media demo | 88.4 | 90.4 | 53.50 | 51.52 | 1.04× |
| ArkUI3 Preso demo | 567.4 | 576.5 | 115.12 | 106.83 | 1.08× |
| ArkUI3 Chat app | 566.0 | 577.8 | 111.04 | 103.97 | 1.07× |
| ArkUI3 UI demo | 765.3 | 763.0 | 128.25 | 119.74 | 1.07× |
| ArkUI3 QR library | 330.7 | 335.1 | 48.44 | 45.00 | 1.08× |
| ArkUI3 Graphics library | 461.5 | 464.7 | 72.09 | 66.92 | 1.08× |
| ArkUI3 UI framework | 2740.7 | 2793.4 | 256.54 | 230.64 | 1.11× |

Peak memory fell on every target. Most median times increased. For the
UI framework the difference between medians was 53 ms. Individual paired
differences ranged from 35 ms faster to 105 ms slower. All eight ArkUI3
ABCs and declaration indexes matched the originals byte for byte, including
a separate run of the new compiler with `--thread=3`.

## Where memory went

* **Declaration buffers.** In a synthetic project with 32 independent roots
  exporting one function each, the compiler held ten standard declarations
  per root. The session retained 11,584,662 bytes of text. It now holds
  1,654 bytes at the last root. Each compilation keeps its own borrowed
  buffers alive through program destruction. Peak RSS fell from 37.14 to
  25.71 MiB (1.44×) in five paired runs. All 32 ABCs matched. This was
  retention until compiler destruction, invisible to a leak check.
* **Syntax.** Billboard has 300,021 reachable AST nodes, 19.73 MiB of
  node objects and only 0.11 MiB of TIR values. The empty input still
  reaches 94,615 nodes including standard declarations. The compact
  range reduced the inline fields from 20 bytes to 12. Field placement
  saved a further eight bytes on each member expression and function.
  Two flat arrays replaced one growable vector per line. Columns now
  count UTF-8 code points within runs of equal width. A diagnostic and
  an optimized ABC now report line 70,000 where both previously
  reported 65,536.
* **Typed bodies.** On the UI framework, 309,169 immutable values occupied
  30.66 MiB at 104 bytes each. A 16-byte header followed by the concrete
  operation reduced this to 17.87 MiB (1.72×). Both counts exclude separate
  operand arrays. The type snapshot and exhaustive visitors are preserved.
* **Relations.** Canonicalizing identity pairs cut the UI framework's
  completed entries from 52,056 to 26,028. Assignment and subtyping remain
  directed. Each relation owns its hash tables so resizing releases old
  buckets. The cache changes alone saved 1.83 MiB of peak RSS.
  Keys remain full pointers because the checker can compare temporary
  types outside the arena.
* **Assembly.** The UI framework emitted 417,676 instructions at 56 bytes
  each. Sharing unlabelled single-ID storage reduced 114,363 uses to
  18,137 stored strings. Their text occupied 1,402,841 bytes instead of
  5,804,411. In isolation, sharing saved 6.80 MiB of peak RSS and added
  27 ms to a 2.72 s compile. Mutating a shared instruction detaches its
  names. Rebuild C++ users of the assembler because ownership changed.

## What transfers from other compilers

[rustc's dropless arena](https://github.com/rust-lang/rust/blob/17da35858678ce18355e8833b330ce02b63b87cf/compiler/rustc_arena/src/lib.rs#L448-L484)
checks whether a value needs destruction. ArkC's `New` relies on a
programmer to distinguish arena-only objects from resource owners.
`NewOwned` provides explicit destruction for the latter. The compiler
destroys the context and its programs before releasing the heap.

On the original UI framework build, alignment accounted for 0.15 MiB
of a 152.87 MiB arena. Keep the bump allocator. Its 32 GiB reservation
is virtual. The Linux backend enables pages in 256 KiB increments.
After the changes the arena used 130.03 MiB at the end of emission.

[rustc spans](https://github.com/rust-lang/rust/blob/17da35858678ce18355e8833b330ce02b63b87cf/compiler/rustc_span/src/span_encoding.rs#L16-L32)
use eight bytes with a fallback. At this revision ArkC's 12-byte range
preserved a program reference and provided direct access to both lines.
The [subsequent layout](memory.md) uses six bytes of source data per node.

[rustc symbols](https://github.com/rust-lang/rust/blob/17da35858678ce18355e8833b330ce02b63b87cf/compiler/rustc_span/src/symbol.rs#L2759-L2772)
carry an index through hashing and equality. An AST-only interning prototype
reduced identifiers from 64 to 56 bytes but still converted names to views
for binding. It saved 1.19 MiB on the UI framework. On Billboard it saved
0.44 MiB and cost 3.3 ms. On Media it saved 0.43 MiB and cost 4.6 ms.
The prototype stayed out of the compiler. Test symbols through binder
lookup before revisiting this choice. Keep spelling, source position
and binding identity separate.

Carbon records [used and reserved bytes by store](https://github.com/carbon-language/carbon-lang/blob/cb746fefa4ea1601ec1916cc3d0c294b3cbdc79a/toolchain/base/mem_usage.h#L20-L72).
ArkC now does this for the major frontend stores. Carbon's
[16-byte SemIR instruction](https://github.com/carbon-language/carbon-lang/blob/cb746fefa4ea1601ec1916cc3d0c294b3cbdc79a/toolchain/sem_ir/inst.h#L339-L358)
stores the kind, type and two operands. [Locations live separately](https://github.com/carbon-language/carbon-lang/blob/cb746fefa4ea1601ec1916cc3d0c294b3cbdc79a/toolchain/sem_ir/inst.h#L613-L656).
ArkC already uses four-byte arena links on these builds. A four-byte ID takes
the same space. For the next experiment, Carbon's
[chunked arrays](https://github.com/carbon-language/carbon-lang/blob/cb746fefa4ea1601ec1916cc3d0c294b3cbdc79a/toolchain/base/value_store.h#L544-L555)
offer a way to grow a store while keeping addresses stable and avoiding
obsolete backing arrays in a bump allocator.

## Can physical TIR be freed one function at a time?

[rustc drops temporary THIR per body](https://rustc-dev-guide.rust-lang.org/thir.html).
To estimate the opportunity in ArkC, a probe counted new value bytes around
each physical lowering. A separate traversal followed final body operands
and recorded which values already existed before that lowering.

| Input | Bodies | New physical values | New MiB | Largest body KiB | Earlier values reused |
| --- | ---: | ---: | ---: | ---: | ---: |
| Preso | 3,982 | 26,859 | 1.88 | 45.1 | 27,154 |
| Chat | 2,857 | 22,261 | 1.50 | 34.8 | 17,180 |
| UI framework | 12,883 | 116,485 | 7.60 | 47.6 | 67,995 |

These sizes cover value objects only. Peak RSS also depends on which
other allocations overlap with them. Releasing the checked graph at
publication would invalidate live operands.
The next experiment should allocate only new physical operations and their
local lists in storage that can be released after instruction selection.
Keep entry metadata for record emission and source origins through parallel
encoding. The [current readers](memory.md#physical-body-lifetime) still
require those references. This audit leaves the production lifetime unchanged.

## Verification

FastVerify ran the native frontend and assembler tests, the plugin ABI
and runtime dependency checks, the interpreter targets and the nine runner
suites including CTS 7.0. Across 44,119 listed cases, 38,251 passed and
379 marked as ignored also passed. There were 5,094 known failures, 395
exclusions and zero new failures. All 31,396 executed CTS outcomes matched
the baseline individually. The clean ArkUI3 run passed all 185 checks
across 54 packages, including the native memo plugin and headless tests.

Valgrind Memcheck found no lost blocks or memory errors on the 32-root
build, a closure example or a type error. The process logger retained
48 reachable bytes. An isolated 120,000-instruction test exercised ID
ownership, cloning, moves, mutation and labels under ASan, LSan and UBSan
in both assembler layouts.
