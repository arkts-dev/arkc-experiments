# AST ownership in the ArkTS frontend

A compilation advances once. A source change after binding needs a fresh
compilation. There is no public syntax repair operation, phase rewind or
generic invalidation protocol. The public `AstNodeRecheck` entry and its
compiler implementation were removed.

## What a reader can rely on

The [phase list](../compiler/lowering/phase.cpp) defines the order. The
[public driver](../public/es2panda_lib.cpp) stops at hook boundaries. The
command-line driver runs the native hooks there. A native hook borrows the
context. Only the driver advances or releases it.

| Point | Meaning | Permitted work |
| --- | --- | --- |
| Parsed, after-parse hook | Parser output, possibly with recovery nodes. Dependencies can have their own roots. | Edit syntax before normalization. The public driver validates the completed ownership graph of edited source modules before normalization. |
| Scope construction and normalization | Module, declaration and parameter forms can change. Desugaring can consume its input. | Explicit lowerings construct or move syntax and create the scopes required by new declarations. |
| Bound, after-bind hook | Lexical declarations and references are available. Member lookup and overload selection can still depend on types. | Inspect. The public API rejects syntax edits and puts the context in the error state. |
| Source checking | The checker receives the bound occurrences. | Record types, selected declarations, applied signatures, conversions, storage, control flow and diagnostics. Keep child order, parents and written modifiers unchanged. |
| Checked, after-check hook | Field accessors have been constructed. Metadata and declaration processing have run. The syntax visible here depends on the hook, as described below. | Inspect syntax and register typed transformations through compiler interfaces. |
| Typed bodies, after-lowering hook and emission | Each installed body has a single executable representation in the context. | Transform and verify typed bodies before emission. The final syntax hook is for inspection before diagnostics close. |

Check diagnostics and the evidence required by the consumer. A state name,
a type pointer or a node address alone cannot establish that an operation
succeeded. An erroneous type represents failed checking. Flow can exclude
a branch while the checker still visits it for diagnostics. A skipped
operand may lack a type. Instructions for that path cannot be inferred
from its syntax. A method reference requires a selected declaration, and a
call requires the selected invocation contract.

Metadata is loaded before name resolution. A binary declaration can supply
a signature and selected member without a source body. Simultaneous input
uses a synthetic main program and separate source modules. Normalization
drops the synthetic placeholders and puts the global class immediately
after the last import. Binding can then visit declarations in the order it
needs without sorting the tree it receives. Jump targets and copied annotations
are established in separate phases between the bound hook and source checking.

## Structure, origins and lifetimes

* A live child has one owner. A module is a root only when its program
  points back to it. A detached expression, copied block or former body
  has no such status. A source range identifies where an occurrence came
  from. Its parent identifies where it is now. Binding uses lexical scopes.
* Use `Iterate` to visit immediate children. A `FindChild` search on a
  const root supplies const nodes to the predicate and returns a const node.
  Use `RewriteChildren` for immediate replacements. Recursive rewrites
  run the same ownership logic before entering a replacement. A replacement
  records its original occurrence. If the callback wrapped the old node,
  the wrapper keeps that child. A no-op keeps the existing origin. An
  overload reference owned by another declaration is skipped during both
  traversals. Resolution can follow those references separately.
* Re-exports own their import declaration. Ordinary traversal reaches it
  once. Scope initialization visits the re-export specifiers without
  declaring selective exports as locals. The namespace form still introduces
  its qualifier. See [re-exports](import_export.md#65-re-export).
* Use an explicit list edit for insertion, deletion or reordering. Keep
  membership stable inside ordinary callbacks. The index-based block and
  class body loops also visit appended entries. Insertion before the cursor,
  reordering and deletion during a walk have no supported semantics.
* Move syntax only when the old owner relinquishes it. Clones have fresh
  child slots. A checked call clone preserves the selected invocation and
  a checked member clone has independent union alternative storage.
  Before binding a copy in another scope, use
  [ClearTypesVariablesAndScopes](../compiler/lowering/util.cpp) on the copy.
  It discards lexical bindings, scopes and expression resolutions while
  retaining captured type references and opaque types intentionally supplied
  by the lowering. A clone alone is not a request for fresh name lookup.
* Borrowed views cannot outlive the compilation. Replacing a growable list
  can invalidate its views. A type argument view exposes fixed slots and
  observes replacement of their contents. C API arrays are snapshots of
  handles. Editing the snapshot changes no slots. The nodes themselves
  remain compiler-owned and are invalid after compiler memory release.

## What becomes a semantic fact

Contextual expectations belong to the checker. A missing expectation,
an erroneous result and an unchecked occurrence are different states.
Source checking releases its expectation table on exit. A later check of a
generated factory can record a new expectation in the checker. That table
belongs to the compilation and never travels with an AST clone.
A rejected candidate loses its expression results, tentative selections,
temporary arrow contract and dependent diagnostic work. The next candidate
starts from its entry flow. During generated-code checking, completed
source operands can already carry narrowing facts that no longer exist in
the generated scope. Discarding every type indiscriminately loses those facts.

The checker compares interface accessors with the applied field type.
Reference getters permit covariant results. Primitive results and setter
parameters must match. A writable optional property must accept `undefined`.
A concrete field takes precedence over an optional interface default.
An inherited protected field can back a public accessor. This grants no
extra access on the base class. The subclass exposes only the operations
the interface requires for that protected field.
A local field records the operations it implements
separately from written modifiers. An inherited implementation records the
subclass, applied storage owner and field. Another subclass does not gain
those accessors as a side effect of lookup.

[FieldAccessorPhase](../compiler/lowering/ets/fieldAccessorConstruction.cpp)
consumes the requests after source checking. It binds the generated members,
publishes the new overload group and checks the new methods in their own
flow context. The source group is never repaired by running the source
checker again. Generic bridges retain their declaration identity even when
their names coincide with source storage.

Trailing lambdas, optional chains, omitted arguments, extension receivers
and class calls can have different visible syntax at different hooks.
A checked optional chain must preserve short circuiting and receiver
evaluation count. The [call target phase](../compiler/lowering/ets/extensionAccessorLowering.cpp)
makes receivers, class invocations and trailing arguments explicit for
the staged and native syntax hooks when no typed callable kind is registered.
With a typed callable plugin, the builder consumes the checked call and its
trailing lambda. Plugin-free compilation also consumes checked chains
directly. The [optional lowering](../compiler/lowering/ets/optionalLowering.cpp)
exposes bound selectors for native and staged inspection.

Once a body is [installed](../compiler/tir/value.cpp), the function no
longer owns the source block. Its retained source link is for inspection.
The stackful compatibility path still has dedicated lowerings before it
finishes constructing bodies. Verification here covers stackless execution.

## Typed plugin contract

The [C++ plugin API](../public/include/arkts/plugin.h) exposes checked
identities and operations. Its [callable descriptor](../public/include/arkts/callable.h)
has static lifetime. Metadata stores the kind name. A compiler loading that
metadata needs a matching registration. Neither header includes compiler
implementation types. A native plugin and its host must use a compatible
C++ toolchain and standard library.

* At the parsed hook, register a callable kind and request named imports.
  The compiler constructs their syntax and resolves the new dependencies.
  The compiler identifies annotations by their resolved module and name.
  The plugin chooses which declarations qualify its kind. Accessor
  annotations qualify the value crossing the getter or setter.
* At the checked hook, visit checked functions and calls and register
  transformations. A failed registration callback publishes no plan.
  Register each body once. An entry can use its own parameters as inputs.
  A callable with implicit parameters gets them through its physical entry.
  Register outer calls before nested ones so input capture includes the
  right lazy arguments and lambdas.
* The compiler invokes the registered operations as it builds typed bodies.
  A body callback can bind locals, redirect reads, add an early return and
  map source returns. It must emit the source once. The return mapper can
  build a result but cannot reopen the prologue or emit the source again.
  Forwarding a captured binding preserves writes to its original storage.

Module, declaration and type handles borrow the originating compilation.
A builder is valid only during its callback. Values and new locals belong
to the current body. A plugin that retains data in a deferred operation must
own that data until the operation runs. The [memo plugin](../../runtime/tests/arkui3/memo-plugin/memo.cpp)
uses this contract for runtime calls, positional IDs, subscriptions,
cached arguments and mapped returns.

## Storage choices

Absent annotations and overload groups have read-only empty views. Ordinary
member expressions carry no vector of union selections. Type argument lists
and completed signature substitutions have exact arena storage. Arguments
under construction use temporary storage. Class bodies, blocks and overload
groups can still grow. An arena vector's abandoned capacity contributes to
cumulative allocation even after its elements are gone. Deallocation
accounting uses bytes. It does not measure pages returned to the operating
system.

The C++ AST remains mutable for construction and lowering. The checker
contract is enforced through the separation of APIs and regression tests.
Native C++ with access to implementation pointers remains trusted. There is
no second persistent syntax tree and no guarantee of identity across separate
compilations.

## Regression coverage

See the [public API tests](../test/unit/publicApiRegression_test.cpp),
[source judgments](../test/unit/source_judgment_test.cpp) and
[inherited field execution](../test/runtime/ets/inherited_field_accessor_construction.ets).
The field test snapshots the same tree after binding and after checking,
then runs accessor construction and examines the resulting groups.
The public tests exercise an accepted parsed edit, a rejected shared child,
snapshot independence, a captured trailing argument, and refusal to change
bound or checked syntax. See [AST verification](ast-verification.md) for
coverage and performance results.

## Questions for review

* **Where should the native read boundary end?** A const search preserves
  constness, and source checking no longer constructs accessors. Low-level
  C++ visitors still accept mutable children to install semantic facts and
  construct lowerings. Should we require read-only children for analyses
  and a separate way to record semantic facts in more places? A second
  tree is outside this change.
* **Which plugin views can converge?** The staged and native syntax hooks
  still expose normalized selectors, receivers and explicit arguments.
  Typed plugins can work directly from checked selections. If no consumer
  depends on that normalized syntax, can we remove the extra lowering on
  those paths? A change needs a consumer audit and execution comparisons.
* **Do C readers need snapshots for the whole compilation?** The current
  writable array result must be independent of compiler slots. Repeated
  reads therefore consume arena space until the context is released.
  Would a read-only visitor or a shorter borrowing contract meet the
  remaining clients' needs? A borrowed view cannot silently replace a snapshot.
* **Should a setter-only interface accept a wider field through an adapter?**
  [Language question 19](../../OPEN_LANGUAGE_QUESTIONS.md#19-inherited-setters-and-implicit-field-implementations)
  records the rejected case and the exact-signature rule used today.
