# Declaration builds and static O1 emission

## Private members and source lookup

Outside the declaring class, lookup treats a private member as absent.
This applies equally to a class in the same file, an imported source and
a compiled dependency. The checker filters individual overloads before
checking arguments, inferring callback types or binding a method as a value.
A private base member cannot block a subclass declaration or implement an
interface obligation.

For example, adding a private `read(string)` alongside a public `read(int)`
leaves `let f = obj.read` unambiguous for callers. A call to an unavailable
overload reports a mismatch against the visible signatures. If the entire
name is unavailable, the caller gets the usual missing member diagnostic.

An extension can use a name that is private in its receiver class. Inside
the class, a visible field or accessor still supplies the operation. Getter
and setter lookup are independent, so an extension may supply a missing
operation. Ordinary method calls try applicable members before extensions.

This makes the accessibility rule in the ArkTS class specification explicit
at lookup time. Private storage remains part of the object. A change that
removes an implicit public constructor still changes the public contract.

## Constructors and imports

Only a class implementation can acquire an implicit constructor. The
compiler publishes it as `constructor();`. A class with no constructor in
a handwritten `.d.ets` can still be used as a type or through static members.
Clients cannot construct it with `new`, an object literal or an implicit
`super()`. Declare each available constructor explicitly.

Declarations list public and protected constructors. A class with only
private constructors exposes none. A subclass can call an accessible
`super(args)` even if the superclass also has a private `constructor()`.
The checker looks for a no-argument superclass constructor only when
the subclass omits the call.

The declaration distinguishes default, named and namespace bindings,
including a named export with the same spelling as a local default import.
Regenerate the library interfaces when updating the compiler. Older
declarations omitted implicit constructors and older indexes lack the
declaration ranges and resolved exports.

## Compiling a library

A build can produce two files. The frontend reads the checked API in
`lib.abc.etsd`. The runtime loads the executable `lib.abc`. An ordinary
client needs only the interfaces of the libraries it uses. This includes
the standard library, supplied as `--stdlib=…/etsstdlib.abc.etsd`, and the
ArkUI3 memo APIs. The producer must supply a matching implementation.
A replaced executable with a missing entry can fail at runtime even when
the client compiles successfully.

The [Release comparison](compiled-interface-measurements.md) records
compiler time, peak RSS and both output sizes for this change.

Set the dependency's `path` to its ETSD file. Rebuild libraries that
only supplied declarations inside ABC. Remove the old `declarations`
key and replace `--emit-declaration` or `--emit-metadata` with
`--declaration-output=<path>`. Remove `--read-metadata` from clients.
The compiler rejects those flags and ABC inputs. It never consults an
executable to check a memo entry or to fill in a missing declaration.

```sh
es2panda --extension=ets --arktsconfig=library.json --output=lib.abc \
    --declaration-output=lib.abc.etsd lib.ets
es2panda --arktsconfig=contracts.json --declarations-only \
    --declaration-output=contracts.etsd -- api.d.ets box.d.ets
```

The second command checks both declaration roots together and emits no
executable. It also works with the roots selected by the project config.
A client of the first library maps each imported module to the interface
file in its own `arktsconfig.json`.

```json
{
  "compilerOptions": {
    "baseUrl": ".",
    "dependencies": {
      "ui.widgets": { "path": "./lib.abc.etsd" }
    }
  }
}
```

## What an interface preserves

* [Declaration generation](../compiler/lowering/ets/declGenPhase.cpp) writes
  one canonical ArkTS declaration per module, ordered by module name. The
  text includes public signatures, constants and imports used by declarations.
  A field name, parameter or member selection does not retain an
  implementation-only import with the same spelling.
* A declaration keeps an explicit path such as `"./shapes.ets"`.
  When resolving files, the compiler first looks for that source. If
  the file is absent it can use `shapes.d.ets` in the same directory.
  Compiled packages continue to resolve their own members through ETSD.
* The producer resolves wildcard exports. If `A` exports `Y` from `C`,
  adding `B.Y` cannot redirect the binding through `A`. Rebuilding `A` checks
  both providers again. An unchanged re-export retains its original overload
  set. Direct imports of the provider see its current overloads.
* For `export { X as Y } from B`, the entry for `Y` records the request
  for `B.X` and the identity of the declaration it selected. The client
  follows that request through its own module mapping. If a rebuilt `B`
  now forwards `X` to a different declaration, lookup fails. Jumping
  directly to the original owner would miss that change.
* The printer records byte ranges for individual names including namespace
  members. The consumer keeps one immutable buffer per interface file. Its
  parser uses the normal grammar for imported declarations and builds a
  complete tree for a requested name, including the whole overload group
  or class. A module and its declaration trees share a binding scope.
  The parser reads the module requests but skips the indexed lists of
  imported and forwarded names. Module and namespace imports and local
  export lists still use the ordinary grammar. A namespace and the
  declarations inside it load separately.
  Enums are lowered when their declaration is loaded. The compiler itself
  requests built-in types and the runtime annotations used by the emitter.
* A client can call `ready(): int` when a separate `process(t: B.Token)`
  refers to an absent dependency. Resolving `process` requires all its
  candidate signatures, even if a different overload looks applicable.

[Interface tests](../test/options/interfaces.py) cover producer replacement,
missing dependencies, independently compiled executables, interface-only
projects and malformed indexes. An unchanged executable can still be
incompatible with a replacement library. One test deliberately runs a
successfully compiled client against a producer missing a required entry
and checks for a runtime linkage failure.

## ArkUI3 rebuilds

* The [SDK rule](../../runtime/tests/arkui3/declaration-build.cjs) makes
  `lib.abc.etsd` a second output of the producer and an input to its clients.
  The [driver](../../runtime/tests/arkui3/compiler-driver.js) publishes it
  only when its bytes change. Ninja's `restat` can then skip client compilation
  after a body edit. Linking still uses the updated executable.
* The [resolver](../util/importPathManager.cpp) maps relative, named and
  aliased imports to a common module identity. It resolves directory indexes and
  preserves dots inside filenames. It reuses successful filesystem probes
  within the current compilation.
* The HTTP client library and its tests exclude `common/platform/**/*`
  from the common executable. The SDK supplies a platform implementation
  when it links. For these two producers the driver also runs
  `--declarations-only` on the common sources, the platform headers
  and the platform index if present. Clients read the resulting ETSD.
  Other exclusion patterns do not identify platform declarations.
* The platform implementation also depends on its own common ETSD.
  The Linux client imports the modules that define its shared types.
  Importing the common package index here would bring the declarations of
  the platform classes into the compilation that defines those same classes.
* Ninja tracks the platform files as inputs even if no common source
  imports them. `--source-depfile` records additional source dependencies.
  Ninja 1.11 cannot represent an apostrophe in a depfile path. The compiler
  can omit a working directory containing one. Apostrophes in individual
  filenames still cause unnecessary rebuilds.

The SDK lists each transitive producer's interface as a build input.
In the [incremental test](../../runtime/tests/arkui3/test-declarations.cjs),
`app` imports `answer` and `Box` from `api`, which re-exports both from
`numbers`. Editing the body of `answer` rebuilds only `numbers`. Changing
its return type also changes the signature stored by `api` and rebuilds
`app`. Changing the type of `Box.value` leaves `api.abc.etsd` byte-identical
because it publishes the class identity. The app still has to recompile
against the new field type in `numbers`.

Invalidation is per producer. A change to one module can rebuild clients
of another module in the same index. Compiler runs share no syntax trees
or checker state.

## Code generation

* Instruction selection appends pointers to a contiguous vector. Spill
  rewriting swaps in the new vector. Debug scopes index the same stream.
* Instruction encoding adds only actual string operands to the literal
  pool. Method signatures, field references and type names resolve through
  their own tables. The emitter retains one qualified name per defining
  field, even when many closures access it.
* Generated closure and object-literal constructors initialize captures
  and readonly fields directly from parameters, in declaration order after
  the base call. Typed copies still apply to BigInt. A source constructor
  follows its original initialization plan.
* [Static O1](../util/generateBin.cpp) passes `pandasm::Program` to the
  [optimizer](../../runtime/bytecode_optimizer/optimize_bytecode.cpp).
  Its [adapter](../../runtime/bytecode_optimizer/program_adapter.cpp)
  resolves symbols from the program and encodes one method at a time.
  The IR builder uses byte offsets for branches, joins and exception
  regions. Only the final program needs ABC layout and serialization.
  Standalone file optimization and the O2 path still use the file reader.
* Each optimization run reuses a graph arena and a scratch arena. Both
  rewind at method exit, including failure paths. Static O1 runs full
  cleanup after check resolution and light cleanup after peepholes,
  lowering and bytecode peepholes. Canonicalization, constant movement
  and accumulator assignment preserve def-use edges. No size threshold
  excludes small methods.
* Static optimization preserves parameter positions and rebases parameter
  registers after allocation. In the static memo fixture, slots 0 and 1
  hold the context and key. The first source argument occupies slot 2.
  Optimized local lifetimes are not reconstructed.

## Release measurements

The measurements compare [91451456f](https://github.com/arkts-dev/arkc-experiments/commit/91451456fa29b4a9813fea29ec98c13e4229c6b8)
with [8313bac3b](https://github.com/arkts-dev/arkc-experiments/commit/8313bac3b2da999d62063b1ccee8650f32811cd8)
on Linux x64. Both ran native `es2panda --opt-level=1 --thread=0 --dump-perf-metrics`
with identical roots (15 Preso demo, 46 Preso library, 20 Chat files).
Each row uses ten pairs in alternating order after one warm-up per compiler.
Wall time and peak RSS are process medians measured with a monotonic clock
and `wait4`. Ratios divide the earlier median by the later one. ABC bytes
were identical across repetitions for each compiler.

| Unit | Wall, ms | Speedup | Peak RSS, MiB | Reduction | ABC, bytes | Reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty file | 25.55 → 24.75 | 1.03× | 25.97 → 25.51 | 1.02× | 296 → 296 | 1.00× |
| Standard library | 3,005 → 2,475 | 1.21× | 210.37 → 209.81 | 1.00× | 1,721,428 → 1,254,580 | 1.37× |
| Preso demo | 1,330 → 724 | 1.84× | 300.80 → 137.80 | 2.18× | 1,042,692 → 660,876 | 1.58× |
| Preso library | 1,605 → 936 | 1.71× | 277.24 → 146.95 | 1.89× | 1,205,112 → 604,564 | 1.99× |
| Chat library | 1,407 → 721 | 1.95× | 305.15 → 131.35 | 2.32× | 841,836 → 418,096 | 2.01× |

The app rows measure one simultaneous compilation with the native memo
plugin and dependencies available. The baseline read dependency sources.
The new compiler read declarations and wrote its own declaration index
and depfile. The ABC column excludes the index, which occupied 2,968,
52,848 and 20,308 bytes respectively. The rows exclude building dependencies,
SDK orchestration, linking and packaging.
The baseline Release build allowed existing unused variable and parameter
warnings. The final build used the repository defaults.

| Phase, ms | Preso demo | Preso library | Chat library | Standard library |
| --- | ---: | ---: | ---: | ---: |
| Frontend phases | 796 → 324.5 | 842.5 → 466.5 | 918 → 424.5 | 1,610 → 1,610 |
| ↳ ParseInputs | 305.5 → 53.2 | 247 → 61.2 | 334 → 64.1 | 3.70 → 3.61 |
| ↳ ResolveIdentifiers | 51.8 → 17.3 | 44.7 → 19.5 | 54.5 → 20.2 | 21.6 → 21.6 |
| ↳ CheckerPhase | 103 → 77.3 | 209 → 181.5 | 208 → 181 | 1,180 → 1,190 |
| EmitProgram | 82.1 → 64.5 | 97.5 → 78.2 | 66.1 → 50.5 | 137 → 115 |
| GenerateBinaryFile | 411 → 309.5 | 627 → 362.5 | 384.5 → 223.5 | 1,220 → 709 |
| ↳ OptimizeBytecode | 331 → 235 | 514.5 → 264.5 | 318 → 167.5 | 1,000 → 524.5 |

Indented phases are included in their parent. Timers omit some process
work and each median is independent. Standard library checking took
about 10 ms longer. The gain there came from emission and optimization.

## What changed the result

Separate comparisons held the other compiler changes fixed. The following
costs describe the stage at which each change was measured. They overlap
and cannot be added.

* With the earlier O1 schedule, Preso demo took 1,192 ms with dependency
  sources, 1,063 ms with just the standard library precompiled and 763 ms
  with declarations for eligible packages as well. Peak RSS went from
  301 to 258 to 140 MiB. The final demo build used 31 declaration inputs
  and still tracked eight HTTP client source files.
* Holding declarations fixed, removing intermediate ABC assembly cut
  Preso's optimizer phase from 312 to 245 ms. Encoding the 3,764 method
  bodies still took about 12 ms across three instrumented runs (median). Skipping three
  redundant light cleanups brought the phase to 235 ms. An audit of
  20,479 graphs across all four nonempty workloads found no change to
  graph structure, inputs or users at those three cleanup points.
* ASCII scanning and contiguous instruction storage reduced source-based
  parsing from 250 to 242 ms. Total time with declarations was essentially
  unchanged. Direct capture initialization removed 832 redundant field
  stores from Preso and saved 4,488 bytes. Its wall time was also flat.
* Separating assembler symbols from string literals took the demo's
  pre-optimization literal pool from 7,454 entries to 3,378. Median
  `EmitProgram` fell from 78.6 to 64.3 ms over six pairs. Across 155
  unlinked ArkUI3 units, ABC size fell from 19,845,000 to 11,287,240
  bytes with matching disassembly. Symbolic operands still own their
  strings. Borrowing from a per-job set would leave dangling references
  when jobs finish and duplicate entries are discarded.

The final Preso optimizer profile attributed 12.4 ms to 624 empty
closure constructors, 15.4 ms to 583 capturing constructors, 35.8 ms to
1,207 invocation adapters and 92.2 ms to 1,054 lifted implementations.
These are five-run medians from a separate instrumented build.

## Verification

The [interpreter-only workflow](../../README.md#frontend-cleanup-batches)
used Linux x64 FastVerify, stackless coroutines and disabled JIT and OSR.
Each suite used its normal optimization level. CTS 7.0 used O0.
Passing cases on the ignore lists count as passes.

| Suite | Listed | Passed | Known failures | New failures | Excluded |
| --- | ---: | ---: | ---: | ---: | ---: |
| AST diagnostics | 2,825 | 2,790 | 35 | 0 | 0 |
| Parser | 619 | 619 | 0 | 0 | 0 |
| Warnings | 24 | 24 | 0 | 0 | 0 |
| Source dumper | 3,315 | 3,284 | 31 | 0 | 0 |
| Runtime | 2,220 | 2,155 | 43 | 0 | 22 |
| Functional | 2,965 | 2,731 | 168 | 0 | 66 |
| Common | 231 | 221 | 7 | 0 | 3 |
| SDK | 130 | 130 | 0 | 0 | 0 |
| CTS 7.0 | 31,673 | 26,298 | 5,066 | 0 | 309 |
| **Total** | **44,002** | **38,252** | **5,350** | **0** | **400** |

Of the passes, 142 were on ignore lists. `export_specifier_dump` now passes.
All remaining known failures matched the [previous verification](lowering-verification.md)
by stage, exit code, first diagnostic and reported location.
The separate imported-enum annotation fixture still reports four
`ESE0012` errors. No ignore lists changed.

* The extra O1 runs of runtime, functional, common and SDK had the same
  counts as those four rows. They exercise the direct optimizer.
* Native checks passed 421 frontend, 215 assembler and 138 BCO tests.
  The disassembler passed 34 tests and the focused graph checks passed
  287. The five groups had 6, 0, 3, 2 and 1 disabled tests respectively.
  Generator, plugin ABI and runtime dependency checks passed.
* The run covered 266 interpreter targets, 97 module commands, linker
  context, 76 probes, proxy dispatch, ANI and generic and binary imports.
  All 25 memo traces had one checker pass, one plugin callback and one
  typed-body build.
* Direct O1 and a Release control using the file optimizer produced identical
  bytes for all 155 app units. They also matched with debug info for Preso
  demo, Preso library and Chat. For these three units, four encoder threads
  produced identical bytes to serial encoding.
* Direct field initialization changed 6,033 app constructors and 910
  standard library constructors. Their final field values agreed after
  tracking register moves. The standard library restored 136 `native`
  modifiers and one `readonly` tuple in its embedded declarations.
* The clean SDK 0.4.13 build passed all 185 targets across 54 ArkUI3
  packages and the binary memo fixture. The 37 test-run logs matched
  the earlier run by name and outcome. They reported 2,123 individual
  passes, three expected persistence failures and one skipped Chat proxy
  test. No live provider credentials were supplied. Vision ran on CPU.
* Preso passed 131 tests. Its **linked** demo ABC went from 5,280,664
  to 5,246,596 bytes. The linker already omits unused string entries.
  After normalizing generated names and annotation IDs, all 44,839 method
  definitions had matching signatures. Only 3,259 generated constructors
  changed. Their final field values matched.

The [module tests](../test/options/modules.py) exercise binary consumption
after the producer sources are deleted, readonly types, explicit exports,
interface defaults, string literals that match symbols and capture stores
at O0 and O1. The [Ninja test](../../runtime/tests/arkui3/test-declarations.cjs)
edits a producer body, a field type and a return type and checks which outputs
were rebuilt. Run it after setting up the pinned SDK and local toolchain.

```sh
source build/arkui3-sdk-local/env.sh
node runtime/tests/arkui3/test-declarations.cjs "$ARKUI3_SDK_ROOT"
```
