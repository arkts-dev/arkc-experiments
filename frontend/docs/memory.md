# Frontend memory

## Ownership

* A compiler session keeps an index of sources and published declarations.
  [ImportCache](../parser/program/ImportCache.h) owns the current buffer for
  each key. Publishing a declaration can replace its source. A compilation
  keeps its own reference to every buffer its programs borrow. Text or
  metadata extracted from an ABC belongs only to that compilation. Parsing
  releases the declaration indexes. Only compilations with registered
  callable kinds keep ABC files open for physical signature checks. They
  close the files after the last after-check hook.
* [EHeap](../util/eheap.h) reserves address space and commits pages as the
  arena grows. Freeing a container does not rewind the bump pointer.
  `EAllocator::New` skips destruction. Use it for plain values and structures
  whose storage is entirely in the arena. Use `NewOwned` for objects such as
  [Program](../parser/program/program.h) that own external resources. Keep
  the returned handle until the last reader finishes. Destruction runs
  before the heap scope ends and does not free individual arena slots.
* [AST ranges](../ir/sourceRange.h) use a 32-bit source address and a
  16-bit byte length. The [source map](../lexer/token/sourceLocation.h)
  lives with the AST arena. It maps addresses to input files and keeps
  exact positions for exceptional ranges. A clone can share that record.
  Setting a new range leaves the original intact. The containing module
  comes from the declaring scope or the root of the tree. Reparenting
  preserves the written location. Use `ir::DiagnosticPosition` when a
  generated node needs to fall back to its enclosing module.
* [Typed values](../compiler/tir/value.h) hold their actual operation and
  checked result type in one allocation. An immutable value can be shared
  by several generations of a body. Replacing a body does not imply that
  all of its operands are dead.
* Each [relation](../checker/types/typeRelation.h) owns its result tables.
  Symmetric identity uses one key in both directions. Subtyping and assignment
  retain the operand order. The active proof stack is separate from results.
* When completed functions are merged, the [emitter](../compiler/core/emitter.cpp)
  shares ID strings across unlabelled single-ID instructions. The instructions
  keep the strings alive after the temporary index is gone. Changing an ID or
  adding a label first detaches shared storage. A label stays local to its
  instruction. A reference returned by `BackID()` is for immediate use
  only. Interning can replace the storage or share it with another instruction.

See the [memory audit](memory-audit.md) and the
[empty file and Billboard measurements](empty-and-billboard.md).

## Reading the counters

Add `--dump-perf-metrics` to an es2panda invocation. After successful
frontend phases, the compiler reports the stores before disposing of the
checker and returning the assembly programs to the driver. Each line starts
with `@memory/` and contains `count`, `used_bytes` and `capacity_bytes`.

| Store | What it counts |
| --- | --- |
| `arena` | Bytes consumed, including alignment and superseded allocations, and the committed mapping. The virtual reservation is excluded. |
| `imports.session_text` | Indexed source and declaration strings. |
| `imports.input_buffers` | Source, declaration and binary metadata buffers retained by this input. They can also appear in the session index. |
| `ast.*` | Occurrences reachable through program roots times their concrete object size. Child arrays, text and detached nodes are excluded. |
| `source.pages` | Directory entries mapping 4 KiB blocks of source addresses to files. Includes the reserved page for missing positions. |
| `source.saved_ranges` | Pairs of exact coordinates including temporary ranges created during construction. |
| `source.lines` | Line starts and multibyte runs in the line indexes actually built. All three source stores use memory outside the arena. |
| `relation.*` | Current key and result objects. Separate bucket rows count pointer slots reported by the hash table. Node headers and allocator overhead are excluded. |
| `tir.allocated_values` | All values constructed across phases, including replaced ones. Separately allocated operand lists and statements are excluded. |
| `assembly.instructions` | Instruction vector elements and allocated capacity in static and instance functions. |
| `assembly.id_uses` | ID references, with string size and capacity counted once per use. |
| `assembly.id_text` | The same strings counted once per storage address. Excludes ownership bookkeeping. Small strings can be inline. |

These are overlapping views. Do not sum them to estimate RSS. Measure peak
RSS and time in separate runs without the reporting flag. Reporting walks
syntax and instructions and allocates its own temporary storage. The driver
can retain assembly programs after the frontend arena is gone, and binary
generation and bytecode optimization have their own allocations.

## Physical body lifetime

[Unboxing](../compiler/lowering/ets/unboxLowering.cpp) selects storage and
publishes verified physical bodies. An unchanged operand can still refer to
a checked value. Generated closure and literal implementations also use the
compilation's allocation map. Neither the old body pointer nor completion of
unboxing proves that the older operands are dead.

[CompileQueue](../compiler/core/compileQueue.cpp) verifies the complete set of
entries before scheduling any function. [CompileJob](../compiler/core/compileJob.cpp)
selects instructions on the compiler thread. Its worker still needs syntax
origins for instruction lines. [Record emission](../compiler/core/emitterRecords.cpp)
uses body membership after selection. A shorter lifetime for physical values
requires a separate entry record, stable declarations, slots, origins and
checked operands, and a last read of the executable body at selection.
Rewinding the compilation arena would also invalidate unrelated allocations.
