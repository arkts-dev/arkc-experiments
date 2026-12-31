# Frontend memory

## Ownership

* A compiler session keeps an index of sources and published declarations.
  [ImportCache](../parser/program/ImportCache.h) owns the current buffer for
  each key. Publishing a declaration can replace its source. A compilation
  keeps its own reference to every buffer its programs borrow. Text or
  metadata extracted from an ABC belongs only to that compilation.
* [EHeap](../util/eheap.h) reserves address space and commits pages as the
  arena grows. Freeing a container does not rewind the bump pointer.
  `EAllocator::New` skips destruction. Use it for plain values and structures
  whose storage is entirely in the arena. Use `NewOwned` for objects such as
  [Program](../parser/program/program.h) that own external resources. Keep
  the returned handle until the last reader finishes. Destruction runs
  before the heap scope ends and does not free individual arena slots.
* [AST ranges](../ir/sourceRange.h) share a program and store the starting
  byte offset, starting line and two deltas inline. When a coordinate or
  delta cannot fit, the node points to immutable full-width coordinates.
  Copies can share these coordinates. Editing a range replaces them.
* [Typed values](../compiler/tir/value.h) hold their actual operation and
  checked result type in one allocation. An immutable value can be shared
  by several generations of a body. Replacing a body does not imply that
  all of its operands are dead.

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
| `relation.*` | Current key and result objects. Separate bucket rows count pointer slots reported by the hash table. Node headers and allocator overhead are excluded. |
| `tir.allocated_values` | All values constructed across phases, including replaced ones. Separately allocated operand lists and statements are excluded. |
| `assembly.instructions` | Instruction vector elements and allocated capacity in static and instance functions. |
| `assembly.id_text` | Bytes and capacity of instruction ID strings. Small-string storage may be inline. |

These are overlapping views. Do not sum them to estimate RSS. Measure peak
RSS and time in separate runs without the reporting flag. Reporting walks
syntax and instructions and allocates its own temporary storage. The driver
can retain assembly programs after the frontend arena is gone, and binary
generation and bytecode optimization have their own allocations.
