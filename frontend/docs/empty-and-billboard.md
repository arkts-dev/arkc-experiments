# Where the memory goes when compiling an empty ArkTS file

See [parsing and binding checked dependencies](#parsing-and-binding-checked-dependencies)
for the latest import counts, [binding imported types on first use](#binding-imported-types-on-first-use)
for scope counts, [compact AST measurements](#compact-ast-measurements)
for node sizes and the [Release comparison](#release-comparison) for the
effect of compact nodes on time and peak RSS. The original measurements
below describe revision `2bd08b2ec`.

A zero-byte file produces one instruction. Its own AST has nine nodes
(760 bytes). The compiler also builds 94,606 nodes from the declarations
of ten imported modules. The final arena holds 7.53 MiB. File-backed code
and data account for most of the remaining resident pages.

## Release measurements

Compared with [8a47ddbb6](https://github.com/arkts-dev/arkc-experiments/commit/8a47ddbb6),
the end of the [previous audit](memory-audit.md). Linux x86-64, Release,
BCO O1, `--thread=0`. Each cell is the median of seven fresh processes
after a warm-up pair. The two compilers alternated order on the same
inputs, dependencies and output paths. Wall time includes startup, ABC
generation, optimization and exit. Peak RSS comes from `wait4`.

| Input | Before ms | After ms | Before MiB | After MiB | RSS before / after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty file | 21.91 | 21.90 | 23.87 | 22.41 | 1.06× |
| ArkUI3 Billboard demo | 100.50 | 101.25 | 58.39 | 53.50 | 1.09× |
| ArkUI3 Media demo | 89.35 | 90.81 | 51.52 | 47.08 | 1.09× |
| ArkUI3 Preso demo | 581.91 | 574.36 | 106.77 | 96.88 | 1.10× |
| ArkUI3 Chat app | 575.00 | 568.53 | 103.95 | 93.54 | 1.11× |
| ArkUI3 UI demo | 756.57 | 758.98 | 119.71 | 108.27 | 1.11× |
| ArkUI3 QR library | 335.32 | 333.91 | 44.95 | 43.15 | 1.04× |
| ArkUI3 Graphics library | 467.48 | 466.67 | 66.83 | 63.01 | 1.06× |
| ArkUI3 UI framework | 2756.36 | 2744.57 | 230.54 | 217.75 | 1.06× |

Peak RSS fell across the table. Time varied. Billboard's paired differences
ranged from 2.78 ms faster to 3.42 ms slower. Media was slower in all seven
pairs and Preso was faster in all seven. A repeat rotated the baseline,
two intermediate compilers and the final compiler for 20 rounds.
Media was slower in ten rounds. The median paired time changes were
+0.04 ms for Media, −0.20 ms for the empty file and −0.17 ms for Billboard.
There is no consistent speedup on those three. All nine ABCs and all eight ArkUI3
declaration indexes matched byte for byte. The ArkUI3 outputs also matched
in a separate run with `--thread=3`.

## What becomes resident

These are simultaneous readings from `/proc/self/smaps` in separate
instrumented runs, at the largest phase boundaries observed. Sampling and
the probe itself affect RSS. The table above gives the uninstrumented peaks.

| Resident pages, MiB | Empty at emission | Billboard just before closing imported ABCs |
| --- | ---: | ---: |
| Frontend arena | 7.52 | 29.98 |
| Frontend shared libraries | 5.45 | 5.26 |
| Other file mappings, including compiler, assembler and system libraries | 9.26 | 12.80 |
| Imported ABCs | 0 | 3.62 |
| Other anonymous pages, heap and stacks | 0.63 | 2.18 |
| Total | 22.86 | 53.84 |

About 15 MiB remains resident in the empty process immediately after arena
destruction. Code pages can be shared across processes. RSS measures
resident pages, so attributing all 22 MiB to live C++ objects overstates
the cost of the frontend heap.

[ImportPathManager](../util/importPathManager.cpp) copies selected
declarations into compilation-owned buffers. It drops the file indexes
after parsing. When no plugin registered a callable kind, it can also
close the ABCs here. This removes 1.18 MiB of standard-library pages
before scope construction in the empty build. A plugin that registered
a kind still needs the exact binary for
[physical signature checks](../compiler/tir/transform.cpp).
Billboard reaches its peak during the after-check hook, before construction
of typed bodies or assembly instructions. Closing the ABCs takes the sample
from 53.84 to 50.22 MiB. Emission later reaches 51.82 MiB.

The [emitter](../compiler/core/emitterRecords.cpp) releases the instruction
ID index and field name strings once instructions own their text. It keeps
the field keys and marks each dependency with the first external pass that
needs it. On the UI framework, the first pass had 10,967 names and added
eight for the second. This avoids copying the whole set to find those
eight. The import and emitter changes alone took Billboard from 58.36 to
55.72 MiB and the UI framework from 230.57 to 224.91 MiB in a separate
five-pair comparison. Their effect depends on when the peak occurs.

## Why the empty file does work

The input was a zero-byte `empty.ets` with the generated standard
`arktsconfig.json`, no plugin and no explicit imports. The ordinary driver
derives a module name and emits its synthetic initializer.

* [LoadStandardLibrary](../util/importPathManager.cpp) selects eight
  prelude modules. They are `std.core`, `std.math`, `std.containers`,
  `std.time`, `std.testing`, `std.concurrency`, `std.annotations` and
  `arkruntime`. Imports from `std.core` add `arkruntime.debug` and
  `std.math.consts`. Their declarations contain 361,969 bytes of text.
* [ParseSources](../compiler/lowering/ets/topLevelStmts/topLevelStmts.cpp)
  parses the declaration text from the ABC. Indexed lookup locates a
  module. It still costs a full parse to expose its declarations. The
  arena grows from 9 KiB to 6.57 MiB during `TopLevelStatements`, to
  7.31 MiB after scope initialization and to 7.53 MiB after checking.
* [BuildPrelude](../varbinder/moduleBindings.cpp) installs exported
  names and selected runtime entries in a shared fallback scope.
  [InitializeBuiltins](../checker/checkerTypes.cpp) needs the declarations
  behind the language's built-in types. The checker resolves most imported
  signatures on demand. Of 5,255 imported functions, 66 have function
  scopes and 26 have signatures at emission. Only 124 of 18,861 imported
  type references have types attached. The parser still built all 18,861.
* `std.core` accounts for 310,161 text bytes and 82,230 nodes. An isolated
  build omitted just the 552 `FixedArray` and 552 `ValueArray` overloads
  with a `self` parameter from the declaration text before parsing.
  It removed 115,052 input bytes, 30,240 reachable nodes and 2,285,424
  arena bytes. Across 15 alternating pairs generating the same empty ABC took
  22.27 → 18.74 ms and 23.41 → 21.18 MiB. This experiment changes the
  available API. The compiler retains all overloads. A future design
  could defer their signatures while preserving names, overload order,
  diagnostics and binding identity.

### Which modules contribute the three largest node types

The counts below refer to nodes reachable at emission. Bytes include
all inline AST objects in that module.

| Module | Nodes | Bytes | Identifier | TypeReference | ParameterExpression |
| --- | ---: | ---: | ---: | ---: | ---: |
| std.core | 82,230 | 5,455,912 | 35,848 | 16,660 | 9,486 |
| arkruntime | 6,461 | 439,176 | 2,880 | 1,105 | 487 |
| std.containers | 2,128 | 146,144 | 892 | 348 | 123 |
| std.concurrency | 1,486 | 98,344 | 669 | 324 | 163 |
| std.math | 1,015 | 68,216 | 463 | 186 | 104 |
| std.testing | 629 | 42,128 | 280 | 125 | 75 |
| arkruntime.debug | 354 | 24,360 | 157 | 59 | 30 |
| std.annotations | 196 | 13,688 | 89 | 36 | 6 |
| std.math.consts | 65 | 4,456 | 30 | 14 | 0 |
| std.time | 42 | 3,168 | 16 | 4 | 0 |
| empty | 9 | 760 | 2 | 0 | 0 |
| Total | 94,615 | 6,296,352 | 41,326 | 18,861 | 10,474 |

These three kinds occupy 2.52, 1.01 and 0.64 MiB respectively.
The 41,326 identifiers have 1,681 distinct spellings. Type references
own 18,972 identifiers, parameters own 10,474, method definitions own
5,245 and functions own 5,256. Each of the 5,245 methods has a separate
key and function identifier with identical spelling and starting offset.
At `2bd08b2ec` only 26 pairs shared a non-null binding.
[Fixing scope initialization](#identifiers-type-references-and-parameters)
made both identifiers refer to the same declaration.

### Binding imported types on first use

For declarations from a selected ABC, the [binder](../varbinder/binder.cpp)
publishes a module's immediate names. A namespace waits until lookup,
enum lowering, runtime annotations or a possible module name conflict
requires its children. The [first type query](../checker/ets/typeCreation.cpp)
binds bases and type parameters. The [first member query](../checker/declarations.cpp)
allocates the seven member scopes together and indexes the names. Fields
and overload groups bind separately, in the declaring module. Aliases
share the original declaration.

An instrumented Release build counted scopes at the end of compilation,
compared with `169eaf5b5`. Types include classes, interfaces and lowered
enums. Member bindings count entries in their seven tables. Neither count
includes the synthetic classes representing modules and namespaces.

| Input | Namespace scopes | Type headers | Types with member scopes | Member bindings |
| --- | ---: | ---: | ---: | ---: |
| Empty file | 13 → 4 | 285 → 80 | 285 → 2 | 2,582 → 16 |
| ArkUI3 Billboard demo | 27 → 6 | 1,621 → 192 | 1,621 → 62 | 16,590 → 691 |
| ArkUI3 UI framework | 22 → 7 | 630 → 289 | 630 → 244 | 7,990 → 3,590 |

After identifier resolution all three builds had zero imported type
scopes. The empty file eventually needed 78 of the 209 types in modules
and two of the 76 types in namespaces. Only `Object` and
`Intl.LocaleOptions` needed members. The checker still built 26 imported
signatures. The binder avoided 205 type scopes and 1,981 member scopes.

Source inputs still require checking and emission. Identifier resolution
entered none of the 11 method blocks in Billboard or the 5,018 in the UI
framework. Checking entered all of them. A source dependency can require
an earlier local scope for a constant check. Source and handwritten
declaration files retain export diagnostics. At this revision parsing
and enum lowering still processed imported syntax eagerly.

Release with BCO O1 and `--thread=0`, one warm-up pair and ten measured
pairs per input, alternating which compiler ran first. Times are median
wall times. Memory is median peak RSS. The same nine ABCs and eight
declaration indexes were produced byte for byte. All eight ArkUI3
outputs also matched with `--thread=3`.

| Input | Before ms | After ms | Speedup | Before MiB | After MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty file | 21.82 | 20.16 | 1.08× | 21.40 | 21.01 |
| ArkUI3 Billboard demo | 99.58 | 89.00 | 1.12× | 50.67 | 47.68 |
| ArkUI3 Media demo | 88.18 | 80.19 | 1.10× | 44.68 | 42.32 |
| ArkUI3 Preso demo | 569.96 | 560.82 | 1.02× | 93.41 | 90.89 |
| ArkUI3 Chat app | 567.79 | 557.91 | 1.02× | 89.57 | 86.86 |
| ArkUI3 UI demo | 751.98 | 740.90 | 1.01× | 104.56 | 102.32 |
| ArkUI3 QR library | 334.82 | 330.48 | 1.01× | 41.48 | 40.99 |
| ArkUI3 Graphics library | 460.76 | 461.73 | 1.00× | 60.66 | 60.21 |
| ArkUI3 UI framework | 2,744.56 | 2,734.50 | 1.00× | 212.01 | 211.15 |

Peak RSS fell in all 90 pairs. The empty file, Billboard, Media and
Preso were faster in every pair. Graphics was slower in five pairs.
UI framework times ranged from 46.36 ms faster to 44.23 ms slower.
Neither of the last two workloads showed a clear speedup.

First use moves some binding into the checker. The following times in
milliseconds come from 11 separate pairs with `--dump-perf-metrics`.
The last row is the median of per-run sums.

| Phase | Empty file | Billboard |
| --- | ---: | ---: |
| Scope initialization | 1.85 → 0.52 | 8.87 → 2.95 |
| Enum lowering | 0.12 → 0.10 | 3.84 → 2.23 |
| Identifier resolution | 0.54 → 0.29 | 12.90 → 9.39 |
| Checker | 0.67 → 0.82 | 3.77 → 4.29 |
| Combined | 3.20 → 1.74 | 29.29 → 18.87 |

Arena use fell by 467,928 bytes for the empty file and 3,112,776 bytes
for Billboard. At this point the empty file still paid for parsing the
entire imported AST.

### Parsing and binding checked dependencies

The [parser](../parser/parser.cpp) still reads the module header, imports,
exports and top-level names of every selected dependency. For declarations
from an ABC it records source ranges for namespace contents, class and
interface bodies, and ordinary module function signatures. The first
request parses that range with the original grammar. A signature can
therefore be parsed during checking. The parser still scans tokens to
find the boundaries.

The [binder](../varbinder/moduleBindings.cpp) reserves a checked import's
local name before lookup can reach the prelude. It checks that the provider
publishes the name, then binds it in the importing module on first use.
Renames, type-only imports, name conflicts and module paths need earlier
checks. Source and handwritten declaration files still bind all imports.

Two wildcard re-exports can publish the same spelling through different
paths. Only those shared names need an identity comparison. Two paths to
one declaration are valid. Two different declarations require an explicit
choice, even if the client never reads that name. A direct named re-export
in a checked dependency can also be validated by name alone. Lookup follows
the forwarding edge when a client needs the binding.

A separate probe counted named and default import specifiers with a
variable attached in dependencies from ABCs. The last column counts
named re-export specifiers with a variable attached. A client can use
a re-export without creating that intermediate link.

| Input | Bound after identifier resolution | Bound at final diagnostics | Linked re-exports |
| --- | ---: | ---: | ---: |
| Empty file | 0 / 37 | 0 / 37 | 0 / 0 |
| ArkUI3 Billboard demo | 30 / 2,162 | 132 / 2,162 | 44 / 366 |
| ArkUI3 Media demo | 24 / 1,544 | 128 / 1,544 | 5 / 264 |

The two changes were measured separately. Each comparison used seven
alternating Release pairs after warm-up, BCO O1 and `--thread=0`. Entries
are median process wall time in ms and peak RSS in MiB. The parser in
`a3b267141` is the result of the first comparison and the baseline of the
second. Each pair of columns uses its own runs.

| Input | Before parsing change (`3c3020d31`) | After parsing change | Before import change | After import change |
| --- | ---: | ---: | ---: | ---: |
| Empty file | 20.24 / 21.03 | 11.33 / 17.32 | 11.15 / 17.39 | 11.07 / 17.39 |
| ArkUI3 Billboard demo | 90.52 / 47.66 | 64.47 / 34.59 | 65.17 / 34.59 | 60.04 / 34.63 |
| ArkUI3 Media demo | 80.52 / 42.35 | 59.61 / 31.38 | 60.01 / 31.40 | 56.10 / 31.51 |

The empty file gained from parsing fewer declarations. Deferring its
37 imports barely changed the time. Billboard and Media were faster in
all seven pairs after the import change. Nine separate runs with phase
timers put identifier resolution at 9.39 → 4.18 ms for Billboard and
7.23 → 3.09 ms for Media. Checking rose from 5.56 to 6.08 ms and from
6.73 to 7.16 ms respectively.

The other six ArkUI3 targets had mixed timing results. The import change
alone saved no consistent amount of memory. Median peak RSS increased
by 0.25 MiB on the QR library. All nine ABCs and eight declaration indexes
matched byte for byte. All eight ArkUI3 outputs also matched with
`--thread=3`.

### Why the checker builds exactly 26 imported signatures

Tracing `BuildFunctionSignature` on this empty file found six members
of [Object](../../runtime/plugins/ets/stdlib/std/core/Object.ets). The
constructor and five methods enter through class and override checks.
One of the five, `toLocaleString`, takes `Intl.LocalesArgument`.
That [union](../../runtime/plugins/ets/stdlib/std/core/Intl.ets) includes
`Locale`, which implements `LocaleOptions`. Building its interface
properties resolves the getter and setter for each of ten fields.
Those are the remaining 20 signatures. The synthetic module initializer
is the only local function. No application expression uses a locale.

### What Billboard adds

Billboard's two sources contribute 9,601 text bytes and 2,611 nodes.
One synthetic root and another 297,409 nodes from 709 external programs
bring the total to 300,021. Only 395 of 18,407 imported functions have
signatures. The allocator holds 30.62 MiB by emission. The reachable
AST alone occupies 19.34 MiB, excluding child arrays. The compiler also
allocated 1,868 TIR values (115,224 bytes) and emitted 2,795 instructions
(156,520 bytes of instruction objects). The empty file allocated zero TIR
values and emitted one 56-byte instruction.

### Time inside the compiler

Separate `--dump-perf-metrics` runs, median of nine after warm-up.
`ParseInputs` includes the application import graph. The subsequent
`TopLevelStatements` phase loads the prelude and parses remaining
declarations. Its `ParseSources` row is included in the parent time.

| Selected phase, ms | Empty | Billboard |
| --- | ---: | ---: |
| ParseInputs | 0.08 | 30.50 |
| TopLevelStatements | 10.60 | 10.70 |
| ↳ ParseSources | 9.27 | 8.07 |
| SyntaxLowering | 1.75 | 6.29 |
| ScopesInitPhase | 1.84 | 8.85 |
| ResolveIdentifiers | 0.55 | 13.00 |
| CheckerPhase | 0.69 | 3.75 |
| Plugins after checking | <0.01 | 2.73 |
| EmitProgram | 0.20 | 2.83 |
| GenerateBinaryFile including O1 | 0.39 | 7.02 |

## Allocation and layout audit

### Where the arena bytes went

These are estimated contributions at emission after the changes, in
MiB. Billboard has already passed its RSS peak at this point. Each
allocation is counted once at its aligned size.

| Arena allocation | Empty | Billboard |
| --- | ---: | ---: |
| AST objects including detached nodes | 6.182 | 20.843 |
| Scopes, declarations and local variables | 0.292 | 2.540 |
| Binding maps, including nodes and superseded buckets | 0.281 | 2.278 |
| Foreign names, record sets and export aliases | 0.032 | 0.262 |
| Type objects, signatures and signature headers | 0.037 | 0.235 |
| Parser objects identified by vtable | 0.009 | 0.592 |
| Remainder including child arrays, strings, parameter storage and TIR | 0.692 | 3.869 |
| Total | 7.525 | 30.619 |

### Frequently allocated structures

The size comparison here runs from `8a47ddbb6` to `2bd08b2ec`.
Baseline allocation counts include detached nodes and clones. An external
probe logged arena allocation sites, request sizes and vtables through
emission. Constructor counts identify nonvirtual local variables.
Signature counts use allocation sites and sizes. Clang record layouts
give the inline bytes below, excluding separately allocated storage.
The AST totals are 97,448 and 323,376 allocations. The smaller counts
above include only reachable nodes.

| Store | Structure | Empty count | Billboard count | Bytes before → after |
| --- | --- | ---: | ---: | ---: |
| AST | Identifier | 41,807 | 135,441 | 64 → 64 |
| | TypeReference | 18,983 | 52,471 | 64 → 56 |
| | ParameterExpression | 10,474 | 25,441 | 64 → 64 |
| | ScriptFunction | 5,256 | 18,561 | 112 → 112 |
| Binder | LocalVariable | 3,727 | 28,307 | 24 → 24 |
| | LocalScope | 2,631 | 19,049 | 96 → 24 |
| | FunctionDecl | 2,464 | 14,144 | 32 → 32 |
| | ClassScope | 309 | 2,400 | 152 → 56 |
| | FunctionParamScope | 85 | 3,774 | 128 → 56 |
| | FunctionScope | 67 | 2,829 | 136 → 64 |
| Checker | TypeParameter | 271 | 296 | 72 → 64 |
| | ObjectType | 107 | 349 | 136 → 128 |
| | MethodType | 37 | 810 | 72 → 72 |
| | Signature | 28 | 1,001 | 40 → 40 |
| | SignatureInfo | 54 | 1,411 | 80 → 80 |

### AST before the compact header

At `2bd08b2ec` the three largest node populations still had the following costs.

* [TypeReference](../ir/ets/typeReference.h) kept the target inline.
  Of the 18,861 and 51,657 reachable references, 15,890 and 46,110
  had neither qualifiers nor arguments. The rest paid for a 24-byte
  side object. Previously qualified names also had a 16-byte span.
  A generic unqualified reference cost 16 bytes more overall.
  A simple reference saved eight bytes.
* `Identifier` had a 44-byte typed prefix, a four-byte accessor link
  and a 16-byte spelling view. Neither workload used the accessor link.
  Removing it leaves alignment padding and saves no space. The
  [previous symbol experiment](memory-audit.md) measured the cost of
  converting interned names back to spelling views during lookup.
* `ParameterExpression` had a 48-byte annotated prefix, three four-byte
  child references and a kind byte. Only one reachable parameter across
  both builds had an initializer. Moving just that child out still left
  57 bytes, rounded to 64.
* `ScriptFunction` has a 40-byte signature including a 24-byte parameter
  vector. Extension accessor lowering and field accessor construction can
  still add parameters. Replacing the vector with a span requires first
  settling when that list becomes final.

### Why AstNode::Program() was removed

The old getter returned the physical source stored in the node's range.
Attaching a child filled a missing source from its parent. A child with
an existing range kept that source.
Every node reachable at emission led to a module root through its parents.
A root identifies the module that owns the tree. It cannot identify the
file behind every range.

| Release input | Reachable nodes | Direct Program() calls | Start(), End() or Range() calls | Nodes with a source in another module |
| --- | ---: | ---: | ---: | ---: |
| Empty | 94,615 | 0 | 98,944 | 0 |
| Billboard | 300,021 | 352 | 396,983 | 0 |
| UI framework | 614,570 | 14,476 | 3,300,634 | 298 |

The call counts come from a separate instrumented compilation. They
exclude parent propagation. The UI framework's direct calls would walk
56,449 parent links. Eight reads occurred before the tree was attached.
All eight came from [initializer ranges](../compiler/lowering/ets/topLevelStmts/globalClassHandler.cpp).
Walking up on every position read instead would cost over 25 million
links and encounter detached fragments throughout parsing.

The callers need different information.

* [Access restrictions](../checker/ets/accessRestriction.cpp),
  [type relations](../checker/types/typeRelationCompound.cpp), standard
  library checks, annotation identity, export checks and declaration
  printing need the declaring module or compilation input. Prefer the
  binding's declaring scope or the enclosing module root. A file in a
  multipart module can differ from the main input while belonging to it.
* [Initialization order](../checker/ets/definiteAssignment.cpp) compares
  part order before byte offsets. Initializer ranges can combine offsets
  only within one physical file. Both operations need source coordinates.
* Diagnostics, copied syntax and debug lines need the authored location.
  [Interface literal lowering](../compiler/lowering/ets/interfaceObjectLiteralLowering.cpp)
  copies the interface field's range into the generated implementation.
  The UI framework had 162 nodes sourced from `arktsx.ui.theme.colors`
  inside `arktsx.ui.theme.arkui`. A detached clone can also retain its
  source. [DiagnosticPosition](../ir/astNode.cpp) resolves the file from
  the span and walks to the root only if the node has no written source.
  Attaching a node no longer changes its source.
* The [AST dumper](../ir/astDump.cpp) used to index the root file once
  and apply it to every offset. In a two-file module it printed the
  correct part name but placed the class name at line 2, column 1
  instead of line 3, column 9. Each endpoint now uses its file's line
  index. A generated name such as `<cctor>` with no written position
  uses the module being dumped.

### Compact AST measurements

The old 40-byte header contained an eight-byte vtable pointer, a 12-byte
range, eight bytes of flags and kind, and four bytes each for parent,
binding and origin. Removing the source pointer alone leaves padding.
Reordering the fields lets some subclasses reuse four bytes. The three
most numerous kinds still occupy the same space.

Clang computed these sizes on x86-64. The middle column is a layout
experiment. The last column includes the parameter changes below.
All three layouts retain the binding and origin links.

| Bytes | Before | Eight-byte range, fields reordered | Current |
| --- | ---: | ---: | ---: |
| AstNode | 40 | 40 | 32 |
| Identifier | 64 | 64 | 56 |
| TypeReference | 56 | 56 | 48 |
| ParameterExpression | 64 | 64 | 48 |
| ScriptFunction | 112 | 112 | 104 |

The current layout uses a 32-bit byte position in a compilation-wide source
map and 16 bits of the existing flag word for length. Length 65,535
selects an out-of-line range for long spans, offsets that do not fit,
unfinished syntax or explicit coordinates. Address zero preserves the
absence of a source. Before the change, a probe compared
both stored line numbers against the file's line index at emission. All
sourced nodes matched. Lengths of 65,535 bytes or more occurred 3, 8 and
25 times respectively. This check covers the final trees only.

| Projected gross saving from the header alone | Eight-byte range, reordered | Six bytes of source data |
| --- | ---: | ---: |
| Empty | 74,616 B | 756,920 B |
| Billboard | 300,504 B | 2,400,168 B |
| UI framework | 982,648 B | 4,916,560 B |

The projections above exclude the source map, line indexes, exceptional
ranges and detached nodes. The following measurements include the entire
arena and show the separate source store capacities at emission.

| Bytes | Arena before | Arena after | Page directory | Exact ranges | Line indexes |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty | 7,890,864 | 6,816,048 | 2,496 | 12,288 | 0 |
| Billboard | 32,106,320 | 28,805,592 | 20,480 | 49,152 | 5,760 |
| UI framework | 128,632,416 | 121,614,736 | 31,552 | 196,608 | 820,768 |

The first prototype saved 4,286 exact ranges for the empty file. Many
constructors wrote a start before an end was available. Setting both in
one operation reduced that count to 179. On the UI framework, indexing
only multibyte runs reduced line index capacity from 3,089,408 to
820,768 bytes. [CompileJob](../compiler/core/compileJob.cpp) reuses the
line for consecutive instructions with the same origin. Several encoders
can request the same file's index concurrently.

### Release comparison

The baseline is `7978be8d2`, which has the same compiler sources as
`2bd08b2ec`. Both compilers used the [same settings and inputs](#release-measurements).
After one warm-up round, each round ran every workload once per compiler.
The order alternated for each workload. The table gives the medians of
12 rounds. The final column divides the two median peak RSS values.

| Input | Before ms | After ms | Before MiB | After MiB | RSS before / after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty file | 22.72 | 21.73 | 22.17 | 21.40 | 1.04× |
| ArkUI3 Billboard demo | 103.20 | 100.83 | 53.21 | 50.55 | 1.05× |
| ArkUI3 Media demo | 90.53 | 89.25 | 46.76 | 44.62 | 1.05× |
| ArkUI3 Preso demo | 568.71 | 573.65 | 96.66 | 93.29 | 1.04× |
| ArkUI3 Chat app | 566.98 | 572.99 | 93.31 | 89.48 | 1.04× |
| ArkUI3 UI demo | 754.10 | 754.87 | 107.87 | 104.50 | 1.03× |
| ArkUI3 QR library | 332.45 | 333.03 | 42.78 | 41.50 | 1.03× |
| ArkUI3 Graphics library | 461.61 | 465.56 | 62.63 | 60.68 | 1.03× |
| ArkUI3 UI framework | 2745.20 | 2744.92 | 217.45 | 211.94 | 1.03× |

Peak RSS fell in all 108 pairs. The empty file was faster in all 12
pairs, Billboard in 11 and Media in nine. The UI framework ranged from
33.82 ms faster to 52.72 ms slower with a median paired change of
−0.31 ms. All nine ABCs and all eight ArkUI3 declaration indexes
matched the baseline byte for byte. All eight ArkUI3 builds also
matched with `--thread=3`.

Chat and Preso were slower in 10 of 12 pairs each. The median of the
paired time differences was +6.08 ms for Chat and +3.71 ms for Preso.
An earlier seven-pair run also found Chat slower in six pairs, while
Preso was slower in three. In 11 separate instrumented pairs,
`EmitProgram` took longer in every pair on both workloads. The median
increase was 2.8 ms for Chat and 2.3 ms for Preso. The median difference
in `GenerateBinaryFile` was zero on both. Replacing `std::upper_bound`
in the line index with a hand-written binary search had no consistent
benefit. The remaining cost within emission is unresolved.

### Would a side table for origins help?

Origins preserve [default arguments](../ir/ets/parameterExpression.cpp),
readonly write checks, generated accessors and the syntax printed in
declarations. In the empty build, 466 of 489 writes targeted detached
nodes. The original source field already reached a module root in all
466 cases. Counting only the receiving node gave an incomplete picture.
Probes in Billboard and the UI framework also observed writes where
neither endpoint reached a module. A module-owned table would need the
owner supplied during construction and a lookup rule for moved syntax.

Removing the origin link alone gives the same gross savings as the
reordered eight-byte range above. A counting allocator measured final
node and bucket requests for libstdc++ hash tables populated with the
reachable links. Per-source figures exclude the map headers, the outer
index and allocator overhead.

| Input | Links | One table | Tables grouped by physical source |
| --- | ---: | ---: | ---: |
| Empty | 489 | 16,064 B | 16,272 B |
| Billboard | 3,504 | 124,792 B | 135,824 B |
| UI framework | 43,617 | 1,728,640 B | 1,564,016 B |

Both tables cost more on the framework than removing the link saves.
The compact span leaves origin lookup and copy semantics unchanged.

### Identifiers, type references and parameters

* A prototype interned each spelling once and carried the symbol and
  its hash through scope lookup. This shrank `Identifier` from 56 to 48
  bytes. In five alternating Release pairs against the compact AST,
  Billboard used 49.66 instead of 50.58 MiB but took 107.34 instead
  of 100.33 ms. The framework saved 2.35 MiB and took 18 ms longer.
  The empty file, Billboard, Media and Chat were slower in all 20 pairs.
  The framework was slower in three of five. The compiler keeps the
  spelling view.
* The empty build had two methods whose keys and function names selected
  different declarations. Both were enum `values()` methods. An early
  lexical lookup bound their function names to an unrelated `FixedArray`
  extension. [Scope initialization](../compiler/lowering/scopesInit/scopesInitPhase.cpp)
  now binds both names from the method declaration. A probe found the
  same binding for all 46,781 pairs across the three builds. The two syntax
  nodes have distinct parents. In the UI framework, 2,311 pairs also
  have different source ranges.
* 2,860 empty-file and 4,483 Billboard references have arguments without
  qualifiers. [TypeReference](../ir/ets/typeReference.h) now stores the
  argument link directly for these names, avoiding a 24-byte allocation
  each. Only qualified names need separate storage.
* Parameter annotations or default expressions occur on 0 of 10,474
  parameters in the empty build, 197 of 25,393 in Billboard and 170 of
  33,390 in the UI framework. [ParameterExpression](../ir/ets/parameterExpression.h)
  keeps the name and declared type inline, uses two bits for the
  parameter kind and shares one optional allocation between annotations
  and the default expression.

### Scope tables and caches

| At emission | Empty | Billboard |
| --- | ---: | ---: |
| Allocated scopes | 3,146 | 28,867 |
| Empty | 2,455 | 20,585 |
| One binding | 282 | 3,855 |
| Two bindings | 113 | 1,178 |
| Live entries | 4,252 | 31,762 |
| Allocated map headers after change | 692 | 8,407 |
| Bucket slots in allocated arrays before → after | 11,738 → 5,992 | 119,869 → 46,685 |
| Inline scope bytes before → after | 327,648 → 93,288 | 3,222,496 → 1,085,896 |

Each class has seven lexical member scopes. Billboard has 13,534 empty
`LocalScope` objects and 2,813 empty `FunctionScope` objects.
[Scope](../varbinder/scope.cpp) now allocates its 64-byte map on the
first write. A miss or iteration over an untouched scope allocates
nothing. After erasure the map stays allocated, so header counts can
exceed the number of nonempty scopes. Map entries cost 40 bytes each. The initial request is two
buckets. The previous first insertion used 13 on this libstdc++.
The table counts bucket arrays still attached, including empty maps
that once held entries. It excludes superseded arrays. Including arena
space lost to regrowth, the bucket change alone saved 33,608 and
463,584 bytes.

Compressed links keep the parent and original declaring root separate.
Scope order, member categories and lexical fallback stay intact.
`LocalVariable` already fits four compressed references, flags and a kind
in 24 bytes. A `FunctionDecl` has a vtable pointer, spelling view and
node pointer. Compressing only that pointer still rounds to 32 bytes.

* [ExportLookup](../varbinder/moduleBindings.cpp) keeps wildcard targets
  and resolved names for a binding or export walk. Its temporary maps
  die with the walk. The prelude is shared. The foreign-name set tracks
  import provenance needed by export checks. Its 32-byte nodes cost
  10.75 and 79.09 KiB. The ordered module alias index allocated zero
  and 367 nodes (80 bytes each).
* [RecordTable](../varbinder/recordTable.cpp) indexes declarations for
  collision checks and emission. Its ordered sets allocated 327 and
  2,423 nodes at 40 bytes. Replacing them must preserve deduplication
  and traversal order.
* Type relation tables held 16 identity and 16 subtype entries for the
  empty file. Billboard had 417 identity, 31 assignability and 488
  subtype entries. Both had zero disjointness entries. These tables
  stayed intact.

### Types and signatures

[Signature construction](../checker/declarations.cpp) used to allocate
a temporary 80-byte `SignatureInfo` in the arena, then move its vectors
into another arena object. The first header stayed until teardown.
Building the temporary on the stack removes 27 and 620 allocations,
leaving 27 and 791 arena headers. The 40-byte `Signature` can share an
immutable header when only its result or flags change.

`TypeParameter` packs its variance and flag into the type prefix's tail
padding. `ObjectType` uses that gap for its declaration link.
`MethodType` contains a 32-byte type, a 16-byte name and a 24-byte
signature vector. Replacing the vector with a span requires a
stable backing array. Copying the elements during construction would
leave the original vector storage in the arena.

Before compacting the AST header, the arena at emission had already
fallen from **8,202,064 to 7,890,864 bytes**
for the empty file and from **34,526,880 to 32,106,320 bytes** for
Billboard. These counts already include the AST, scopes and checker
objects. Adding them to the resident page totals would double-count
their storage.

## Verification

With lazy parsing and import binding, FastVerify passed 431 frontend C++
tests in 21 executables, the module, ABI and plugin checks and 505
interpreter targets. The frontend suites and CTS 7.0 reported zero new
failures, with the same 5,094 known failures and 395 exclusions as below.
All 185 clean ArkUI3 checks passed across 54 packages.

The [module tests](../test/options/modules.py) replace a dependency after
building its client. The compiler diagnoses missing named imports, missing
default imports, broken re-exports and wildcard conflicts even when a
downstream consumer calls only an unrelated function. Each case runs
with declarations embedded in the ABC and with a separate `.etsd` index.

### Lazy member binding verification

The lazy binding change passed 429 FastVerify frontend C++ tests in
21 executables, the module, ABI and plugin checks, and 505 interpreter
targets. The frontend suites and CTS 7.0 reproduced the counts below
with zero new failures. The clean ArkUI3 run passed all 185 checks in
54 packages, including the memo binary and CDP tests.

### Compact AST verification

FastVerify passed 427 frontend C++ tests in 21 executables, the ABI and
option checks, assembler tests, plugin tests and the stackless interpreter
targets. The eight frontend runners and CTS 7.0 reported zero new failures
across 44,119 listed cases. There were 38,251 ordinary passes, 379 passes
on the ignore lists, 5,094 known failures and 395 exclusions.

The first parser run exposed two missing filenames on generated static
initializers. Both original snapshots passed after fixing the dumper.
The [module tests](../test/options/modules.py) also check the coordinates
of a name in a different source file.

The clean ArkUI3 run on the corrected compiler passed 184 of 185 checks.
The Node inspector returned `Promise was collected` during the CDP test
of `Runtime.evaluate`. All 19 CDP tests passed in isolation and all 185
checks passed in a second clean run across 54 packages, including the
memo binary check. The compiler and runtime hashes were unchanged. The
inspector failure remains unexplained.
