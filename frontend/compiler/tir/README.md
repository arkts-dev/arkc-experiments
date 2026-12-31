# Typed bodies in the stackless backend

A function has one executable body at a time. The checker selects meanings, typed
transformations adapt them, unboxing chooses physical representations, and the
encoder emits a verified body. A client can still need the source tree to explain
a diagnostic, display source or serialize declaration metadata.

## What each phase can rely on

| Boundary | Required facts | Where to check |
| --- | --- | --- |
| Source to checked TIR | Selected declaration and substitution, receiver, dispatch kind, type arguments or their effects, optional and rest layout, flow refinement, checked result type. Each symbol belongs to the current compilation. | [Call selection](call.cpp), [body construction](build.cpp) and builder tests |
| Plugin to body construction | The callable kind identifies its calling convention. Declarations and callers agree on hidden inputs, receiver, optional arity, rest packing and overrides. Register the mapping before lowering recursive calls. | [Transform registration](transform.cpp), [memo plugin](../../../runtime/tests/arkui3/memo-plugin/memo.cpp) and separate producer and consumer tests |
| Closure, object and bridge generation | Each deferred allocation resolves once at its evaluation point. Parameters and captures have stable order, a lexical owner and a live scope. Sibling closures share mutable capture storage. Specializing a use leaves the declaration available to other uses. | [Closure lowering](../lowering/ets/lambdaLowering.cpp), [object lowering](../lowering/ets/interfaceObjectLiteralLowering.cpp) and bridge tests |
| Checked to physical TIR | Reads, writes, call operands and results fit their runtime slots. Required checks survive discarded values. Defaults, closure placeholders and object literals have been resolved. A reference awaiting initialization, `undefined`, `void` and `never` have distinct meanings. | [Unboxing](../lowering/ets/unboxLowering.cpp) and [VerifyBody](value.cpp) |
| Physical TIR to instructions | Each emitted implementation has one body and ABI. Register widths, receiver and argument order, joins, handler ranges, async returns and trap paths agree with TIR. A non-returning instruction has no usable successor. | [Queue](../core/compileQueue.cpp), [expressions](../core/codeGenExpressions.cpp), [control flow](../core/functionCompiler.cpp), VM verifier and interpreter |

The table states the contract. Some facts come from checking or construction and
cannot be established by the physical verifier alone. The following distinctions
matter when changing the pipeline.

### Identity and lifetime

* Build with [ValueBuilder](build.h). A published value owns a constant operation
  and a snapshot of its use-site type. Its operand edges are read-only. Rewrites
  publish fresh nodes and can share unchanged children. Builder buffers and spans
  borrowed from a callback must never outlive their owners. No cycles through
  operands or allocation resolutions are valid.
* The compilation arena owns the nodes. A binder slot, signature or syntax node
  is an external identity. Its metadata can change while storage is selected.
  Reading the current slot type cannot recover a previous use-site type.
* Use `GetIf<T>()` when an operation is optional, `Is<T>()` for a predicate and
  `As<T>()` after establishing the kind. Use `Visit` with a case per operation in
  whole-value passes. The variant holds only the operation tag. The concrete
  allocation stores the corresponding payload immediately after the common
  header. Adding an operation should force a decision in lowering, verification
  and emission.

### Execution and control flow

* Sharing an expression pointer does not save its result. Bind an effectful
  receiver, index or argument once if it has several consumers. Preserve the
  order of evaluation, short-circuiting, updates, exceptions and discarded effects.
  A direct static read can require an initialization check. A selector may check
  its receiver later. Checked construction records that choice on the read.
* Every local read must see its binding. Branches, sequence temporaries, loop
  bindings, copy elements and catch parameters obey their lexical scopes.
  Each jump needs an active target of the right kind. A finalizer runs exactly
  once on an exiting path and can replace a pending completion.
* Constructors initialize instance fields once, in declaration order after the
  base call, or delegate. Static fields and blocks preserve their interleaving.
  An inherited or projected field retains its defining storage.
* Interface literal initializers execute in textual order, as required by
  [Object Literal Evaluation](../../../runtime/plugins/ets/doc/spec_700/7_expressions.rst#object-literal-evaluation).
  Generated readonly fields use constructor parameters in declaration order.
  When those orders differ, evaluate into temporaries before assembling the
  constructor arguments. The previous stackless lowering reordered these effects.
  A literal's method declarations, field bindings and selected setters are
  recorded during checked construction. Deferred lowering consumes those inputs.
* Memo positions, state and recaching belong to the plugin. A fresh lambda may
  take a callable kind from context. An existing callable keeps its convention.
  The checked hook transforms typed bodies. The public driver cannot replay
  source checking or edit a bound tree.

### Erasure guards

For `Box<T>.read(): T` applied to `Box<string>`, the selected signature and
the use can both say `string`. The physical declaration can still return a
wider carrier. A discarded call must perform any required check.

1. Once the declaration is lowered, compare its return type with the type used
   at this site, including whether the carrier can contain `undefined`.
2. Keep the required carrier on the call site. Preserve separate checks on array
   elements and field reads. A source assertion and a required storage conversion
   have different elimination rules.
3. Recompute the obligation in `VerifyCallResult` from the declaration and result
   using [the same checker rule](../../checker/ets/typeCheckingHelpers.cpp).
   Check applied refinements separately. This covers ordinary calls and both
   virtual accessors used by an indexed spread.
4. Perform the check at the producing operation, before any primitive consumer.
   A separate traversal becomes useful only if a later transformation can
   invalidate this decision or a measured optimization needs a wider view.

Unboxing shares one `FieldLayout` per defining storage slot. A definite-assignment
check tests the loaded slot before any guard on the narrower declared value.
The verifier checks the layout against the binding and reconstructs the required
initialization and narrowing checks. Local reads carry their refinement checks
too. An uninitialized reference can only fill its own storage slot.

For a fixed array, compare the actual runtime element descriptor with the source
element type before checking the result. A recursive array can be writable
through a wider view. [Reading or spreading it](../../test/runtime/ets/recursive_array_erasure_read_guard.ets)
must reject an incompatible element before it reaches the next consumer.

### Source provenance and emission

The design goal is that two otherwise identical physical bodies with different
source locations emit the same instructions and exception tables. Debug lines,
scope ranges and diagnostics may differ. Keep source links for these consumers.
Carry source-derived runtime facts, including memo keys, explicitly in TIR.

The sign of a floating zero belongs to its typed constant. Integer widening
uses the value that reaches the conversion. A synthetic read may have a
negative literal as its source location without acquiring its sign.

* Loops, switches and labelled blocks own independent jump targets. Verification
  checks the active stack, continuation kind and observed breaks. A transformation
  that duplicates a region must also remap its internal jumps.
* A conditional finalizer can replace just one of several pending returns.
  Checked construction records the proof on that return. Verification requires
  the same enclosing finalizer chain, including when nested in a handler.
  A rewrite that changes the tested conditions must reestablish the proof.
* The binder registers executable scopes, including generated implementations
  without source bodies. The queue checks the whole list before scheduling.
  Each entry must match its verified signature, descriptor, parameter order
  and implicit slots. Bodyless declarations and imports use record emission.
* The last AST hook sees restored syntax. Editing it does not rebuild a verified
  body. Keep declaration layout stable through emission. [Debug emission](../core/emitter.cpp)
  records each local and catch binding at its defining store. Visibility starts
  when that store or its spill move reaches the final register.

## Related designs

[Kotlin IR calls](https://github.com/JetBrains/kotlin/blob/v2.2.0/compiler/ir/ir.tree/gen/org/jetbrains/kotlin/ir/expressions/IrCall.kt)
use function symbols. [Metadata owners](https://github.com/JetBrains/kotlin/blob/v2.2.0/compiler/ir/ir.tree/gen/org/jetbrains/kotlin/ir/declarations/IrMetadataSourceOwner.kt)
can retain FIR declarations. Compose [copies and remaps functions](https://github.com/JetBrains/kotlin/blob/v2.2.0/plugins/compose/compiler-hosted/src/main/java/androidx/compose/compiler/plugins/kotlin/lower/ComposerParamTransformer.kt#L586-L680)
and provides [validation around its transforms](https://github.com/JetBrains/kotlin/blob/v2.2.0/plugins/compose/compiler-hosted/src/main/java/androidx/compose/compiler/plugins/kotlin/ComposeIrGenerationExtension.kt).
The important property is a coherent caller and declaration mapping.

Rust separates [owner-relative HIR identity](https://rustc-dev-guide.rust-lang.org/hir.html),
[temporary typed bodies](https://rustc-dev-guide.rust-lang.org/thir.html) and
[control-flow MIR](https://rustc-dev-guide.rust-lang.org/mir/index.html).
[MIR phases](https://github.com/rust-lang/rust/blob/1.99.0/compiler/rustc_middle/src/mir/syntax.rs#L33-L77)
restrict admissible operations. [Passes](https://rustc-dev-guide.rust-lang.org/mir/passes.html)
may mutate an exclusively owned body. Here, checked bodies can remain observable
through lowering. Measure retained nodes and unchanged subtrees rebuilt by
unboxing before changing that ownership contract.
