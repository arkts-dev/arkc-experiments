# AST ownership in the ArkTS frontend

A compilation advances once. A source change after binding needs a fresh
compilation. There is no public syntax repair operation, phase rewind or
generic invalidation protocol. The public `AstNodeRecheck` entry and its
compiler implementation were removed.

## What a reader can rely on

The [phase list](../compiler/lowering/phase.cpp) defines the order. The
compiler calls native plugins after parsing and after checking. A hook
borrows the context. Only the compiler advances or releases it.

| Point | Meaning | Permitted work |
| --- | --- | --- |
| Parsed, after-parse hook | Parser output can contain recovery nodes. Dependencies can have their own roots. | Request named imports and register callable kinds. The compiler constructs and resolves the imports. |
| Scope construction and desugaring | Module, declaration and parameter forms can change. Desugaring can consume its input. | Explicit lowerings construct or move syntax and create the scopes required by new declarations. |
| Bound | Lexical declarations and references are available. Member lookup and overload selection can still depend on types. | Look up lexical names. |
| Source checking | The checker receives the bound occurrences. | Record types, selected declarations, applied signatures, conversions, storage, control flow and diagnostics. Keep child order, parents and written modifiers unchanged. |
| Checked, after-check hook | Field accessors have been constructed. The compiler has generated any requested declarations. | Inspect selected signatures and register typed transformations. |
| Typed bodies and emission | Each installed body has a single executable representation in the context. | Transform and verify typed bodies before emission. |

Check diagnostics and the evidence required by the consumer. A state name,
a type pointer or a node address alone cannot establish that an operation
succeeded. An erroneous type represents failed checking. Flow can exclude
a branch while the checker still visits it for diagnostics. A skipped
operand may lack a type. Instructions for that path cannot be inferred
from its syntax. A method reference requires a selected declaration, and a
call requires the selected invocation contract.

An [ETSD dependency](declaration-compilation.md#what-an-interface-preserves)
has a root for its module header, module and namespace imports, and local
export lists. The compilation retains one immutable buffer per file.
Named imports and forwarded names refer to a shared module request.
The directory indexes declarations by module or namespace member name.
A lookup can load an independent syntax unit, desugar it and install its
declarations in the existing scope. The namespace itself is indexed and
its members have separate ranges. A class has all its syntax when it first appears.
Member binding can still wait. Traversing the root alone cannot enumerate
the public API. Use export lookup to resolve a name.

Simultaneous input uses a synthetic main program and separate source modules. Module lowering
drops the synthetic placeholders and puts the global class immediately
after the last import. Binding can then visit declarations in the order it
needs without sorting the tree it receives. The compiler sets jump targets
after binding and before source checking.

An expression can have a [checked constant value](../checker/constantFacts.cpp)
without being a literal. The checker records successful evaluations on the
original occurrences. In particular, a known condition can affect flow even
when the compiler retains both arms for diagnostics. A typed operation uses
the selected arithmetic width before any conversion to the destination.

## Structure, source ranges and lifetimes

* A live child has one owner. A module is a root only when its program
  points back to it. A detached expression, copied block or former body
  has no such status. A source range identifies where an occurrence came
  from. Its parent identifies where it is now. Binding uses lexical scopes.
* Use `Iterate` to visit immediate children. A `FindChild` search on a
  const root supplies const nodes to the predicate and returns a const node.
  Use `RewriteChildren` for immediate replacements. Recursive rewrites
  run the same ownership logic before entering a replacement. The old
  child is detached unless the callback has moved it under a wrapper.
  The replacement keeps its own range. Nodes carry no rewrite history.
  Traversal skips overload references owned by another declaration.
  Resolution can follow those references separately.
* Re-exports own their import declaration. Ordinary traversal reaches it
  once. Scope initialization visits the re-export specifiers without
  declaring forwarded names as locals. A namespace qualifier belongs to
  the export only. See [re-exports](import_export.md#65-re-export).
* The parsed interface field owns its type annotation. Its name is an
  identifier without a type child. During desugaring each accessor gets
  its own annotation. An interface accessor retains its declared property
  for checking and declaration output. A concrete accessor identifies its
  backing field, which may be inherited. Grouping overloads preserves the
  binding of each accessor.
* A defaulted parameter has a possibly undefined incoming slot and an
  initialized binding in the parameter scope. The body owns the default
  expression in its leading declaration. Each such declaration identifies
  the parameter it initializes. The binder visits them in parameter order.
  TIR supplies the initialized values to body transforms before memo lookup.
* A module initializer names its destination field even if a duplicate
  declaration prevented binding. A destructured field gets its type from
  the corresponding local. Static blocks keep their lexical scopes and run
  after immediate initializers, regardless of their positions in the file.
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
  observes replacement of their contents. All nodes remain compiler-owned.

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

The checker compares interface accessors with the [applied field type](../../OPEN_LANGUAGE_QUESTIONS.md#19-inherited-setters-and-implicit-field-implementations).
An implementing field must match the property type exactly. This includes
`undefined` for optional properties and applies equally to readonly fields.
Explicit getters can still return a narrower reference type.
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

The [call target phase](../compiler/lowering/ets/extensionAccessorLowering.cpp)
materializes missing arrow parameters and binds extension receiver references.
It leaves trailing lambdas, omitted arguments and the receiver at each call
in their checked form. Typed body construction handles these calls and
class invocations. [Syntax lowering](../compiler/lowering/ets/syntaxLowering.cpp)
has already made the single receiver evaluation and the nullish branch of
an optional chain explicit. The same rules apply with or without a plugin.

Once a body is [installed](../compiler/tir/value.cpp), the function no
longer owns the source block. Its retained source link is for inspection.
The stackful compatibility path still has dedicated lowerings before it
finishes constructing bodies. Verification here covers stackless execution.

## Typed plugin contract

The [C++ plugin API](../public/include/arkts/plugin.h) exposes checked
identities and operations. Its [callable descriptor](../public/include/arkts/callable.h)
has static lifetime. Compiling a client against an ETSD interface requires
the same callable registration as the producer. Overload identities
include the callable kind name. Neither header includes compiler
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
The plugin tests check the registration windows, failed plan rollback,
deferred body transformations, source arguments and a single lint pass.
The [AST verification report](ast-verification.md) includes the migration
to the native SDK driver. [Lowering verification](lowering-verification.md)
uses that driver on both sides of the comparison.

## Questions for review

* **Where should the native read boundary end?** A const search preserves
  constness. [`Iterate`](../ir/astNode.h) still exposes
  mutable nodes to readers of a const tree. The const vectors returned by
  [`Arguments`](../ir/expressions/callExpression.h) and
  [`Body`](../ir/base/classDefinition.h) protect membership only. Their
  elements and the trailing lambda remain writable through pointers.
  Structural operations such as `SetParent`, `SetCallee` and
  [`StatementsForUpdates`](../ir/statements/blockStatement.h) are available
  to any caller with a mutable node.

  Should readers receive const nodes throughout traversal, including
  list elements? Binding and checking would have separate access
  to semantic facts. Only construction and lowering would have access to
  structural edits. This can be done without a second tree.
