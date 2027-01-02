# Language questions

## 1. Can arrow subtyping change the parameter count or rest form?

```ets
const zero = () => 1;
const f: (x: int) => int = zero;
const g: (...xs: [int]) => int = (x: int) => x;
```

**Decision.** Reject both assignments. Arrow subtyping requires matching
arity and rest form in both directions. A tuple rest retains its length,
even when empty. An optional parameter still counts as a parameter.
Parameter types remain contravariant and results covariant. Method
overriding has separate rules.

**Implementation.** Implemented. Numbered invocation interfaces in
`arkruntime` are independent. Optional positions take `undefined` when
omitted. A tuple rest contributes one position per element and an open
rest contributes one array. From 16 positions onward, `FunctionN` records
the invocation arity. Erasure can still hide differences between source
signatures with the same invocation arity. Dynamic calls through
`Function.unsafeCall` retain their separate argument rules.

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

## 4. Which overload implements an interface method?

**Decision.** Decided.

**Implementation.** Implemented.

```ets
interface I { read(value: string): int }
class C implements I {
    read(value: Object): int { return 1; }
    read(value: string): int { return 2; }
}
```

Only `read(string)` implements `I.read`. Calling through `I` returns 2.
Calling through `C` with a string selects the first applicable overload and
returns 1. A warning about the order of the overloads still applies.

## 5. Which overload supplies a generic bridge?

**Decision.** Decided.

**Implementation.** Implemented.

```ets
interface Entry<T> { read(value: T): Object }
class Reader implements Entry<string> {
    read(value: string): string { return "first"; }
    read(value: Object): Object { return "second"; }
}
```

The applied parameter is `string`. The bridge calls `read(string)`, which
returns `"first"`. The other overload takes `Object` and remains independent.
If `T` instead has bound `Object`, that overload occupies the required bridge
entry. Reject the collision as in question 3.

## 6. Does a broader parameter override a class method?

**Decision.** Decided.

**Implementation.** Implemented.

```ets
class Parent { read(value: string): int { return 0; } }
class Child extends Parent {
    read(value: string): int { return 1; }
    read(value: Object): int { return 2; }
}
```

Only the first method overrides `Parent.read`. The second is a distinct
overload. An explicit `override` on that overload is an error.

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

Two unrelated interfaces can each supply a body for the same signature.
The implementing class retains both. A call through each interface reaches
that interface's implementation. The compiler can warn about a collision
without requiring a new override or changing overload resolution.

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
    read(x: B): string { return "child"; }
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
f(1);                         // missing argument
f(1, 2);                      // valid
```

A contextual lambda can omit unused trailing fixed parameters. They belong
to its signature, including their optionality, and introduce no names in
its body. A single callable target suffices even if the value can also be
undefined. A union with several callable alternatives does not supply
missing parameters. Rest parameters must be written explicitly.

Check each overload in declaration order with its own parameter types.
Ordinary and trailing lambdas follow the same rule. A stored function
already has its signature. Check calls against the flow-refined signature,
including its argument count.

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

**Decision.** A wider field cannot implement a setter-only interface.

```ets
class Item {}
interface Sink { set item(value: Item) }
class Wide implements Sink { item: Object = new Item() }
```

The checker rejects the field with ESE0319. Its implicit setter would
accept `Object`, while the interface requires an `Item` parameter. The
signatures differ under question 80. Write an explicit setter accepting
`Item` to store the value in a wider field.

**Decision.** A field must have the same type as the interface property,
including when the interface is readonly.

```ets
interface Label { readonly name?: string }
class Present implements Label { readonly name: string = "present" }
```

Reject `Present.name`. The property type is `string | undefined`, so
a field implementing it must include `undefined`. A field of type `Derived`
also cannot implement a readonly property of type `Base`. Compare the
types after applying generic arguments to the property and its storage.
This follows the [field declaration rule](runtime/plugins/ets/doc/spec/9_classes.rst#field-declarations).
Explicit getters and methods still use the return rules in question 80.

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
StdProcess.on("uncaughtError", (error: Throwable, source: Object): void => {});
```

Registration throws `ClassCastError`. This callback needs two arguments. The
uncaught-error handler receives one `Object`. The unhandled-promise-rejection
handler receives a `Throwable` and an `Object`.

**Decision.** Deferred. A contract tying each event to its handler would
reject this call during compilation. It must also account for callers
that receive the event name as a `string` (Q72).

**Implementation.** Both `on` and `off` accept either callback. Registration
for an uncaught error casts the listener to the unary type. Promise rejection
keeps the original listener for removal and calls it dynamically so that a
unary listener receives just the reason.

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
the enum. Each member must match its own label by identity (Q73).

**Implementation.** Switch dispatch compares the member objects, so `E.B`
skips the label for `E.A` even if both have the same payload.

**Deferred enum fixes**

1. Given `function take(i: int)`, a caller compiled with `Code.A = 1`
   passes `1` in `take(Code.A)` even when the loaded enum defines
   `Code.A = 2`. An explicit
   `Code.A.valueOf()` reads `2`. Both conversions should read the loaded
   member. [Original enum conversion lowering](https://github.com/arkts-dev/arkc-experiments/blob/ac6158c7391807e97e0fb3515114baf9ef7b880c/frontend/compiler/lowering/ets/implicitConversionLowering.cpp)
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

**Decision.** Accept the assignment. Comparing `s` with `"stop"` leaves
its type `string` on both branches. The copy has the same type (Q71).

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

**Implementation.** The checker infers `() => string` for `makeReader`.
The guard excludes a value without creating a new type (Q71).
After tests against independent interfaces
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

## 44. Can a longer tuple be used as a shorter tuple?

```ets
function pairLength(xs: [string, string]): int { return xs.length; }
const triple: [string, string, int] = ["a", "b", 7];
pairLength(triple);
```

**Decision.** Reject the call. Tuples of different lengths are unrelated
by subtyping in both the frontend and the runtime. In particular, a
three-element tuple must fail an `instanceof Tuple2` test through `Object`.
The common `Tuple` interface still declares iteration over `Any`.

**Implementation.** The checker requires equal lengths and identical
element types. A mutable tuple can be read through a readonly tuple type.
The runtime classes `arkruntime.Tuple0` through `arkruntime.Tuple15` are final
and implement `std.core.Tuple` directly. Longer tuple types are rejected.
Element types are erased, so a class test establishes only the length.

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
function choose(tag: string, callback: () => int): int { return callback(); }
function choose(tag: Object, callback: () => string): int { return callback().length; }

function run(): int { return choose("tag") { return "hello"; }; }
```

**Decision.** Check a trailing lambda using the same argument inference
and first-match overload resolution as an explicit lambda. The lambda's
body participates in applicability, so `run()` returns 5.

**Implementation.** Both forms select the second declaration and return 5.
The first parameter distinguishes the two overloads after erasure (Q69).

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

**Also open.** Should every context accept a representable immutable local
as it accepts a fresh integer literal? For `const n = 3 + 5`, the current
checker accepts `let x: byte = n`, assignment to a byte and initializing
elements of `byte[]` or `[byte]`. It rejects returning `n` from a function
whose return type is `byte` and passing it to a byte parameter. A mutable
local has no such narrowing. An explicit `as byte` still checks the range.

The first applicable overload wins when the argument is a real literal.
For rest overloads accepting `float` then `double`, `0.0` and `-1.25` fit
the first exactly. `0.1` requires the second. Should real literals always
keep their written precision in calls, as they currently do in a local
variable declaration?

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

**Decision.** Admit equality and ordering between fixed-width integers
and floating-point operands, including direct `long` and `double`
comparisons. Compare the exact values represented by the operands.
Boxing, smart casts and constant folding must preserve the result.
Swapping operands preserves equality and reverses the ordering relation.
The same equality rule applies through `Any`. Characters follow Q62.

Both `==` and `===` compare numeric values across widths. Signed zeros
compare equal. NaN compares unequal to every value, including itself, and
all four ordering comparisons with NaN are false. Arithmetic retains its
usual promotions. Bitwise and shift operators retain the integer conversion
of floating-point operands and warn when it is implicit.

**SemanticLint.** Keep `mixed-numeric-comparison` for equality and ordering
when the floating-point type cannot represent every value of the integer
type. This covers `int` with `float` and `long` with `float` or `double` in
either order. Keep `int` with `double` and `short` with `float` quiet.
An earlier implicit conversion can already have rounded an operand.
Report that conversion separately with `numeric-precision`. The comparison
itself must introduce no rounding.

**Required cases.** For the values above, `low == middle` and
`equal(low, middle)` are true. Both `high == middle` and
`equal(high, middle)` are false, and `high > middle` is true. An `int` holding
`16777217` is greater than a `float` holding `16777216.0f`. Check both
operand orders, direct and saved conditions, and comparisons repeated
after narrowing. Cover fractions on both sides of zero, the signed
64-bit limits, adjacent floating-point values, infinities, NaN and signed
zeros. Verify warning and suppression behavior independently of results.

**Implementation.** Unboxed comparisons use the narrowest common
representation that preserves both operands. A float can represent a
short exactly. Comparing a float with an int uses double. When a long and
a floating operand tie after widening, compare the original integer with
the integral floating value.
A tie at 2^63 always orders the floating operand above the long. Folding
uses the same rule. Boxed equality checks the range and integrality of a
floating operand before converting it to long.

**Open.** Should mixed ordering with `bigint` also be exact? The current
conversion to double makes `9007199254740993n <= 9007199254740992.0` true.
Equality treats a bigint and a fixed-width number as distinct.

## 62. How does ordering compare a character with a signed short?

```ets
function small(c: char, zero: short): boolean { return c > zero; }
function wide(c: char, zero: int): boolean { return c > zero; }
```

**Decision.** Reject direct relational comparisons between a character and a
number. Character ordering takes two character operands. Character arithmetic
is governed separately by question 13.

**Equality.** A character can equal only another character. Admit
`c'a' == 97` and `c'a' === 97` and warn that the result is always false.
Both comparisons remain false through `Any`. A successful comparison
with a character literal therefore establishes `char`.

**Implementation.** Both ordering examples are rejected. Primitive, boxed and
constant comparisons distinguish characters from numeric code units.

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

## 65. How does a map literal spell a computed key?

**Decision.** Remove the built-in `Record` type. Use `Map` for keyed storage.
A computed key can be supplied to `set`. The question of adding computed
keys to map literals is postponed.

**Implementation.** A literal constructs a map of the given type and calls
`set` in source order. The last write to a key wins. In `{ "key": 1 }`,
`"key"` is a string. Use `counts.set(key, 1)` for the value of a variable.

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
even when the initializer is a literal.

**Base type.** If the base is omitted, use `string` when the first
member's initializer has type `string` without an expected type. Otherwise
use `int`, including for an empty enum or an omitted first initializer.
Check every member against that base. Later members cannot widen it or
change overload selection in an earlier initializer. A `long` base must
be explicit, even when the first value requires it.

**Integer numbering.** An omitted first value is zero. For each later
omission, add one to the preceding member's stored value at the width of
the enum base. Overflow wraps as for ordinary increment. Evaluate each
written initializer once, in declaration order. Arithmetic inside the
initializer still uses the operand widths (Q59).

```ets
function start(): int { return 41 }
enum Code { A = start(), B }                    // B holds 42
enum Wide: long { A = 2147483647, B }           // B holds 2147483648
enum Small: byte { A = 127, B }                 // B holds -128
```

**Implementation pending.** The compiler still infers the base from
constant expressions and can widen it to `long`. It rejects omissions
after a runtime initializer and can increment a constant before converting
it to the base type. See Q106 for enum members in annotations.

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

## 69. May overloads differ only in erased type arguments?

```ets
function read(values: Array<int>): int { return values[0]; }
function read(values: Array<string>): int { return values[0].length; }
```

**Decision.** Reject the second declaration. Both methods would have the
same name and the same emitted parameter type, `Array` (Q20). First-match
resolution applies only to a valid set of declarations.

**Implementation.** The checker reports ESE0131 for this collision,
including in declaration files. Explicit overload lists are unsupported.

## 70. When does a typeof comparison narrow its operand?

```ets
function inspect(x: string | int | undefined): string {
    const tag = typeof x;
    const isText = "string" === typeof x;
    if (isText) { return x; }
    return tag;
}
```

**Decision.** `typeof` returns `string`. Only a direct `==` or `===` comparison
with a string literal, in either operand order, can narrow the queried
value. Ordinary flow rules apply to the resulting Boolean, including a
saved guard such as `isText`. Comparing `tag` with `"string"`, comparing
two `typeof` results, and switching on `typeof x` use ordinary string rules.

**Implementation.** Flow analysis and SemanticLint recognize the same
source comparison. Neither a named constant nor a concatenation folded
to a string counts as a written literal. The false branch of a supported
comparison can narrow, so `!(typeof x === "string")` can refine `x` even
though `typeof x !== "string"` does not. A switch on the tag needs a
default or a later return when the function must return a value.

**Effect.** A successful test establishes any source membership guaranteed
by the tag (Q74). For example, the following functions must accept a
string and take the fallback for a string enum member.

```ets
const text = (x: Any): string => typeof x == "string" ? x : "other";
const label = (x: Function | string): string => typeof x == "string" ? x : "other";
```

A rewrite to `instanceof` requires agreement in both directions, single
evaluation and preservation of the inferred branch types. The tag
`"object"` includes `null` and excludes functions. Both differ from
`instanceof Object`. A function tag gives no particular call signature.

**Implementation.** The VM observes the enum instance (Q73).
An `Enum` subclass implementing `Function` has tag `"function"`
even if its payload is an empty string.
SemanticLint reports `typeof-comparison` as a warning. A future lowering
that rewrites a comparison must report a lint error at the source comparison.

## 71. What does comparing a local with a string literal establish?

```ets
function find(value: string | undefined): string {
    const matched = value === "yes";
    if (matched) { return value; }
    return "absent";
}
```

**Decision.** The literal has type `string`. Ordinary equality narrowing
gives `value` type `string` on a match and leaves it `string | undefined`
on a miss. Other strings can still occur on the false branch.

A match also establishes `string` for an input of type `Any`. An enum
member cannot match its string payload (Q73).

**Implementation.** The checker distinguishes saved comparisons with
different strings without creating literal types. An enum member is distinct
from its payload.

## 72. How should an API represent a fixed set of strings?

```ets
enum ColorMode { Light = "light", Dark = "dark" }
function setColorMode(mode: ColorMode): void {}
```

**Decision.** Choose the representation for each API. An enum can express
a closed set of choices. An API that consumes text can accept `string`
and validate the text where required.

**Implementation.** ArkUI3 uses enums for choices such as color mode and
writes their string values to text formats. Intl option values and process
event names remain strings. `StdProcess.on` throws for an unknown event.
The process handler contract is deferred (Q27).

**Retained behavior.** With `new Intl.Segmenter("en", { granularity: "unknown" })`,
`segment("ab")` yields `"a"` and `"b"` using the grapheme fallback.
`resolvedOptions().granularity` returns the supplied `"unknown"` even though
the segmenter used `"grapheme"`. Keep this behavior for now.

## 73. How do conditions, typeof and equality observe an enum instance?

```ets
enum E { A = 10, B = 1, C = 1 }
function same(x: Any, y: Any): boolean { return x === y; }
```

**Decision.** Enum instances behave as ordinary objects, including
instances of subclasses of `Enum`. An instance is truthy.
Its tag is `"function"` if callable and `"object"` otherwise. Equality
uses identity. Both `same(E.B, E.C)` and `same(E.B, 1)` return false.
Admit direct comparisons such as `E.B == 1` and warn when the outcome
is statically known. An assignment or argument conversion that requires
the payload remains a separate operation.

**Ordering.** Reject direct ordering comparisons on enum instances,
including `E.A < E.B`. To compare the numbers, write
`E.A.valueOf() < E.B.valueOf()`.

**Implementation.** Conditions, equality and `typeof` use the instance
through both the declared enum type and a wider reference. Direct ordering
reports ESE0105. Arithmetic and assignment conversions can still use the
payload.

## 74. What does a successful guard prove about a local?

```ets
function flag(x: Any): boolean {
    if (typeof x === "boolean") return x;
    return false;
}
```

**Decision.** Refine a stable local by the source type guaranteed by the
observation, even when its incoming type is `Any`. The example must
compile. Equality to `true` also establishes `boolean`. Equality to
`1` does not establish `int` because other numeric types can match.
Each branch must retain all original values that can reach it, including
values admitted by compatible changes to a library hierarchy (Q78).

**Implementation.** The checker intersects the incoming type with the type
guaranteed by a tag or scalar comparison. Equality between numbers retains
every possible width. A stable value unequal to itself is a Float or Double
containing NaN. A successful function tag establishes membership in
`Function` without supplying an invocation signature.

## 75. May source code name the VM class Null?

```ets
function f(x: Any): Object {
    if (x instanceof Null) return x;
    return new Object();
}
```

**Decision.** Hide the VM class from application source. The language
value and type `null` remain available. How to restrict access is open.

**Implementation.** The class is still visible. A test of its VM class
establishes the singleton `null`, so returning the value as `Object` in the
example is rejected. Restricting access to the declaration remains open.

## 76. Do two references to the same bound method compare equal?

```ets
class C { f(): int { return 1; } }
const c = new C();
const first = c.f;
const second = c.f;
```

**Decision.** Retain equality by resolved method and receiver.
`first` and `second` compare equal. The same rule applies to methods
bound to enum receivers. Collection lookup is a separate question (Q77).

**Implementation.** A virtual reference resolves the method on its receiver.
A `super` reference selects the base implementation directly. References
from different expressions can compare equal when they select the same
method and their receivers compare equal. Distinct enum members remain
distinct receivers even when their payloads coincide.

## 77. Which equality relation governs collection lookup?

```ets
const one: byte = 1;
const xs: Any[] = [one];
const found = xs.includes(1);
```

**Decision.** Open. Must `includes`, `Map` and `Set` use the same relation
across numeric representations and separately created bound method
references? Which operations should consider NaN equal to itself?
A hash-based lookup must give equal keys the same hash under its chosen
relation.

**Implementation.** A stored Byte can be missed by an Int query even
when reversing the two representations succeeds. A Long and a Double
representing 4294967296 can compare equal but hash differently. Separate
references to the same bound method can also reach different buckets.
`Map` treats `-0.0` and `0.0` as one key and recognizes NaN as a key.
Two distinct user objects remain separate keys even if their overrides of
`equals` and `hashCode` agree.

## 78. May a library add a supertype without recompiling clients?

```ets
// Library
export final class A {
    unsafeCall(...args: FixedArray<Any>): Any { return undefined; }
}

// Client
function f(x: A | (() => int)): int {
    if (x instanceof Function) return x();
    return 0;
}
```

**Decision.** Allow otherwise compatible library updates to add supertypes
without recompiling clients. Adding `implements Function` to `A` is such
an update. Reject the call `x()` even against the original library.

1. **Diagnostics.** The checker may warn that a test has a known result
   under the declarations available at compilation.
2. **Execution.** Preserve any test whose outcome a permitted update can
   change. A warning alone never justifies removing the test or a branch.
3. **Smart casts.** Retain every alternative that can pass the test under
   a permitted update. Even a final class can acquire an interface.
   In the example, success proves `Function` but cannot establish the
   zero-argument signature. A test of `x instanceof B` can still establish
   `B` when the runtime checks that membership.

**Required cases.** Compile a client against the original library, then
replace only the library. For a parameter `x: A`, both `x instanceof Function`
and `x instanceof Function ? 1 : 0` must observe the change. Repeat with
a saved guard and with a class acquiring `Integral` as a superclass.
Check both versions reject the unsafe union refinements. Verify that
direct membership tests still allow uses justified by the tested type.

**Implementation.** A class test can establish `Entry & Integral` without
eliminating the original `Entry` alternative in favor of `int`. The same
principle applies when an imported interface gains a parent and its local
implementations acquire the new interface indirectly. The compiler relies
on fixed class hierarchies for its built-ins. For example, `Int` cannot
become a `Floating`, and `Array` cannot become a tuple. This does not freeze
the hierarchy of an ordinary library class that extends a built-in.

## 79. Should mutable collections pass themselves to callbacks?

```ets
function increment(xs: Array<int>): void {
    xs.forEach((value, index, array) => { array[index] = value + 1; });
}
```

**Decision for readonly interfaces.** Omit the collection argument from
callbacks in `ReadonlyArray`, `ReadonlyMap` and `ReadonlySet`. Keep the
shorter overloads, including those that supply an index or key. Mutable
collections retain their full callback overloads, so `increment` remains
valid. A callback taking `Array<T>` and one taking `ReadonlyArray<T>` are
different parameter types for overriding, even when both erase to `Function3`.

**Open, postponed.** Should mutable collections also omit the collection
argument? In the example the callback could capture `xs` and write
`xs[index] = value + 1`. A named callback that operates on whichever
collection invokes it would need another way to receive that collection.

**Implementation.** Readonly callbacks receive the value and, where
applicable, the key or index. Mutable collections implement those methods
and retain the overloads that pass the collection itself.

## 80. Which methods override one another?

**Decision.** Match the name, accessor kind, method type parameter bounds,
parameter types and rest form after substituting the receiver's type arguments
and renaming method type parameters. The applied parameter descriptors must
also match byte for byte. Erase each method's own parameters using its own
bounds. The result may be covariant. Arrow subtyping is unchanged.

If `A implements I`, then `A | I` and `I` are identical source types.
Overriding `f(x: A | I)` with `f(x: I)` still fails with ESE293853.
Otherwise a call to the original slot could silently invoke the base body.
Overriding `Base<T>.f(x: T)` in `Base<string>` with `f(x: string)` remains
valid. A bridge implements the original generic slot.

**Implementation.** The VM matches a method name and the complete emitted
prototype, including the result. It does not resolve parameter or return
classes to select a method. The compiler emits bridges for generic erasure
and covariant results. Interface defaults follow question 7.

## 81. Do references to a bridge and its target compare equal?

```ets
class A { f(): Object { return "old"; } }
class B extends A { override f(): string { return "new"; } }
function compare(a: A, b: B): boolean { return a.f === b.f; }
const x = new B();
compare(x, x); // false
```

**Decision.** Compare the receiver and the selected method entry. Both calls
return `"new"`. The reference through `A` selects the bridge returning
`Object`, while the reference through `B` selects the method returning
`string`. Both `==` and `===` return false.

**Implementation.** Bound references use the entries selected by the VM.

## 82. What can be thrown, caught or used as a cause?

```ets
try {
    throw new NullPointerError();
} catch (e) {
    console.log(e instanceof Exception); // true
    console.log(e instanceof Error);     // false
    throw new Error("failed", {cause: e});
}
```

**Decision.** `Error` and `Exception` are separate subclasses of `Throwable`.
A catch parameter has type `Throwable`. A cause must be a `Throwable` or
`undefined`. A string cannot be a cause.

**Implementation.** The checker requires a subtype of `Throwable` at
`throw`. A single untyped catch handles both branches. Promise rejection
handlers receive the original throwable. The VM uses the same base class
for native exceptions and their causes.

## 83. Should spreading a string use its iterator?

```ets
function widened(text: string): string | string[] { return text; }
const text = "😀";
const direct: string[] = [...text];             // Two elements today
const throughUnion: string[] = [...widened(text)]; // One element today
```

**Open.** Should both spreads produce one element, as `for (const part of text)`
does?

**Implementation.** Direct string spread indexes UTF-16 code units. A union
spread uses the string iterator for its string constituent. Preserve both
behaviors until the decision. `string_spread_code_points.ets` records the
uniform behavior and is on the runtime suite's ignored list.

## 84. Is asynchronous iteration syntax supported?

**Decision.** Reject `for await (... of ...)`. Use `for ... of` to visit the
values of a synchronous iterable. If it contains promises, the loop variable
receives the promise. A separate `await` expression can wait for it.

**Implementation.** The parser diagnoses `for await` at the `await` keyword.

## 85. Should closures share a classic for loop's variable within an iteration?

```ets
const reads: Array<() => int> = [];
for (let i = 0; i < 4; i++) {
    reads.push((): int => i);
    i++;
}
```

**Open.** Should `reads[0]()` return `0`, the value when the closure is
created, or `1`, the value after the write in the same iteration?

**Implementation.** Classic `for` captures the value at closure creation.
A mutable `for ... of` binding is shared with closures from its own
iteration. Both behaviors are preserved when constructing typed bodies.

## 86. When should an invalid write to an erased recursive array throw?

```ets
type Item = string | FixedArray<Item>;
function overwrite(items: FixedArray<Object>): void { items[0] = new Object(); }
function count(...items: FixedArray<Object>): int { return items.length; }

let items: FixedArray<Item> = ["ok"];
overwrite(items);
count(...items);
```

**Open.** Does the [array store rule](runtime/plugins/ets/doc/spec_700/7_expressions.rst#L509)
require `ArrayStoreError` at the write even when the runtime descriptor
cannot distinguish `Item` from `Object`? Should the language restrict the
writable conversion in this case?

**Implementation.** The current descriptor permits the write. A subsequent
read as `Item` throws `ClassCastError`, even when its result is discarded.
Spreading the array [copies its elements](runtime/plugins/ets/doc/spec_700/7_expressions.rst#L2350)
and applies the same check before passing the copy to `count`. Previously
the spread bypassed the check. The [runtime regression](frontend/test/runtime/ets/recursive_array_erasure_read_guard.ets)
covers both reads and the spread.

## 87. Should a namespace re-export introduce a local name?

```ets
export * as lib from "./source"
function use(): void { lib.f() }
```

**Decision.** Reject the call with ESE0143. A re-export introduces a name
for consumers only. To call `lib.f()` here, put
`import * as lib from "./source"` before the re-export.
An independent local name may also denote a different module.

The same lookup rule applies to `export {f as g} from "./source"`.
See the [negative test](frontend/test/ast/parser/ets/re_export/namespace_not_local.ets)
and the [importer](frontend/test/runtime/ets/re_export_class/import_class.ets).

## 88. Should character formatting require an explicit conversion?

```ets
function render(c: char): string { return `<${c}>`; }
const a = `<${c'λ'}>`;
const b = "<" + c'λ' + ">";
```

**Current behavior.** All three forms produce the same text for the same
character. Before the constant evaluator changed, a written character could
trigger ESE4201 even though the same value in a parameter was formatted
correctly. This also depended on whether other operands were constant.

**Open.** Should both concatenation and interpolation keep this conversion?
The [string context rules](runtime/plugins/ets/doc/spec_700/6_conversions.rst#L165)
do not list `char` explicitly. [Interpolation](runtime/plugins/ets/doc/spec_700/7_expressions.rst#L8097)
uses the same rules as concatenation. Any restriction should apply during
type checking and be independent of constant evaluation.

## 89. Can a declaration named Array change bracket syntax?

**Decision.** `T[]` and `readonly T[]` select the standard array types.
In `new T[n](fill)` the compiler selects the standard factory. A written
arrow selects the standard constructor and runs once per index. A callable
passed by name is a fill value. Written `Array.create` and `new Array`
follow ordinary lexical lookup.

**Implemented.** [Array lookup](frontend/test/runtime/ets/array_bracket_lookup.ets)
and [construction](frontend/test/runtime/ets/initialized_array_calls.ets)
exercise both rules under shadowing. A named type after `readonly` must
resolve to a resizable array or tuple, including through an alias.

## 90. Which errors must an importer report in an unused source body?

Suppose a client imports `read` from this file. Vary the body of `unused`
one line at a time.

```ets
export function read(): int { return 7; }
function unused(): void {
    missing();
    let a: int = "wrong";
    let b = "text" - 2;
    const n: byte = 150;
    let items = new int[-1](0);
    let z = 1 / 0;
}
```

**Decision.** The producer checks implementation bodies. A client importing
`read` must not fail because of a semantic error in the unused body above.
This applies equally to name lookup, type checking and constant evaluation.
When the dependency is itself an input to the build, check its bodies in
full, regardless of which input first caused the module to be loaded.

Source still has to parse. The importer validates declarations and checks
expressions needed to establish the types it consumes. For example, an
error that prevents inference of a required return type can block an
import. An independent expression in an unrelated body cannot.

**Zero divisors.** A precise compile-time error is optional. With a
runtime numerator, `f() / 0` and `f() % 0` each call `f` once before
raising `ArithmeticError`. See the [runtime test](frontend/test/runtime/ets/typed_constants.ets).

**Implementation pending.** In the example, `missing()` and the invalid
assignment to `a` fail only in the producer. The subtraction and the
out-of-range byte still fail the import. The dependency constant evaluator
can even request a body scope solely for this check. See the
[module tests](frontend/test/options/modules.py).

An earlier Preso demo trial examined 4,131 declaration initializers and
50 module assignments in place of 28,009 candidate expressions. The
demo ABC matched.

## 91. Can adding a supertype change a union descriptor?

**Decision.** For a declared union with unchanged constituent descriptors,
its descriptor must be identical before and after the hierarchy changes
allowed by [question 78](#78-may-a-library-add-a-supertype-without-recompiling-clients).
The same rule applies in fields, parameters, results, fixed arrays and bounds.

Expand aliases, flatten nested unions, erase each member, sort by emitted
name and remove duplicate descriptors. `Any` absorbs the other members.
`never` and `undefined` use the undefined slot, omitted when another slot
remains. Keep `null` distinct. A single remaining slot stands for itself.
Never discard a nominal descriptor on the evidence of a subtype edge.

For example, `I | A` and `A | I` describe the same slot. If a later
version of `A` implements `I`, reflection still reports both members.
Source type equality can change. Overload selection on recompilation can
therefore change too. See the [mixed library tests](frontend/test/options/modules.py).

**Migration.** If the old compiler already reduced a published union to a
supertype, rebuild that producer and its clients together. The old ABC
does not encode the discarded member.

## 92. Can two paths inherit different applications of one interface?

**Decision.** Each generic interface has one ordered list of source type
arguments in a class or interface. Substitute along every inheritance path,
including the superclass chain. Equal applications through a diamond are
valid. Distinct applications fail with ESE0181 even for marker interfaces
and even if their arguments erase to the same descriptor.

For example, if `Child extends Base implements Sink<U>`, adding `Sink<S>`
to `Base` is incompatible with that child when `S` and `U` differ.
The VM sees only the erased slot. An old bridge on `Child` can accept a
call intended for `Sink<S>` and fail when it casts the argument to `U`.
Rechecking the child detects the conflict. Fix the hierarchy before
deploying the new library with those subclasses.

## 93. Can a subclass redeclare an inherited public field?

**Decision.** A public instance field has one declaration in the class
hierarchy. A second declaration is an error (ESE1357366), even with the
same type, an initializer or an explicit `override`. To change its initial
value, assign the inherited field in the derived constructor. For a
readonly field, pass the value to the base constructor. This rule
supersedes the public field override examples in the bundled specification.

A class can still implement an interface property with a field. Private
fields remain local to the declaring class. Protected field overrides
still require identical types after substitution.

Static fields are not inherited. If `A` declares a static field `x`, then
`B extends A` can declare its own static `x` with independent storage.
Without that declaration, `B.x` is an error and callers must use `A.x`.
Forbidding this reuse would require a separate rule.

## 94. Can a namespace rename a local export?

**Decision.** Inside a namespace, export the declaration directly or use
`export { C }`. Renaming it with `as` is an error (ESY328818). Module export
lists and re-exports still support aliases.

## 95. What does it mean to split a module into files?

**Decision.** A named module has one root, one lexical scope and one
ordered body. The root lists its parts in source order. A part contributes
complete top-level items to that body. Each item retains its physical
source location and relative locators. A part introduces no scope, import
environment, export boundary, runtime record or initializer of its own.

```ets
// graphics.ets
module graphics with "./storage.ets", "./draw.ets";
import { Point } from geometry;

initialize();
```

```ets
// storage.ets
module graphics part

let last: Point | null = null;
function initialize(): void { last = null; }
```

```ets
// draw.ets
module graphics part

export function draw(p: Point): void { last = p; }
```

Lexical scopes form a tree. The module root owns imports and re-exports
from other modules. Every part sees the same bindings, including private
declarations and imported extensions.

Parts may export their own declarations. Reopening a namespace in the same
owner contributes to the same nested scope. Imports refer to declarations
in other modules without making those modules lexical parents.

Resolve the list relative to the root. Each entry must identify a distinct
part of the named module. Only the root lists parts. A part cannot be
imported, re-exported as a module or targeted by `initModule`. Finding
other files with matching names cannot add members to a module.

**Order.** Interpret the root's import section, the listed bodies in
written order, then the root body as one ordinary source unit. An
explicit `initModule` operation keeps its place in that sequence. This
preserves the first-applicable overload order, early-read rules and
initialization triggers of the equivalent single file. Scope membership
does not make storage readable early. A type-only reopening must never
move an initializer to the first occurrence of a namespace.

**Acceptance test.** Inline the parts in place, preserving locator targets.
The same references, overloads, captures, diagnostics apart from source
locations, observable effects and published signatures must result.
Renaming a file and updating its locator, or reversing discovery order,
cannot change behavior. Reordering the list is a source edit.

**Implementation.** The [compilation unit rules](frontend/docs/import_export.md#compilation-units)
now use explicit parts. The [module tests](frontend/test/options/modules.py)
compare split and inline bodies, exercise both source orders and compile
consumers after removing the producer's sources. The unquoted module
request in the example belongs to decision 96.

## 96. What does an import bind?

**Decision.** Each import specifier binds one target at one local name.
The name may be a path. Equal bindings behave identically regardless of
the syntax that introduced them. The examples illustrate the bindings.

| Import | Local name | Target |
|---|---|---|
| `import { Point } from graphics.geometry` | `Point` | The exported Point |
| `import { Point as P } from graphics.geometry` | `P` | The same Point |
| `import * as Geo from graphics.geometry` | `Geo` | The module's public namespace |
| `import module graphics.geometry` | `graphics.geometry` | The same public namespace |

A member may itself be a namespace or an ordered overload family.
A default import selects the default export. The same binding rules
apply to types and values (Q101).

In `import type from M`, the default binding is named `type`. Within
braces, `{ type as T }` selects the name `type`. The same rules apply to
quoted requests.

The dotted operand requests the module declared under exactly that name.
It is independent of lexical variables. A quoted operand locates a
provider. Slashes belong to paths. Two operands selecting the same
provider preserve identity and initialization. For example, if
`"./shapes"` identifies graphics.geometry, `import module "./shapes"`
introduces `graphics.geometry`. A filename or package mapping cannot
supply a missing declared name. A module without one needs an explicit
binding or a member selection.

An import introduces only the requested binding. In particular importing
Point alone does not grant `graphics.geometry.Rectangle`. Otherwise even
adding an unrelated alias could disrupt an existing use of `graphics`.
Request both bindings to use both forms. For a module named graphics,
`import module graphics` and
`import * as graphics from graphics` are equivalent.

Resolve imports without textual priority. Repeating an identical binding
is harmless. Distinct targets competing for the same explicit local name
conflict. This includes independent overload families and declarations
read from different files. A producer and its verified contract describe
one target. Import order does not schedule user code. Explicit
initialization is an executable operation.

**Mixed builds.** A standalone declaration can expose a narrower API
when it is the only provider. If a compilation also loads the source or
binary of that module, both must expose the same public API. This holds
for transitive dependencies as well as direct imports. Compare the
providers of types in the API after resolving imports. For example, the
same relative path in two directories can select different modules.
A second import cannot grant a constructor omitted from the declaration
or change the type of a field.

**Publication.** An export supplies a public binding to its target.
[Re-exports](#87-should-a-namespace-re-export-introduce-a-local-name)
introduce no local name. Forwarding a declaration preserves its original
identity, access restrictions and overload order. Forwarding a module
exposes only its exports through that binding. A private dependency of
the producer supplies no names to a consumer.
Several paths to the same declaration agree. A cycle of aliases alone
cannot define a missing declaration.

## 97. How do qualified paths, namespaces and module identities interact?

**Decision.** A prefix can exist solely to reach a requested child.
The prefix alone has no value, file, initialization or runtime record.
Only a real module can satisfy a request for the parent itself.
A separate child module does not inherit its parent's lexical scope.
A namespace declared inside that parent does.

Assume graphics exports version but no geometry, and graphics.geometry
exports Point.

```ets
import module graphics.geometry;
import module graphics;
import * as G from graphics;
```

| Use | Expected result |
|---|---|
| `graphics.version()`, `G.version()` | Same function |
| `graphics.geometry.Point` | Supplied by the first import, even without either parent import |
| `G.geometry.Point` | Missing member unless graphics publishes geometry |

Removing `import module graphics` removes only `graphics.version()`.
An alias of the parent exposes exactly its exports. If graphics adds
`export * as geometry from graphics.geometry`, both paths to Point work.
Following a re-export back to an owner does not restart lookup at the
local root.

A structural prefix alone cannot be exported as a module. Qualifying
the current module by its own name also selects its public bindings.
Private names remain available lexically.

At each component, consider both a public member and the next component
of an explicitly bound path. Identical targets agree. A path can continue
through a real module or namespace only if it owns that prefix. A function,
value, class or alias to an unrelated owner cannot acquire the requested
child. Report a conflict at the contested component. A suffix or a
successful overload must never decide which earlier prefix was meant.

**Defining names.** Each complete module or namespace name has one
defining owner in a composition. A namespace geometry defined in graphics
and an independent module graphics.geometry cannot coexist. This holds
even if the namespace is unexported, the members are disjoint, or callers
use different aliases. Visibility controls lookup. It does not release
the defining name. A forward creates no second definition.

A genuine namespace graphics.geometry and the separate module
graphics.geometry.transforms do not claim the same name. The latter
only needs a prefix at geometry. It gains no access to private members.

Check required definitions together when the relevant evidence is
available. Neither a directory of possible providers nor a cache of
loaded modules defines the program. Independent builds need not be
able to diagnose a conflicting combination before it is assembled.
Never silently substitute one definition for another.

## 98. Can a value shadow a type or a module qualifier?

**Decision.** Yes. For an ordinary name, select the nearest lexical
binding before checking its kind. Apply the rule to simple names and
the first component of qualified names in annotations, construction
and expressions. Inner declarations shadow outer bindings, including
the implicit standard names and the root `std`. A wrong kind, missing
member, invalid early read or failed call never restarts lookup.

```ets
class T {}
function f(T: T): T {
    let x: T = T; // Error. The annotation selects the value parameter.
    return T;
}
```

The signature types see the enclosing class and any applicable type
parameters. The function's own value parameters enter the environment
for default expressions and the body. All parameter names shadow outer
bindings in every default expression. Initialization proceeds left to
right. A default can read an earlier parameter, including its initialized
default value. Reading the current parameter or any later parameter is
an error, even if it is optional or a rest parameter. Defaults cannot
capture body locals.

A local value Q hides a module alias Q in `Q.Item`, `new Q.Item()` and
`Q.Item.create()` alike. The same rule lets a local Int hide the short
standard name while `std.core.Int` still selects the standard type.
A local std hides that path too. An explicit `import * as Core from std.core`
preserves access through `Core.Int` while Core remains unshadowed.

The module's own public path, the implicit standard bindings and explicit
imports determine the available roots. Loading or initializing a
dependency grants no names. Import-free discovery and an absolute root
escape are deferred.

**Assessment.** Keep explicit imports. An absolute spelling could avoid
an alias when a local hides a long module name. There are two separate
choices here.

* Bypassing a shadowing declaration for an already imported module would
  need distinct syntax. An import alias already handles that case and
  follows the ordinary scope rules.
* Discovering a module without an import would require a definition of
  which providers the caller may use. A private dependency of a facade
  can disappear from its generated declaration. Using every loaded
  provider would therefore give source clients more names than binary
  clients. The same file could also compile only in a batch that happens
  to include the missing provider.

To offer discovery later, limit it to declared direct dependencies and
give the compiler, IDE and build driver the same module index. A use must
record a dependency on the selected provider. Incremental builds must
also invalidate a failed lookup when that provider appears. Otherwise a
clean build and an incremental build can select different names.
Resolving a path must obey exports and leave initialization order alone.
Calling `initModule` still grants no names.

## 99. Which names are intrinsic, and what must survive compilation?

**Decision.** The standard type names `bigint`, `boolean`, `byte`,
`char`, `double`, `float`, `int`, `long`, `never`, `number`, `object`,
`short`, `string` and `void` are ordinary identifiers in every position.
This supersedes their previous classification as reserved words.
Escaping a letter makes no difference to lookup.

A field `int: int` uses the standard type unless a lexical binding
hides it. Fields require a receiver. A local `let int = 1` hides the
standard type, so a later `let x: int` is an error. A declaration
`class string {}` makes `new string()` construct that class.
A string literal still has the standard string type.

The implicit standard scope supplies `string`, `number`, `bigint` and
`object` directly. They denote the standard String, double, BigInt
and Object types without introducing exported library aliases.
The standard declaration `std.core.never` denotes the bottom type.
An unrelated declaration named `never` has no such property.

Library declarations such as `String`, `Number`, `Int`, `Array` and
`Object` follow ordinary lookup, including in type parameter lists.
The compiler supplies six more type bindings in the implicit standard
scope. These are `Any`, `FixedArray`, `ValueArray`, `Awaited`, `ReturnType`
and `NonNullable`. Their special semantics apply only when lookup selects
that binding. For example, `class Box<Any> { item: Any }` uses its type
parameter, and `box.Any()` calls a method. If a local value hides the
standard type, using that value as a type is an error.

A base type must resolve to an extensible class. If `C` is such a class,
`extends ReturnType<() => C>` and an alias for that type have the same
meaning as `extends C`. The usual access and cycle checks apply.

The [lexical rules](runtime/plugins/ets/doc/spec/2_lexical.rst#keywords) and
[predefined types](runtime/plugins/ets/doc/spec/3_types.rst#predefined-types)
use the same distinction between keywords and ordinary names.
`any`, `unknown`, `eval` and `arguments` are ordinary identifiers.
Contextual keywords act as syntax only where the grammar calls for it.
For example, `readonly x: int` declares a read-only field and
`readonly: int` declares a field named `readonly`. In a type annotation,
`readonly[]` denotes a read-only empty tuple. Use `(readonly)[]` for an
array whose element type is named `readonly`.

The [keyword table](frontend/lexer/scripts/keywords.yaml) separates
reserved words from contextual words. A contextual word can be used as
a name unless the enclosing production selects its grammatical role.
For example, `async get()` names a method, while `get size()` declares
an accessor. The [module initialization statement](frontend/docs/lowering-phases.md)
requires a standalone direct call. In `initModule().run()` the callee
is resolved like any other function. `yield` is an ordinary identifier.

An explicit [enum base](runtime/plugins/ets/doc/spec/11_enums.rst)
must select the standard binding of `byte`, `short`, `int`, `long`, `float`, `double`, `number` or
`string`. A named type such as `String` or `String.Item` cannot select
the enum representation by spelling.

A standard annotation is declared in the standard library. The checker
resolves its name before it applies target, retention or variance rules.
Two spellings of the same declaration count as the same annotation.
Two declarations named `Tag` in different namespaces are distinct.
For example, `@a.Tag @b.Tag` is legal if each annotation is allowed
there and they denote different declarations.

Written references follow source lookup. Language operations and
compiler-generated references retain their designated declarations
under shadowing, including [bracket syntax](#89-can-a-declaration-named-array-change-bracket-syntax).
A user-defined homonym gains no compiler privilege.

**Acceptance test.** A consumer must resolve the same declarations,
applied types, access rights and overload order against source,
standalone declarations and embedded declarations. For example, a
library declaring its own String and exporting an inferred string
literal must not publish the library class as that literal's type.
Preserve an authorized spelling or diagnose a type that cannot be
published. When diagnostic names collide, identify the two origins.

**Compatibility.** Decisions 95–99 change source lookup, module grouping
and declaration handling. See [module examples](frontend/docs/import_export.md)
and [the lowering rules](frontend/docs/lowering-phases.md).

## 100. What does a type annotation on an array pattern describe?

```ets
type Step = (n: int) => int
let [step, text]: [Step, string] = [(n) => n + 1, "ok"]
```

**Implemented pending review.** Check the initializer as a single value of
the written type, then bind the elements. The annotation supplies the
parameter type of the lambda above. The initializer runs once, even for
an empty pattern. Module and local declarations follow the same rule.

The old compiler accepted the annotation but discarded it. It even
accepted `let [a, b]: Missing = [1, 2]`. We can instead require a typed
temporary and reject annotations on patterns. Either way, exported
variables currently require individual declared types. Write separate
declarations for them.

## 101. Do imports or exports take a `type` modifier?

**Decision.** Remove the modifier from import and export clauses and
individual specifiers. An ordinary import or export preserves the identity
of the declaration and its permitted uses. A class can still be constructed
and its static members accessed through an import.

```ets
import { Box, make } from library
export { Box as Container, make }
export type Boxes = Box[]
```

The last line declares a type alias. The keyword introducing an alias
remains part of that declaration. A binding can still be named `type`
(Q96).

**Implementation pending.** The compiler accepts `import type { make }`
for a function but rejects `export type { make }`. Remove the modifier
from both forms, including namespace imports such as `import type * as M`.

## 102. Can an annotation declaration supply a default value?

**Decision.** Every field is required. Write the value at the use site.
The same rule applies in implementation source and handwritten declarations.

```ets
@interface Priority { level: int }
@Priority({level: 2})
class Task {}
```

The compiler rejects a field initializer with `ESY0411` and an omitted
argument with `ESE0044`. The annotation record contains the field name
and type. The annotated entity carries the argument. This supersedes the
optional initializer in the bundled [annotation rules](runtime/plugins/ets/doc/spec/18_annotations.rst)
and [grammar](runtime/plugins/ets/doc/spec/22_grammar.rst).

## 103. Where can a parameter have a default expression?

**Decision.** Only a function, method or constructor with a body can
evaluate a default. A signature can mark the position optional.

```ets
interface Reader { read(count?: int): int }
class Input implements Reader {
    read(count: int = 8): int { return count }
}
```

The selected implementation supplies the value when the caller omits the
argument or passes `undefined`. This applies the [ambient function rule](runtime/plugins/ets/doc/spec/14_ambients.rst)
to bodyless interface, abstract and native signatures too. A method with
a body in an interface can still supply its own defaults. The old compiler
silently discarded expressions in some bodyless signatures.

An ambient default export can name a binding or declare a typed value.
An expression such as `export default make()` requires implementation
source. Its declaration exposes the resulting type.

## 104. Can a lambda returning `void` discard an integer result?

**Decision.** Both `(): void => 42` and `(): void => { return 42 }` are
errors. An expression body follows the same return check as a block.
For a call that returns an integer, write `(): void => { effect() }`
to discard it. A call returning `void` remains valid in either form.
This follows the [lambda body rule](runtime/plugins/ets/doc/spec/7_expressions.rst)
and also applies through a type alias. An ordinary type named `void`
keeps its lexical meaning.

## 105. Can an extension function be taken as a bound value?

```ets
function bar<T>(this: T): T { return this }
function take(f: Any) {}
function main() {
    let x: int = 5
    let a = x.bar
    take(x.bar)
}
```

**Current behavior.** Both value uses fail with `ESE0087`. In `x.bar()`
the extension is the callee and the receiver supplies its first argument.
Previously `take(x.bar)` could suggest type arguments that would not fix
the program. With a non-generic extension the compiler could abort.
The unbound function `bar<int>` is already available by its lexical name.

**Open.** Should `x.bar<int>` also produce a callable that saves `x` once
and takes no arguments? If so, apply the rule to assignments, arguments
and returns together. Keep ordinary member precedence and overload selection
consistent with calls.

## 106. How does an annotation identify an enum member?

```ets
enum Code { A = 7, B = 7 }
@interface Mark { code: Code }
@Mark({code: Code.B})
class Example {}
```

**Decision.** An enum-typed annotation field accepts a direct reference
to a member of its declared enum. Apply the same rule to every element
of an enum array, including the standard `@Target` list. Resolve names
and aliases by the ordinary lookup rules. A variable holding a member
or a call returning one cannot supply the argument.

The argument identifies the member declaration. Checking it never
evaluates the enum initializer. An enum member access remains a runtime
expression (Q28) and cannot supply a numeric or string annotation field
through implicit conversion.

**Publication.** Preserve the resolved enum and member in declarations
and ETSD. Retained ABC annotations reference the member's static field.
When runtime access requires the object, resolve that field in the loaded
enum. Changing the payload or reordering the members must still select
`Code.B` in the example.

**Implementation pending.** The current emitter stores the payload.
It encodes both members above as `7`. Their identities cannot be recovered
from that encoding alone.

## 107. Which accessors receive an annotation on an interface property?

**Decision.** Apply each declaration annotation to every accessor that
the property declares. Check each application against the annotation's
permitted targets. Retire the separate `INTERFACE_PROPERTY` target.

The shorthand in `Short` places `@Audit` exactly as shown in `Expanded`.

```ets
interface Short {
    @Audit x: int
}
interface Expanded {
    @Audit get x(): int
    @Audit set x(value: int)
}
```

A getter-only annotation is valid on `readonly x: int`. On `x: int` or
`x?: int` it is an error because both declare a setter. To annotate just
the getter of a required writable property, write the accessors separately.
Optional properties retain their default accessors and the behavior of
omitted keys in object literals (Q63).

**Implementation pending.** The checker still classifies both generated
accessors as `INTERFACE_PROPERTY`. For a required property it can accept
an annotation and then reject the explicit accessors in its own generated
declaration.

## 108. Which field receives a positional annotation argument?

```ets
@interface Info { tag: int }

@Info(12)
class A {}

@Info({tag: 12})
class B {}

@Info({value: 12})
class C {}
```

**Decision.** A positional argument binds the sole declared field.
An explicitly named argument must name a declared field. The spelling
`value` has no special meaning. The annotations on A and B both supply
`tag`. Reject the annotation on C because Info has no field named `value`.

Preserve the declared field name in generated declarations, ETSD and
retained ABC annotations. This also applies to the standard annotations.
For example, `@Retention("RUNTIME")` supplies `policy`, and `@Target([])`
supplies `targets`.

**Implementation pending.** The parser gives positional arguments a
synthetic key named `value`. The compiler currently accepts all three
examples and emits different keys for A and B.

## 109. What does an empty annotation target list allow?

```ets
@Target([])
@interface Internal {}

@Internal
class C {}
```

**Decision.** A written `@Target` permits exactly the listed targets.
The empty list permits none. Declaring Internal is valid. Applying it
to C is an error. Omitting `@Target` leaves the annotation unrestricted.

**Implementation pending.** The checker treats an empty list and an
absent restriction alike. The distinction must survive publication and
import.
