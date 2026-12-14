# Language questions

## 1. Finite tuple rests in arrow subtyping

**Decision.** Decided.

**Implementation.** Implemented.

An arrow with a rest parameter is a subtype only of an arrow that also has a rest
parameter. This includes finite tuple, empty tuple, and optional rest forms. An arrow
with an optional parameter cannot become a subtype of a zero-parameter arrow.

## 2. Switch case admission

**Decision.** Decided.

**Implementation.** Implemented.

Check every case expression using the language's loose equality rules. Evaluate the
discriminant once and preserve case evaluation order and fallthrough.

## 3. Bridges that collide with inherited methods

**Decision.** Decided.

**Implementation.** Implemented.

```ets
class Token {}
class Parent { read(value: Object): int { return 11; } }
interface Entry<T extends Object> { read(value: T): int }
class Child extends Parent implements Entry<Token> {
    read(value: Token): int { return 22; }
}
```

Reject a class if an adapter would override a different inherited method, including an
inherited final method.

## 4. Ordinary overloads matching one interface entry

**Decision.** Decided.

**Implementation.** Implemented.

```ets
interface I { read(value: string): int }
class C implements I {
    read(value: Object): int { return 1; }
    read(value: string): int { return 2; }
}
```

Reject a class when several of its methods implement one interface method.

## 5. Several source methods requiring one bridge

**Decision.** Decided.

**Implementation.** Implemented.

```ets
interface Entry<T> { read(value: T): Object }
class Reader implements Entry<string> {
    read(value: string): string { return "first"; }
    read(value: Object): Object { return "second"; }
}
```

Select a unique source implementation before generating or reusing an adapter.
Declaration order and matching emitted signatures cannot resolve ambiguity.

## 6. Several overrides of one class method

**Decision.** Decided.

**Implementation.** Implemented.

```ets
class Parent { read(value: string): int { return 0; } }
class Child extends Parent {
    read(value: string): int { return 1; }
    read(value: Object): int { return 2; }
}
```

Reject a class when several of its methods override the same inherited class method.

## 7. Unrelated interface defaults

**Decision.** Decided.

**Implementation.** Implemented.

```ets
interface A { read(): int { return 1; } }
interface B { read(): int; }
class C implements A, B {}
```

A default from one interface can override a declaration only when its declaring
interface is a subtype of the interface that owns the declaration. An abstract class
method can implement an interface method. A concrete class still needs a concrete
implementation.

## 8. Union calls with different argument conversions

**Decision.** Decided.

**Implementation.** Implemented.

```ets
enum E { V = 1 }
class A { f(value: int): Object { return value; } }
class B { f(value: Object): Object { return value; } }
function call(value: A | B): Object { return value.f(E.V); }
```

A union receiver call requires all selected methods to apply the same conversions to the
arguments. Reject the call if argument conversions differ.

## 9. Union calls with crossed parameter types

**Decision.** Decided.

**Implementation.** Implemented.

```ets
class A { f(x: string, y: Object): int { return 1; } }
class B { f(x: Object, y: string): int { return 2; } }
function call(value: A | B): int { return value.f("a", "b"); }
```

A union receiver call is valid when every selected method accepts the same typed
arguments under the shared conversion rule. The parameter types need no common ordering.

## 10. Competing implementations after generic substitution

**Decision.** Decided.

**Implementation.** Calls use first-match overload resolution after substitution.
Inheritance checks diagnose conflicting inherited method contracts.

```ets
class A {}
class B extends A {}
interface I<T extends A> {
    f(x: T): string { return "first"; }
    f(x: B): string { return "second"; }
}
let value: I<B>;                       // valid type application
class C implements I<B> {}            // compilation error
```

A generic type application is valid when its arguments satisfy its bounds. If two
overloads accept the same arguments after substitution, a call selects the first
applicable declaration. A class can inherit that overload group unchanged. The
checker requires inherited interface contracts to have valid implementations.

## 11. Explicit child overrides of substituted overloads

**Decision.** Decided.

**Implementation.** Implemented. The checker diagnoses the conflicting contracts
when the child declares a method that overrides both.

```ets
class A {}
class B extends A {}
class Parent<T extends A> {
    read(x: T): string { return "first"; }
    read(x: B): string { return "second"; }
}
class Child extends Parent<B> {
    read(x: A): string { return "child"; }
}
```

Reject a new overriding declaration that targets distinct overloads whose parameter
contracts coincide after substitution. Preserve override relationships already established
in the generic declaration.

## 12. Stdlib declarations exposed by erasure checks

**Decision.** Open.

**Implementation.** Individual declaration conflicts are handled in source.

Further policy for standard-library APIs with inherited declaration conflicts is open.
Source declarations must meet the ordinary language rules.

## 13. Character update operators

**Decision.** Decided.

**Implementation.** Implemented.

Character updates require character addition. While `char + char` is invalid, reject
character updates.

## 14. Declared arrow call contracts after flow narrowing

**Decision.** Superseded by question 16.

**Implementation.** See question 16.

Question 16 defines which signature governs a call through a flow-refined arrow value.

## 15. Inferred return contracts for nonreturning declarations

**Decision.** Decided for named declarations and explicit throwing arrows. Broader inference is open.

**Implementation.** Implemented for the decided cases.

```ets
class Base { f() { throw new Error(); } }
class Child extends Base { f(): void {} }
```

A named function or method with no result infers void, including when its body throws.
An arrow with no return statement and only throwing completion can infer never when its
body contains an explicit throw. Broader inference of never remains open.

## 16. Calls through an initializer's arrow signature

**Decision.** Decided.

**Implementation.** Implemented.

```ets
let f: (x: int, y: int) => int = (x: int) => x;
f(1);                         // valid: current smart type has one parameter
f(1, 2);                      // compilation error: too many arguments
```

Use the flow-refined arrow type to check calls and report overapplication as a
compilation error. Whether to treat extra arguments as a warning is open.

## 17. Unreachable returns as contextual class hints

**Decision.** Decided.

**Implementation.** Implemented.

```ets
class C { value: boolean = false; }
function make() {
    let example: C = { value: true };
    if (false) { return example; }
    return [{ value: true }][0];
}
```

An unreachable return does not contribute an inferred result or provide context for
another return expression. Supply a result annotation when a returned class composite
needs a target type.

## 18. Frontend folding across reflection boundaries

**Decision.** Decided for equality emission and the validity of runtime observations.

**Implementation.** Deferred.

```ets
class C {
    nullish(value: Object): boolean { return value == null; }
}
```

The equality operators should emit their corresponding ETS instructions outside
primitive numeric comparisons. Reflection can pass undefined to reference parameters. A
runtime test establishes a fact about its observed value, and a later read can reuse it
only when that value remains stable.

## 19. Inherited setters and implicit field implementations

```ets
class Item {}
interface Base { item?: Item; }
interface Derived extends Base { item: Item; } // error here
function clear(x: Base) { x.item = undefined; }
```

**Decision.** Reject the extension at the declaration of `Derived`. A caller
can pass a `Derived` to `clear`, which would write `undefined` into a property
whose getter promises `Item`. The derived setter must accept every value the
inherited setter accepts, even if no object of type `Derived` is constructed.

**Implementation.** The checker diagnoses the incompatible setter on `Derived.item`,
including when the base property comes from an instantiated generic interface.
The rules for redeclaring an inherited writable property as readonly remain open.

An explicit `get item(): Item` together with `set item(value: Item | undefined)`
is valid. This setter accepts every call allowed through `Base`. Its
implementation can throw on `undefined` before changing the stored `Item`.
The checker accepts this pair.

**Open.** If the explicit setter takes only `Item`, may it introduce an
overload alongside the inherited setter? The checker currently accepts
`derived.item = undefined` through the inherited setter in that case.

## 20. Overloads with equal emitted parameters and distinct returns

**Decision.** Decided.

**Implementation.** Implemented.

```ets
class Reader {
    read(value: int[]): int { return 11; }
    read(...value: string[]): string { return "second"; }
}
```

Two overloads cannot have the same emitted parameter list. A rest parameter occupies one
emitted slot. Return types do not distinguish overloads. Covariant return overrides are
governed by the overriding rules.


## 21. Ambient declarations

**Decision.** A `.d.ets` file declares the API of a module. Its declarations, including
members of classes and namespaces, are implicitly ambient. The explicit `declare`
modifier is invalid in every source file.

**Implementation.** The source loader classifies declaration files before parsing.
Declaration generation omits the modifier.

```ets
// api.d.ets
export function capset(...p: [number]): void;
```

## 22. When can a program create or test a fixed array?

```ets
const a: FixedArray<int> = [1, 2];
const b = new FixedArray<int>(2, 1);
const c = new FixedArray<int | undefined>(2);
```

**Decision.** Decided. All three declarations compile. The compiler checks the values in
`a` and `b` against `int`. The filled constructor evaluates its initializer once, even
for length zero. Both slots of `c` initially contain `undefined`.

| Source | Compiler behavior and reason |
| --- | --- |
| `new FixedArray<int>(2)` | Error. An unfilled VM array of boxed integers has element type `Int \| undefined`. |
| `new FixedArray<"yes" \| undefined>(2)` | Error. The VM array allows any string or `undefined`. An unfilled constructor requires that exact element type. |
| `[1, 2] as FixedArray<int>` | Accepted without a warning. The compiler uses `int` to check each element of the literal. |
| `x as FixedArray<int>`, for `x: Any` | Unchecked-cast warning. The VM can check the array class, but a slot may still contain `undefined`. |
| `x instanceof FixedArray<int>`, for `x: Any` | Error for the same reason. Both `as` and `instanceof` accept `FixedArray<int \| undefined>` without a diagnostic. |

```ets
function first<T>(xs: FixedArray<T>): T { return xs[0]; } // OK
function one<T extends Object>(x: T): FixedArray<T> { return [x]; } // error
function row<T extends Object>(x: T): FixedArray<Array<T>> { return [[x]]; } // OK
```

`first` reads an existing array. To create `[x]` in `one`, the compiler would need the
caller's choice of `T` to choose the VM array class. In `row`, every outer element has
VM class `Array`, whatever the caller chooses for `T`.

**Implementation.** The compiler enforces these rules. If an unchecked cast lets a
program view an undefined slot as an `int`, reading that slot throws `NullPointerError`,
even for a statement that discards the value, such as `xs[0];`.

## 23. Which array does a function receive for its rest arguments?

```ets
function collect<T>(...xs: FixedArray<T>): FixedArray<T> { return xs; }
function empty<T>(): FixedArray<T> { return collect<T>(); }

const direct = collect<string>();  // returns an empty array of strings
const forwarded = empty<string>(); // the body of empty is rejected
```

**Decision.** Whenever the compiler creates a fixed array for rest arguments, it must
know the VM array class required by the receiving function. Apply the same
`HasKnownArrayClass` check in two places.

1. At a direct call, check the array even when no rest arguments are supplied.
   `collect<string>()` is legal. Reject `collect<T>()` in the body of `empty` because
   the required class depends on the caller's choice of `T`.
2. At an arrow or method reference, check any rest array its generated `invoke` method
   must create. If the class is unknown, report the error on the arrow or reference.
   In the example below, reject the arrow in `make`. A parameter of type
   `FixedArray<Array<T>>` passes this check because the element class is always `Array`.

```ets
function make<T extends Object>(): (...xs: FixedArray<T>) => FixedArray<T> {
    return (...xs: FixedArray<T>): FixedArray<T> => xs;
}
const xs = make<string>()("value");
```

**Implementation.** The checker rejects the empty call in `empty` and the arrow in
`make`. It checks a function reference after applying its explicit type arguments or
binding its receiver. Creating a reference to `collect<string>` is legal.

Forwarding the caller's array to the arrow body is safe only when it permits the
writes the body can make. For example, an arrow that takes `...xs: FixedArray<Object>`
may store `new Object()` in `xs[0]`, even when called through a function type that
accepts only strings.

**Spread arguments.** When the rest parameter is `FixedArray<Object>`, the caller
creates a fresh `FixedArray<Object>` and fills it with the supplied elements.

```ets
function put(...items: FixedArray<Object>): void { items[0] = new Object(); }

const words: FixedArray<string> = ["a"];
put(...words);
```

This call supplies the same argument as `put("a")`. The assignment inside `put`
succeeds and `words[0]` remains `"a"`. Cloning `words` would create a string
array for `items`, and the assignment would throw.

```ets
function copy<T>(xs: FixedArray<T>): FixedArray<T> { return collect<T>(...xs); }
const strings = copy<string>(words);
const objects = copy<Object>(words);
```

**Decision deferred.** How should the compiler handle this spread inside `copy`,
where `T` is erased? Both calls pass the same array to `copy`. Its body must create
a string array for the first call and an object array for the second. The VM does
not pass `T` to `copy`. Today the compiler accepts both calls, allocates using
the erased bound, and the caller's check on the returned array throws.

The ArkUI SDK's `ObservableArray<T>.toSpliced` passes its own rest parameter to
`super.toSpliced(start, count, ...items)`. The override receives an array that its
caller has already created. In current programs a generic caller can already supply
an array of the erased bound, as `copy` does above. The declaration of `items`
alone therefore cannot establish its VM class.

The standard library implements each `Array<T>.toSpliced` overload independently.
A subclass override of the variadic overload receives calls to that overload. Calling
the inherited one-argument overload copies the requested prefix for every `T`.

## 24. What can `await` return when `resolve` receives a promise through an `Object` parameter?

```ets
async function show(value: Object): Promise<string> {
    const p = new Promise<Object>((resolve, reject) => resolve(value));
    const obj: Object = await p;
    return obj.toString();
}
```

**Decision.** An `await` expression has type `Awaited<T>` for an operand of type
`T`. A parameter of type `Object` can hold a `Promise<null>`. Its awaited value
cannot be assigned directly to `Object`. The same restriction applies to
`function f<T extends Object>(x: Awaited<T>): Object { return x; }` because
`f<Promise<null>>(null)` supplies a null argument. `Awaited<Any>` is `Any`.
Since `Promise<Any>` is an `Object`, covariance gives `Awaited<Object>` the
same range. The declaration of the promise constructor's `resolve` callback
remains open.

**Implementation.** The checker rejects the initializer of `obj` above.
Awaiting `p: Promise<Object>` gives `Awaited<Object>`. If `value` is a
`Promise<null>`, the outer promise adopts its fulfillment value and awaiting
it produces `null`. The VM stores that same value for both `Promise<Object>`
and `Promise<Object | null>`.

This also affects classes with their own `then` method. An `Array<int>` subclass can
implement `PromiseLike<null>` and pass `null` to its fulfillment callback. Passing that
instance to `resolve` through a parameter declared as `Array<int>` produces the same
failure when the caller tries to read the result as an array.

The open resolver contract also affects `.then()` directly.

```ets
function wrap(x: Object): Promise<Object> {
    return new Promise<Object>((resolve) => resolve(x));
}
const outer = wrap(Promise.resolve<null>(null));
const observed = outer.then<boolean>((x: Object | null) => x === null);
```

`observed` fulfills with `true`. Should resolving through the plain-value
parameter adopt the inner promise or store it as a value? If it adopts the
promise, the public result contract must allow the adopted payload or the
resolver must reject the input.

## 25. What element type does `Promise.all` give an array with an undefined slot?

```ets
async function first(): Promise<int> {
    const slots = new FixedArray<int | undefined>(1);
    const numbers = await Promise.all(slots);
    return numbers[0];
}
```

**Decision.** For the fixed-array overloads of `all`, `allSettled`, `any` and `race`,
the type argument must include `undefined` when an input element may be `undefined`.

**Implementation.** The compiler infers `Array<int | undefined>` for `numbers` and rejects
the return in `first`. An explicit `Promise.all<int>(slots)` is also rejected. For
`xs: FixedArray<int>`, awaiting `Promise.all(xs)` still gives `Array<int>`.

## 26. What should an empty box return?

**Decision.** A generic `Box<T>` requires an initial value of type `T`.
Remove the zero-argument constructor. `new Box<string | null>(null).get()`
returns the supplied `null`. Standard library code representing an absent
value should use `undefined`. A container should not introduce `null` into
a program whose caller did not supply it.

**Implementation.** The constructor takes a `T`, and `get()` reads a field of
type `T`. For a captured reference local awaiting its first assignment, the
frontend can allocate storage that includes `undefined`. An explicitly
supplied `null` survives capture.

## 27. Which callbacks can a process event accept?

```ets
StdProcess.on("uncaughtError", (error: Error, source: Object): void => {});
```

Registration throws `ClassCastError`. This callback needs two arguments. The
uncaught-error handler receives one `Object`. The unhandled-promise-rejection
handler receives an `Error` and an `Object`.

**Decision.** Deferred. Event-specific overloads would reject this call during
compilation and affect callers whose event name is a union of the two names.

**Implementation.** The public `on` declaration accepts either callback for either
event. It casts the callback to the selected handler during registration.

## 28. What happens when no case of an exhaustive switch matches at runtime?

```ets
enum Choice { A = "a", B = "b" }
function choose(x: Choice): int {
    switch (x) { case Choice.A: return 1; case Choice.B: return 2; }
}
```

**Decision.** The compiler checks the possible values of the discriminant
at the switch.
Both cases in `choose` return an integer. The unmatched path throws
`NeverError` if reached. An explicit `default` handles an unmatched value. A missing case that leaves an integer-returning
function without a return must be diagnosed at compile time. A partial
switch over a finite set of values also warrants a warning when falling
through is legal, including in a function returning `void`.

**Implementation.** A partial switch over `Choice` produces warning
`W192773`. A missing return also produces error `ESE0104`. If every
case is covered, the compiler emits the throw on the unmatched path,
including inside a lambda. Falling through from the final case still
continues after the switch.

**Enum cases.** An enum member access is not a constant expression. Outside
the enum declaration, the compiler must make no language decision from
the values assigned to its members. For `enum E { A = 1, B = 1 }`, a switch
with only `case E.A` warns that a case is missing. Listing both names covers
the enum. At runtime, `E.B` matches the first case because the values compare
equal.

**Deferred enum fixes**

1. Given `function take(i: int)`, a caller compiled with `Code.A = 1`
   passes `1` in `take(Code.A)` even when the loaded enum defines
   `Code.A = 2`. An explicit
   `Code.A.valueOf()` reads `2`. Both conversions should read the loaded
   member. [Enum conversion lowering](frontend/compiler/lowering/ets/enumPostCheckLowering.cpp)
2. The compiler accepts `enum Other { B = Code.A }` by copying the value
   when both enums are in one source file. Moving `Code` to an imported
   module makes the same initializer fail. Checking this expression must
   use the same rule across module boundaries. [Constant expression lowering](frontend/compiler/lowering/ets/constantExpressionLowering.cpp)

## 29. Does an optional chain need a member when its receiver can only be null or undefined?

```ets
class Leaf {}
function absent(x: null): undefined { return x?.missing; }
function maybe(x: Leaf | null) { return x?.missing; }
```

**Decision.** Accept `absent` and warn that the receiver can only be null or
undefined. Reject `maybe` because lookup can execute and `Leaf` has no such member.

**Implementation.** The compiler evaluates the receiver once. When the chain
short-circuits, it skips both indexed lookups and call arguments. Independent
errors in those expressions, such as a misspelled member on another object,
still receive diagnostics.

## 30. Can a mutable copy of a string later hold a spelling excluded by a guard?

```ets
function f(s: string) {
    if (s === "stop") { return; }
    let t = s;
    t = "stop";
}
```

**Decision.** Accept the assignment. A guard restricts the initial value of
`t`, but the inferred type of a writable local can be widened to `string`.
An explicit annotation determines which writes the local accepts. The policy
for inferred return types is open (question 40).

**Implementation.** The inferred write type of `t` is `string`. A spelling
comparison concerns the value read by the test. For `T extends string`, a
copy of a value of type `T` still requires a write compatible with `T`.

## 31. Should ArkTS provide Partial, Required and Readonly utility types?

**Decision.** Remove the three built-in types. Express optional inputs,
validated data and read-only object access with declared types. Preserve
ordinary readonly members, readonly collections and `ReadonlyArray<T>`.
Rebuild libraries with metadata from the previous format and bytecode that
references generated partial classes.

**Implementation.** The compiler resolves these names as ordinary identifiers.
It no longer builds partial classes or projects the members of an object type.

## 32. What should an empty fulfilled result contain?

```ets
const result = new PromiseFulfilledResult<string>();
const value: string = result.value;
```

**Decision. Open.** Removing the empty constructor would require callers to
provide the value promised by `T`. Widening the field to `T | undefined` would
also affect callers that supply a value, including consumers of `Promise.allSettled`.

**Implementation.** The empty constructor leaves `value` undefined. The checker
permits this because it exempts mutable fields of type `T` from definite
assignment when the upper bound admits undefined. The same exemption permits
the inactive protected field in `Either<L, R>` to remain uninitialized.

The same choice affects user-defined classes. For example, the checker accepts
`class Slot<T> { value: T; }` and a function declared to return `string` that
returns `new Slot<string>().value`. Should the checker require the constructor
to initialize this field whenever `undefined` is not valid for every permitted
`T`? A class that needs an empty slot could declare `value: T | undefined`.

## 33. Can a guard on a readonly field narrow a later read of that field?

```ets
class Leaf {}
final class Holder {
    readonly leaf: Leaf | undefined;
    constructor(leaf: Leaf | undefined) { this.leaf = leaf; }
}
function check(h: Holder) {
    if (h.leaf === undefined) { h.leaf!.missing(); }
}
```

**Decision.** Smart-casts apply to local variables and parameters. The second
read of `h.leaf` has type `Leaf | undefined`, even though the field is readonly.
The assertion gives `h.leaf!` type `Leaf`, so the checker must report that
`Leaf` has no member `missing`. If the function first copies the field to a
local and tests that local, the checker can also warn that asserting the
local in the undefined branch will throw.

**Implementation.** The checker reports the missing member in both forms.
Only the test on the local copy produces the nullish-assertion warning.

## 34. Can a field value identify which class a local variable holds?

```ets
final class One { readonly kind: "one" = "one"; value(): int { return 1; } }
final class Two { readonly kind: "two" = "two"; }
function read(x: One | Two): int {
    if (x.kind === "one") { return x.value(); }
    return 0;
}
```

**Decision.** Reject `x.value()`. Testing the value of `kind` does not
identify the receiver's class. The caller can test `x instanceof One` or
explicitly assert `x as One` before accessing the method.

**Implementation.** The checker rejects the call, including when the
comparison is saved in a boolean.

## 35. Can an assignment inside a lambda establish a captured variable's type in the caller?

```ets
function setValue(x: string | undefined): string {
    const set = (): void => { x = "ok"; };
    set();
    return x;
}
```

**Decision.** Reject the return. A call through a local function value does
not establish a type for the captured variable in the caller. A local
that a nested function or class can write keeps its declared read type.
A callback also reads the declared type of a captured slot if its owner
can still write the slot while the callback runs. To narrow the value,
copy it into a local and test the copy.

**Implementation.** The checker requires a stable slot for facts from
predicates, casts and nullish assertions. It checks which writes can
follow callback creation in the owning body. A directly invoked
synchronous arrow can inherit its caller's facts after checking the
argument effects, since the caller waits for the arrow to return.

## 36. Which relationships between local variables survive a control-flow join?

```ets
function saved(x: string | undefined): string {
    const present = x !== undefined;
    return present ? x : "absent";
}
function repeated(flag: boolean): string {
    let x: string | undefined = undefined;
    if (flag) { x = "ok"; }
    return flag ? x : "absent";
}
```

**Decision.** Accept both functions. The saved comparison in `saved`
establishes that `x` is present. In `repeated`, testing the same flag again
selects the path that assigned `"ok"`. A write that breaks the relevant
relationship invalidates the inference.

These are minimum guarantees. A checker may establish more precise facts
when they hold on every execution reaching the use. Question 46 gives a
further guarantee for overload selection when a local copy retains the tested value.

**Implementation.** The checker accepts both returns while the relevant
variables keep their values.

## 37. Can a test on an optional-chain result narrow its local receiver?

```ets
function read(x: string | undefined): string {
    if (x?.length !== undefined) { return x; }
    return "absent";
}
```

**Decision.** Accept the return. An absent receiver would have made the
chain return `undefined`, so the successful comparison proves that the local
receiver is present. It establishes no fact about a later property read.

**Implementation.** The checker accepts the return. Comparing a chain result
with a string literal also establishes receiver presence on the matching path,
including when the comparison is saved in a local boolean. When a property can
itself be undefined, a test of `x?.property === undefined` can succeed with
a present receiver as well.

## 38. Does a successful assertion narrow later reads of its operand?

```ets
class Parent {}
class Child extends Parent { value(): int { return 1; } }
function read(x: Parent): int {
    const child = x as Child;
    return x.value();
}
function present(x: string | undefined): string { x!; return x; }
```

**Decision.** Accept both functions. On normal completion, a checked cast
narrows the local operand to what the runtime check established. A successful
`x!` excludes both `null` and `undefined` on later reads. Reassigning the
local ends the narrowing.

**Implementation.** The checker accepts both functions.

## 39. Does a required property keep an explicitly declared undefined value?

```ets
interface Choice { value: string | undefined; }
const a: Choice = { value: undefined };
```

**Decision.** Accept the explicit value. A declared property of type
`string | undefined` requires the key and permits `undefined`. Use a separate
type with a `string` property when the value must be present. Question 31
removes the `Required<T>` projection.

**Implementation.** Ordinary interface property checking enforces the declared
contract.

## 40. Which types can an inferred return expose to its caller?

```ets
function makeReader(s: string) {
    if (s === "stop") { throw new Error(); }
    return () => s;
}
```

**Decision.** A named function's inferred signature must be expressible
in source, including the result of a lambda it returns. Inside the body,
checking can use the more precise type. If the normalized inferred result
cannot be written in source, require an explicit return annotation. The
author chooses the type visible to the caller. For example, `makeReader`
can declare its return type as `() => string`. Ordinary source-level unions
remain eligible for inference.

**Implementation.** The checker reports ESE547006 on `makeReader` because
its inferred result is `() => (string - "stop")`. It accepts an explicit
result of `() => string`. After tests against independent interfaces
`A` and `B`, `wrap<T>(value: T): Cell<T>` can still infer `T = A & B`
inside the function. Returning that cell from a named function also requires
an explicit result annotation.

## 41. Can testing the same Boolean twice prove a local was initialized?

```ets
function pick<T>(ready: boolean, value: T): T {
    let result: T;
    if (ready) { result = value; }
    if (ready) { return result; }
    return value;
}
```

**Decision.** Definite assignment may conservatively reject this read. The
language requires no separate proof that correlates the two tests for
initialization. An implementation that already establishes that every path
to the read assigned `result` may accept it. If `ready = !ready` appears
between the tests, the read can execute without the assignment and must be
rejected. The smart-cast guarantees in question 36 still apply.

**Implementation.** The checker reports ESE0375 on the read in both versions.
It accepts the function if the assignment and the read are in the same `if`.

## 42. Does a return replaced by a finalizer contribute to the inferred return type?

```ets
function choose(flag: boolean) {
    try {
        if (flag) { return "unused"; }
        return 1;
    } finally {
        if (flag) { return 2; }
    }
}
function use(flag: boolean): int { return choose(flag); }
```

**Decision.** An explicit `: int` checks each return operand against `int`,
so the string return produces an error even when the finalizer replaces it.
With an inferred result, use the returns that can reach the caller according
to ordinary flow analysis. In this example the caller receives 2 or 1. When
the analysis preserves the unchanged flag on the pending string return, it
can infer `int`. A conservative union is permitted when it loses that
relationship. This rule requires no additional analysis of correlated paths.
Evaluating a replaced operand still performs its side effects and can throw.

**Implementation.** The checker recognizes that the same unchanged local
controls both branches, infers `int`, and accepts `use`. With the explicit
`int` annotation it reports ESE0091 on `"unused"` itself. A write to the
local between the tests invalidates the first observation.

## 43. Which values can be assigned to a mutable copy of a closed choice?

```ets
enum Choice { A = "a", B = "b" }
function write(input: Choice): void {
    const saved: Choice = input;
    let first = input;
    let second = saved;
    first = Choice.B;
    second = "c";
}
```

**Decision.** Accept the write of `Choice.B` and reject the write of text.
The inferred write type of each local is `Choice`.

**Implementation.** Copying a value or selecting it in a conditional
preserves the enum type.

## 44. What element type does iteration over a tuple promise?

```ets
function first(xs: [string, string]): string {
    for (const x of xs) { return x; }
    return "";
}
```

**Decision.** Keep the iterator's declared element type under the current
tuple subtyping rules. A three-element tuple of type `[string, string, int]`
can be passed to a parameter of type `[string, string]`. Iteration visits
the integer as well as both strings. A more precise rule for iteration
depends on revisiting tuple subtyping and the iterator contract.

**Implementation.** The tuple iterator declares elements of type `Any`. The
checker gives `x` type `Any` and rejects the return with ESE0091. Testing
`x instanceof string` before returning it makes the example compile.
There is a second way to observe an integer here. A subclass of
`Tuple2<string, string>` can override `unsafeGet(index: int): Any` and
return an integer for either position. Such an instance is accepted as
`[string, string]`, and the inherited iterator calls the override.

## 45. What can be written to a copy made inside a guard?

```ets
enum Choice { A = "a", B = "b" }
function write(p: Choice): void {
    if (p === Choice.A) {
        let y = p;
        y = Choice.B;
    }
}
```

**Decision.** Accept the assignment. An enum member has the type of its enum.
A guard against a member can establish a value fact about `p`. The inferred
write type of `y` is `Choice`.

**Implementation.** The checker uses the enum type for the initializer and
accepts `y = Choice.B`.

## 46. Which overload applies to a copy of the value tested by a saved guard?

```ets
class Tags {
    tag(value: string): int { return 1; }
    tag(value: Any): int { return 2; }
}
function read(x: string | undefined): int {
    const present = x !== undefined;
    const copy = x;
    x = undefined;
    return present ? new Tags().tag(copy) : 0;
}
```

**Decision.** A saved guard narrows a local copy while the copy still holds
the tested value. Reassigning `x` leaves `copy` unchanged. On the true branch,
`copy` has type `string`, so the first applicable overload is `tag(string)`.
`read("a")` must return 1.

When a call's result feeds an argument on a later loop iteration, resolve
the call using a bound justified independently of the overload choice. Use
the local's declared type if no tighter independent bound is available.
For example, let `x: Root` initially hold an `A`, with sibling classes
`A` and `B` and overloads `step(A): B` followed by `step(Root): A`.
The loop body `x = step(x)` requires `step(Root)`. In the loop body
`step(x); x = freshA()`, an independent `freshA(): A` establishes `A`
for the next iteration, so `step(A)` applies.

**Implementation.** The saved guard in this example selects `tag(string)`.
A declaration initializer and assignments on both incoming branches can
establish the same copy, including through immutable aliases. If a branch
can replace `x` before the copy, the compiler uses `tag(Any)`. A copy that
holds the tested value still narrows after a `break` or a `finally` block
that replaces `x`. Copies whose value can only be tracked across loop
iterations still need support. Both loop examples select the required overload.

## 47. Does a trailing lambda select the same overload as a lambda argument?

```ets
function integer(callback: () => int): int { return callback(); }
function text(callback: () => string): int { return callback().length; }
overload choose { integer, text }

function run(): int { return choose() { return "hello"; }; }
```

**Decision.** Check a trailing lambda using the same argument inference
and first-match overload resolution as an explicit lambda. The lambda's
body participates in applicability, so `run()` returns 5.

**Implementation.** Both forms select `text` and return 5. The checker
checks the lambda body as part of testing each candidate.

## 48. Can one inferred return supply the type of another return's object literal?

```ets
class Item { value: int = 0; }
function make(first: boolean) {
    if (first) { return new Item(); }
    return { value: 1 };
}
```

**Decision.** Require `: Item` in both orders. An inferred result from
one return statement cannot supply the expected type of another return.

**Implementation.** Both orders require `: Item`. The checker checks
each return operand before publishing the inferred function result.

## 49. When does a recursive function need a result annotation?

```ets
function count(n: int) {
    if (n <= 0) { return 0; }
    return count(n - 1) + 1;
}
```

**Decision.** Require `: int` in both orders. A recursive call that needs
the function's result type requires a result annotation.

**Implementation.** Both orders require `: int`. A named function with
no value-returning statements has its default result type before body
checking, so a recursive call to such a function can compile without an
annotation.

## 50. When can a destructuring target supply an array element's type?

```ets
class Cell {
    step: (n: int) => int = (n: int) => n;
}
function setStep(): void {
    let cell: Cell | undefined = undefined;
    let saved: Cell | undefined;
    [cell.step, saved] = [(n) => n + 1, cell = new Cell()];
}
```

**Decision.** Require `(n: int)` here. The right side evaluates before
either target. Its second element initializes `cell` before the write to
`cell.step`. Inference for the first element cannot depend on that later
lookup of the target's receiver.

**Implementation.** With `(n: int)`, the assignment compiles. The checker
looks up `cell.step` after checking the initializer, so a right side that
replaces `cell` with `undefined` produces a nullish receiver error.

## 51. Does a newline separate a call from the following block?

```ets
function ping(): void {}
function read(): int {
    ping()
    { return 7; }
}
```

**Decision.** Reject this example as ambiguous. Put the opening brace
on the same line as the closing parenthesis for a trailing lambda.
End the call with a semicolon before a separate block.

**Implementation.** Enforced by the parser. The lambda has its own scope
before the checker selects an overload.

## 52. What can a `ReturnType<F>` parameter tell the checker about `F`?

```ets
function choose<F extends Function>(value: ReturnType<F>): F | undefined {
    return undefined;
}
```

**Decision.** A value of type `ReturnType<G>` can supply `G` as a candidate
for `F`. If `G extends F`, a value of type `ReturnType<G>` satisfies
`ReturnType<F>`. A concrete value such as `"x"` must fit the result of the
callable chosen by inference, a default, or an explicit type argument.

**Implementation.** Call inference collects bounds from symbolic results.
The type relation uses declared callable bounds to compare those results.
The checker verifies the substituted result alongside the other argument types.

## 53. Which enum operations require the enum type name?

```ets
enum Color { Red = 1, Blue = 2 }
function makeColor(): Color { return Color.Red; }
const name = Color[Color.Blue];
const colors = Color.values();
makeColor()[Color.Blue];
makeColor().values();
const blue = makeColor().Blue;
```

**Decision.** Enum indexing, static methods and enum constants require an enum
type name. Qualified enum names are valid. Each use of `makeColor()` above is
a compile-time error.

**Implementation.** The checker rejects value receivers for these operations,
including an enum constituent of an indexed union. Named static access also
accepts aliases of the enum type.

## 54. Can a later argument choose the class of an earlier object literal?

```ets
class Message { text: string = ""; }

function first<T>(value: T, example: T): T { return value; }

first({text: "ok"}, new Message());
first<Message>({text: "ok"}, new Message());
```

**Decision.** The object literal needs a nominal target when the checker
reaches it. The first call requires an explicit type argument or a typed
local. An earlier argument or a declared default can also supply the target.
When a parameter already names a class or interface, inference can complete
its type arguments from the call.

**Implementation.** Object literal checking uses the target available at
the argument. The checker uses completed initializer writes when it infers
from later arguments, including when a later argument determines the numeric
width of a property of the known target.

## 55. May a constructor pass `this` before initializing required fields?

```ets
class Person {
    name: string;
    constructor() { inspect(this); this.name = "Ada"; }
}
function inspect(p: Person): int { return p.name.length; }
```

**Decision. Open.** Warn or reject when the constructor exposes `this` before
its required fields are initialized. Define which visible uses constitute an escape.

**Implementation.** Passing `this` here produces no warning with warnings enabled.
The helper reads an uninitialized field and throws `NullPointerError`.

## 56. Does a method returning `this` promise the receiver itself?

```ets
class Parent {
    final self(): this { return this; }
    final forward(other: Parent): this { return other.self(); }
}
class Child extends Parent {}
```

**Decision. Open.** An ordinary declared class return uses the existing type
rules but loses the subclass type in inherited fluent calls. A polymorphic
return preserves the call receiver's static type. It requires checking the
body and overrides against an abstract receiver type `S` and allows another
value proven to have type `S`. A return-only receiver identity contract also
preserves fluent calls but allows only the receiver itself. It requires proof
that a forwarded call returns the same receiver. Both receiver-preserving
contracts reject `forward`, which can return a plain `Parent` to a call on
`Child`.

**Implementation.** Both calls compile. `new Child().forward(new Parent())`
throws on the implicit check to `Child`. Passing a second `Child` returns that
second object.

## 57. May an override change an omitted argument's value?

```ets
class Parent { score(x: int = 1): int { return x; } }
class Child extends Parent { override score(x: int = 2): int { return x; } }
function call(p: Parent): int { return p.score(); }
```

**Decision.** Omission supplies `undefined`. The callee evaluates its own
default if the argument is `undefined`. An override may declare a different
default.

**Implementation.** `call(new Parent())` returns 1 and `call(new Child())`
returns 2 because the call dispatches before the default is evaluated.
Passing an explicit int uses that argument in both cases.

## 58. When may a literal receive a different representation?

```ets
let flat = [1, 1.0];
let nested = [[1], [1.0]];
let typed: double[][] = [[1], [1.0]];
function choose(flag: boolean, a: long, b: double): Object {
    return flag ? a : b;
}
```

**Decision.** Reassess numeric, array, tuple, lambda, and object literals
together. The primary goal is a uniform rule for where a literal gets its
expected type and when inference may change its representation. Audit nested
literals and their use in declarations, assignments, arguments, and returns,
including generic calls. Equivalent contexts must agree. A lossy conversion
introduced by inference must produce a diagnostic.

**Implementation.** A known expected type supplies context to fresh literal
children. With no expected type, the checker infers the children and joins
their types. It infers `Array<int | double>` for `flat` and
`Array<int[] | double[]>` for `nested`. The two rows of `typed` have double
elements. The uncontextualized conditional in `choose` preserves the
selected value's representation. A contextual integer literal that cannot
be represented exactly in its floating-point target produces a diagnostic.

**Open.** For a `byte | long` context, decide whether `127` should
require an explicit member type or use its standalone `int` type and
widen to `long`. A declaration currently reports an ambiguity. A call
with the same parameter type accepts the literal and passes a `long`.

## 59. Which width governs constant integer arithmetic?

```ets
const sum: long = 2147483647 + 1;
```

**Decision.** Keep the operands' arithmetic width. Constant
evaluation should yield the same result as evaluating the same operation on
values of the same operand types at runtime. A long operand selects long
addition. A long destination converts the result after the addition.

**Implementation.** The compiler wraps the addition at 32 bits and stores
`-2147483648` in the `long`, matching the result of adding two int
parameters before returning a long. Both the single literal `2147483648` and
adding one to `const base: long = 2147483647` produce the positive value.

## 60. Can a generic bound choose a numeric literal's type?

```ets
function keep<T extends float>(value: T): T { return value; }
const inferred = keep(16777217);
const exact: int = 16777217;
const fromVariable = keep(exact);
```

**Decision.** Reject `keep(16777217)`. The bound on an unresolved bare type
parameter constrains the inferred argument. A numeric, object, array, tuple,
or lambda literal gets a contextual type from a known parameter shape or an
already determined type argument. Bounds can still relate inferred type
arguments when the checker validates a substitution.

**Implementation.** The checker infers `Int` for both arguments and rejects
both calls at constraint checking. An unresolved bare type parameter also
provides no object, tuple, array, or lambda context.

## 61. Which mixed numeric operations are valid, and how does equality compare their values?

```ets
function equal(a: Any, b: Any): boolean { return a == b; }
const low: long = 9007199254740992;
const middle: double = 9007199254740992.0;
const high: long = 9007199254740993;
```

**Decision.**

1. Reject direct equality between statically known `Long` and `Double`
   operands. Audit numeric operators by operand pair, including equality,
   ordering, arithmetic, bitwise and shift operators, and compound assignments.
   Keep the existing integer conversion for floating-point operands of bitwise
   and shift operators, and warn when the conversion is implicit. Compare
   primitive promotion and boxed comparison separately where the rules differ.
2. For comparisons admitted by the checker that use numeric value equality,
   compare the exact represented values at runtime, including operands passed
   through `Any`. `equal(low, middle)` must be true and
   `equal(high, middle)` must be false. The numeric result for a permitted
   pair must agree across static operand types and boxing.

**Open.** Specify the treatment of NaN and signed zero and whether `==` and
`===` share the same numeric rule.

**Implementation.** Direct `Long`/`Double` equality is rejected. Semantic
lint warns by default when a bitwise or shift operator converts a floating-point
operand to an integer. Ordinary floating-point arithmetic retains its existing
promotion. The runtime compares a boxed long with a floating-point operand by
checking that the latter represents an in-range integer and comparing the
resulting integer values.

## 62. How does ordering compare a character with a signed short?

```ets
function small(c: char, zero: short): boolean { return c > zero; }
function wide(c: char, zero: int): boolean { return c > zero; }
```

**Decision.** Reject direct relational comparisons between a character and a
number. Character ordering takes two character operands. Character arithmetic
is governed separately by question 13.

**Implementation.** Both comparisons are rejected. Character equality
continues to use the ordinary equality operation.

## 63. Does admitting `undefined` make an interface property optional?

```ets
interface Explicit { value: string | undefined; }
interface Optional { value?: string; }
const omitted: Explicit = {};
class Empty implements Optional {}
function write(x: Optional): void { x.value = "set"; }
```

**Decision.** Only `?` supplies default accessors. The type `string | undefined`
allows an implementation to return `undefined`, but still requires it to
provide the property. The default getter of an optional property returns
`undefined`. Its default setter, when present, throws `InvalidStoreAccessError`.

**Implementation.** The checker rejects `omitted` and an empty class implementing
`Explicit`. It accepts `{ value: undefined }` for `Explicit`. An empty class
implementing `Optional` inherits the default accessors, so `write(new Empty())`
throws. The object literal in `write({})` provides writable storage.

## 64. Can a type enumerate the names of a class's members?

**Decision.** Remove the `keyof` operator. A named enum can describe a fixed
set of keys when an API requires one.

**Implementation.** `keyof` is an ordinary identifier.

## 65. How does a record literal spell a computed key?

```ets
function one(key: string): Record<string, int> {
    return { key: 1 };
}
```

**Decision. Postponed.** Should the bare name denote the literal string `"key"`?
If record literals admit computed keys, decide whether to require a distinct
spelling or use an indexed write after construction.

**Implementation.** The compiler rejects the bare key here as an unknown
property. It accepts `{ "key": 1 }` and `counts[key] = 1`. The bracketed
literal spelling `{ [key]: 1 }` is a syntax error.

## 66. May an enum member have a runtime initializer?

```ets
const answer: int = 20 + 22;
enum Inline { Value = 20 + 22 }
enum Named { Value = answer }
```

**Decision.** An enum initializer may be any expression compatible with the
base type. Evaluate it when initializing the enum. A reference to a
module-level constant retains its ordinary meaning as a value read. Access
to an enum member and to its payload uses the initialized member at runtime,
even when the initializer is a literal. **Open.** Define the rule for an
omitted initializer after an explicit runtime initializer.

**Implementation.** A declared base or a literal initializer supplies the
base type. Runtime initializer expressions are checked against that type and
evaluated in declaration order. An omitted initializer after a runtime
initializer remains rejected. Whether to infer a base from a runtime
initializer alone remains open. Annotation metadata still requires a
compile-time value.

## 67. Do static fields and blocks initialize in declaration order?

```ets
class Settings {
    static mode: string = "old";
    static { Settings.mode = "new"; }
    static saved: string = Settings.mode;
}
```

**Decision.** Execute static field initializers and static blocks in a single
sequence in source order. `Settings.saved` must be `"new"`.

**Implementation.** The compiler emits the field initializers and static block
in declaration order. Both `Settings.mode` and `Settings.saved` are `"new"`.

## 68. Can a bound prove that `Awaited<T>` equals `T`?

```ets
function concrete(value: Awaited<string>): string { return value; }
function generic<T extends string>(value: Awaited<T>): T { return value; }
```

**Decision.** Reduce `Awaited<T>` to `T` when the bound proves that awaiting
leaves every permitted substitution unchanged. A string bound is sufficient.
Keep the operator when such a proof is unavailable. An `Object` bound admits
promises.

**Implementation.** The checker reduces `Awaited<T>` to `T` for a string
bound, other scalar bounds that cannot contain promises, and unions of those
bounds. A bound that admits promises keeps the operator symbolic.

## 69. Can an overload combine methods with the same assembly signature?

```ets
function read(values: Array<int>): int { return values[0]; }
function read(values: Array<string>): int { return values[0].length; }
```

**Decision.** Remove explicit overload lists. Ordinary overloads use the
language's first-match rules. Declarations with the same assembly signature
require distinct names, including when their parameter types differ only by a
generic argument.

**Implementation.** Overload-list syntax is rejected. Named constructors and
ordinary overloading remain available. Method override checks still enforce
unique implementation of each inherited contract.

## 70. What does typeof contribute to inference and flow?

```ets
function inspect(x: string | int | undefined): string {
    const tag = typeof x;
    const isText = typeof x === "string";
    if (isText) { return x; }
    return tag;
}
```

**Decision.** Every typeof expression has type string. A test against a written
tag can refine the operand, including a saved Boolean test and a switch case.
Exhaustiveness for switch on typeof depends on the operand types and the
runtime tags they can produce. One case on an ordinary string is never enough.

**Open.** Should the checker recover tags from local String values or from
a comparison such as typeof x === typeof y? Require a written tag for now.
Widening a tag to string must never make that tag applicable to every value.

**Implementation.** The checker uses runtime tag spellings in flow tests.
Only primitive representations let code generation supply the tag directly.
Reference operands use the runtime operation.

## 71. What can equality with a string establish?

```ets
function find(value: string | undefined): string {
    const matched = value === "yes";
    if (matched) { return value; }
    return "absent";
}
```

**Decision.** A match can prove this value is present. A miss cannot remove
String from its type. String enums can compare equal to a string through
their payload, so a match cannot prove that the value is a String object
when other comparable types are admitted.

**Open.** How much value reasoning should remain after type inference has
forgotten a spelling? Preserve locally justified comparisons and
conservatively type each string expression as string.

**Implementation.** Equality facts keep the compared spelling separately
from type information. A comparison can eliminate incompatible types without
creating a singleton type or an exclusion of one spelling.

## 72. How should APIs express a fixed set of string values?

```ets
enum ColorMode { Light = "light", Dark = "dark" }
function setColorMode(mode: ColorMode): void {}
```

**Decision.** Use enums for the closed choices previously expressed as
string literal types in ArkUI3. Encode their string payloads at text
boundaries such as JSON and expression evaluation.

**Provisional.** Intl option names and process event names use `string` at
their existing text interfaces. The runtime validates these inputs where
the consumer requires a closed set. Separate enum-typed stdlib contracts
remain open, including the callback choice in Q27.

**Implementation.** The parser rejects string literal type annotations.
ArkUI3 callers pass enum members. Tests check the serialized catalog name
and the color mode observed by expressions.
