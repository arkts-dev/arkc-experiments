# ArkTS frontend phases

[GetPhaseList](../compiler/lowering/phase.cpp) defines execution order.
[AST ownership](ast-ownership.md) describes the lifetime of syntax, checked
facts and plugin handles. The normal stackless path builds each executable
body once.

## Which programs a phase sees

A source dependency supplies declarations even when its bodies will be
compiled separately. An input is a program being compiled in this invocation.
In a simultaneous build the synthetic root coordinates those inputs.

| Selection | Work |
| --- | --- |
| Source modules and handwritten declarations | Parse syntax, process requested imports and prepare declarations. Imported source can still produce syntax and declaration diagnostics. |
| Prepared programs, including loaded binary declarations | Construct scopes where required, lower enums and resolve names. A binary declaration can supply a signature without an initializer or body. |
| Compilation inputs | Prepare default arguments, run declaration lint, set jump targets, analyze source bodies, check access restrictions and run semantic lint. |
| Dependencies during checking | Check exported signatures and required constant expressions. Resolve declarations needed by the input. A reference inside an unused source body can remain unbound. |
| Programs selected for emission | Generate requested declaration output, prepare call targets and typed bodies, generate bridges and assign physical representations. |

The [selectors](../compiler/lowering/phase.h) skip completed dependencies.
A general traversal includes a metadata program only after its declarations
have been loaded. The metadata loader itself selects metadata programs.

## From parsing to binding

The `plugins-after-parse` hook can request imports and register callable
kinds. `InitModuleLowering` prepares explicit module initialization.
`TopLevelStatements` loads the standard library, parses additional
sources and prepares declarations in each module and namespace. A named
default export refers to its existing binding. A default expression
becomes a constant initialized at the position of the export.

A standalone `initModule("./dependency")` statement names a dependency
before binding. The parser resolves its locator relative to the containing
source file. `InitModuleLowering` uses that target after parsing the
dependency's header. Other expressions use ordinary lookup, including
`let x = initModule()`, `initModule().run()` and `initModule.n++`.
The bundled specification still describes a library function.

For example, the variable in `let count = next()` becomes a field on the
module's global class. The call stays in the module initializer, ordered
with respect to other top-level statements. A function reading `count`
refers to that field.

An identifier is a leaf. Its range covers the spelling alone. The parameter
or variable declarator owns its type annotation and initializer. A rest
parameter has the same structure as an ordinary parameter. Spreading an
argument remains an expression. A leading string literal such as
`"use strict"` is an ordinary expression statement in every function.

A module variable declaration such as `let [a, b] = pair()` becomes one destructuring
declaration in the static block. Each field takes its type and initial value
from the corresponding local. This keeps initializer effects and contextual
typing in one place. An exported variable still needs its own declared type.

The parser keeps `T[]` and `readonly T[]` as array type nodes. The checker
selects `std.core.Array<T>` and `std.core.ReadonlyArray<T>` directly.
Annotation fields retain their fixed storage representation. A written
`Array` follows lexical lookup. The generated constructor and factory calls
below bind their receiver in the standard prelude.

[SyntaxLowering](../compiler/lowering/ets/syntaxLowering.cpp) rewrites
children before their parents. One traversal handles these source forms.

| Source | Result |
| --- | --- |
| `new T[n](value)` | `Array.create<T>(n, value)`. The fill value is evaluated once, including for an empty array. A callable passed by name is a fill value. |
| `new T[n]((i) => f(i))` | `new Array<T>(n, (i) => f(i))`. The written arrow selects the constructor. The original size and initializer retain their source ranges. |
| Ambient index signature | Getter and setter declarations with the written key and element types. |
| Interface property | Getter and, for writable properties, setter. Only a written question mark supplies optional defaults. A required property whose type contains `undefined` still needs an implementation. |
| `c?.f(arg())` | A temporary holds the receiver. The nullish arm yields `undefined`. Only the other arm evaluates the selector and arguments. |
| `let [a, b]: T = expr` | One temporary of type `T` checks and evaluates `expr`. Destructuring reads the result. |
| Expression-bodied arrow | A block with a return. If the explicit result annotation binds to the standard `void`, checking and TIR preserve the effects of the expression and discard its value. |

`DefaultParametersLowering` moves initializers into a callee prologue.
Omission supplies `undefined`. Initializers run in parameter order and can
use earlier parameters. Declaration output retains the original parameter
names and marks optional parameters.

`ScopesInitPhase` publishes module names and prepares source signatures.
A method's parameters and result have scopes before its block has one.
Declaration lint and metadata loading precede
[enum lowering](../compiler/lowering/ets/enumLowering.cpp).

An enum becomes a final class extending `std.core.Enum`. Its static readonly
instances carry a name, ordinal and payload. An explicit base must name a
supported standard type. Otherwise a constant integer or string initializer
determines the base. Numeric casts can contribute to a constant only when
the target still names the standard type. Enum lowering checks lexical
bindings and the names introduced by imports before the binder resolves
those imports. Only initializers see the enum's own members.
On a left-associated chain only the previous result is needed. An omitted
first value starts at zero.
Subsequent implicit values use the preceding integer expression's arithmetic
width. After a runtime initializer, omitted values are rejected. Reading a
module constant in an initializer still performs a runtime read. A binary
declaration can omit the initializer because its producer owns the value.

Enum equality compares instances. `valueOf()` reads the payload,
`valueOf(name)` finds an instance by name, and `fromValue(value)` searches
by payload in reverse declaration order. `values()` returns a fresh fixed
array of the same instances.

`PrepareModuleDeclarations` produces the requested syntax dump. Parse-only
compilation stops here. Otherwise it places the synthetic global class after
imports and removes the simultaneous root's import scaffolding.
`ResolveIdentifiers` binds imports and references in the declarations
prepared so far. A successful wildcard lookup can be reused within the
import pass. See [re-exports](import_export.md#65-re-export).

For a dependency supplied by a checked ABC, each module or namespace
publishes only its immediate names. Qualification opens a namespace.
Resolving a class or interface type binds its header, including bases
and type parameters. The first member query builds the immediate name
tables. Each field type, constructor group and method overload group
binds on demand in the declaring module. A query for all members of a
kind requests the whole group of names of that kind.

Enum base lookup, runtime annotations and conflicts with a module name
can also require a namespace. Source and standalone declaration files
still need their own diagnostics, including checks on unused exports.

## Checked facts and diagnostics

`SetJumpTargetPhase` resolves jump targets from syntax. Method checking
and return type inference request the block scope and bind its references.
A pending constant check in a source dependency can request just the
block's declarations to distinguish local names from built-ins. Methods
in compilation inputs still need checking even when never called.

`CheckerPhase` records selected
declarations, signatures, conversions and control flow on the original
occurrences. Annotation arguments use the types of their declared fields.
Resolution of an interface field uses the substituted accessor type.
`FieldAccessorPhase` constructs and checks any required methods before
semantic lint and declaration output. A field that implements an interface
property remains the public declaration. Its generated getter and setter
provide runtime dispatch and are omitted from embedded declarations.
Explicitly written accessors remain visible.

For a single result, [`FlowTypes::Project`](../checker/flowTypes.cpp)
needs only guards that hold on every path to the requested exits. It
picks one path from the entry to an exit. A guard missing from that path
cannot be common. For each candidate, the checker [walks backwards](../checker/flowAnalysis.h)
from all reachable exits. Every path must encounter the same test and
outcome. Reaching the entry without that test or finding a [later write
to a tested variable](../test/runtime/ets/smart_cast/write_after_guard.ets)
on even one path rules out the guard. Copies of a `finally` block share
the test's source identity. For separate results the checker propagates
guards forward once and reads the facts at each exit.

The checker matches each object literal method against the applied target
signature. Missing overloads are diagnosed at the literal, including
inherited abstract methods. A field-only implementation can use a unique
inherited default. A method can have a body, an inline arrow or a
compatible function value. The last form evaluates the expression once
in literal order and stores the result in a readonly field. The generated
method calls that value, preserving its bound receiver and rest arguments.

For a union receiver the checker proves that each runtime guard selects
a valid receiver for the chosen operation. It retains the applied method
or accessor and the final unconditional case. Updates need both the read
and write plans. Structural iteration uses the same selection rule for
`$_iterator`. TIR evaluates each operand once and emits the checked branches.

For `interface I { name?: string }` a class can omit the field. If it
supplies the field, its type must match `string | undefined`.
`interface J { name: string | undefined }` requires an implementation.
The question mark controls omission. The resolved type controls matching.
The default getter returns `undefined`. The default setter throws the
standard `InvalidStoreAccessError`, even if the module shadows that name.
A literal has real storage for omitted mutable properties and accepts
subsequent writes.

The [constant evaluator](../checker/constantValue.cpp) computes values for
known operands. The [checker](../checker/constantFacts.cpp) supplies the
operands and owns the facts. A literal retains its spelling. No pass replaces
expressions with literals to make a later phase accept them.

* Unary and binary operators keep their checked operation types when a
  constant result acquires a different contextual type. For example,
  `const x: byte = ~16` applies the complement at `int` width before narrowing.
  In `const x: long = 2147483647 + 1`
  the addition wraps at 32 bits and the result widens to `long`. Giving one
  operand type `long` changes the addition itself.
* An earlier immutable local can supply a value. A field access, call or
  module read can have observable effects. A runtime initializer is valid
  in an enum with an established base. Annotation metadata still requires
  a representable value.
* Integer division and remainder can report a known zero divisor when both
  operands have values. With a runtime numerator the operation remains in
  the typed body, including evaluation of the numerator and the exception.
* The checker uses values for tuple indices, array dimensions, conditional
  flow, finite switch coverage and annotation data. It checks operands in
  unreachable code for required diagnostics.
* During syntax preparation the compiler records candidate operations in
  skipped source dependencies and the original dimensions of initialized
  arrays. Validation uses the completed lexical scopes and releases the
  pending lists for each program.
* The module initializer check distinguishes a declaration initializer from
  an ordinary assignment. An assignment of a literal is still executable.
  Static fields and blocks retain declaration order.

Metadata serialization and `DeclGenPhase` capture checked declarations
before executable lowering. The declaration phase runs for standard library
generation or requested declaration output. Binary declaration text
uses the source-facing fields. Annotation emission reads supplied
arguments and defaults from the checked declarations. The checker validates
access restrictions, including implicit super calls, before declarations are
written. `CallTargetPhase` precedes the `plugins-after-check` hook.

## Executable bodies

The [native plugin API](../public/include/arkts/plugin.h) exposes checked
identities. A plugin registers typed operations for inputs, bodies and call
arguments. The compiler checks the physical signatures including implicit
parameters. Bridges forward those parameters with converted source arguments.

[BuildTypedBodies](../compiler/tir/build.cpp) uses the selected overload and
applied types. Receivers precede arguments. A compound update evaluates its
receiver and key once. A discarded result still performs runtime checks.
The builder packs rest arguments, expands spreads, converts conditional arms,
and can emit constants for pure expressions. String concatenation joins
adjacent constant parts on the left spine. A grouped right operand retains
the order of its calls, conversions and exceptions.

Some expressions need several typed operations to preserve this order.

* For `receiver()[key()] += rhs()`, the receiver and key are saved, the
  old value is read and converted, then the right operand is evaluated.
  The result is converted to the storage type before the write.
* Union member access uses the field, accessor or method selected for
  each receiver type. The dispatch shares the original receiver.
* A map literal allocates one destination and visits its entries in
  source order. A spread calls the source map's virtual `forEach` with a
  callback that writes to the destination.
* A function value retains its checked signature. A `FunctionN` call
  evaluates the arguments in order before packing them.
* Ordered string comparisons call `String.compareTo` once and compare the
  result with zero.

Flow analysis and type checking visit left-associated eager operators
iteratively. The flow graph records the left conversion before the right
operand and a separate exit for each expression. Logical operators keep
their short-circuit paths. The typed builder can start at a folded prefix
and uses the checked operation width at each remaining step.

The compiler shares local write analysis with nested closures.
A lazy argument also creates a capture boundary. If all uses of
an immutable local primitive or string can use a checked constant with
the binding's type, a closure can omit its slot. Ordinary reads within
the declaring function still use the local. Mutable cells and object
identity survive capture.

### Allocation lowering

`BuildTypedBodies` binds capture and parameter slots, builds immutable
closure bodies and leaves a typed allocation at each use. A completed
body contributes its closure plans and interface literals to the two
lowerings below. An unsuccessful build publishes neither.

* [InterfaceObjectLiteralLowering](../compiler/lowering/ets/interfaceObjectLiteralLowering.cpp)
  creates a class when a module constructs a field-only literal of an
  interface or abstract class. Each module uses one class per nominal
  declaration across all parts, aliases and type arguments. This also
  applies when several modules share an ABC. The generated class uses
  the checked bounds of the original type parameters. The client owns
  both the readonly constructor and the mapping from field names to slots,
  so reordering fields in a replacement library cannot swap their values.
  Initializers still run once in source order.

  Exporting a type alone adds no [implementation class](literal-implementations.md).
  Generated names are absent from declarations. Clients that referenced an older library's
  synthetic constructor must be rebuilt before that class is removed.
  Literals with method bodies keep individual classes for their methods
  and captures. Building those bodies can add more literals and closures.
* [ClosureLowering](../compiler/lowering/ets/lambdaLowering.cpp) installs
  the prepared bodies, generates closure classes and invocation adapters,
  and resolves allocations to constructor calls. Method references reuse
  their selected targets. Lifted methods are published to the member
  table once per owner. The binder and checker process the new class
  declarations here. Source bodies keep their checked operations.

Both lowerings record replacements by allocation identity. `Unbox` reads
these replacements when building physical bodies. The original typed
values stay immutable. Only stackful compilation runs the compatibility
passes for updates, async methods, boxed locals, syntax-based closure
conversion and residual body construction.

The checker selects inherited implementations in the declaration's type
parameter scope and checks erasure conflicts. A field supplies its accessor
signatures during field lowering. Generated classes supply their methods when
created. The bridge phase uses these bindings and checks collisions between
different calling conventions once plugins have supplied their hidden inputs.
`Unbox` assigns
physical slots and verifies typed bodies. Physical lowering, verification
and emission walk the left side of arithmetic chains iteratively. Each
step retains its own source origin, conversions and evaluation order.
Diagnostic finalization precedes emission.
See the [verification report](lowering-verification.md) for measurements.
