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

**Implementation.** Partial. Type application is valid. Consistent checks at inheritance and calls are pending.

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

A generic type application is valid when its arguments satisfy its bounds. Check whether
distinct overloads become ambiguous when the applied type is used in an extends or
implements clause or to call a member.

## 11. Explicit child overrides of substituted overloads

**Decision.** Decided.

**Implementation.** Pending.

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

Reject an extends clause if substitution makes distinct inherited overloads ambiguous,
even when one explicit child method satisfies both contracts. Preserve existing override
relationships when substituting type arguments.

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

**Decision.** Decided for inherited setter contracts. Broader property rules are open.

**Implementation.** Implemented for the example below.

```ets
class Item {}
interface Base { item?: Item; }
interface Derived extends Base { item: Item; }
const value: Derived = { item: new Item() }; // compilation error
```

A getter follows the ordinary rules for method overriding. A writable property must also
satisfy its inherited setter contract. A plain field cannot implement a setter with a
wider input type. The broader design for inherited properties and readonly covariance
remains open.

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


## 21. Ambient declarations in concrete scopes

**Decision.** Decided.

**Implementation.** Pending.

A non-ambient module or namespace cannot contain an ambient declaration. The following
declaration must produce a compilation error in either concrete scope.

```ets
declare function capset(...p: [number]): void;
```

The same rule applies to ambient classes and other ambient declaration kinds.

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

`new Box<string>().get()` has type `string`. The empty constructor stores null, so
using the result as a string throws `ClassCastError`. A box initialized with
`new Box<string | null>(null)` legitimately returns null.

**Decision.** Deferred. Returning `T | null` would expose the existing default to
callers. Throwing on reads from an empty box would require distinguishing an empty
box from a box whose stored value is null.

**Implementation.** Both constructors and the `get(): T` signature remain available.
The frontend also uses boxes to store variables captured by closures.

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
type Choice = "a" | "b";
function choose(x: Choice): int {
    switch (x) { case "a": return 1; case "b": return 2; }
}
```

**Decision. May require revision.** Both values of `Choice` return an integer.
An unchecked cast can still pass `"other"` to `choose`. If no case matches,
the switch throws `NeverError`. An explicit `default` handles that value.
A switch over `string` with these same cases can fall through normally.

**Implementation.** The checker uses the remaining values after each case
to check returns and definite assignment. The compiler tests the actual value
at runtime and emits the throw on the unmatched path.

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

**Decision. May require revision.** Accept the assignment. The guard tells
us which string initializes `t`. A later write can supply any string.
An explicit annotation on `t` determines which writes it accepts.

**Implementation.** When inferring a mutable declaration, the checker widens
`string` with individual literal values excluded to `string`. Reads of `t`
before its first replacement retain the exclusion. For `T extends string`,
a copy of a value of type `T` still rejects an arbitrary string.

## 31. Should a required object pass a class test for its original class?

```ets
class Contact { name?: string; }
function clearIfContact(value: Object) {
    if (value instanceof Contact) { value.name = undefined; }
}
const entry: Required<Contact> = { name: "present" };
clearIfContact(entry);
```

**Decision. Open.** A distinct runtime class for required objects would make
this test return false. It would also change the bytecode signatures of methods
that accept or return required objects. Keeping the same runtime class leaves
the test unable to distinguish the two kinds of object.

**Implementation.** The checker rejects passing `entry` directly to a parameter
of type `Contact`. Passing it through `Object` as shown above succeeds. The VM
then clears the field, and a subsequent string read throws `ClassCastError`.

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
not establish a type for the captured variable in the caller. A lambda
that can assign `undefined` also prevents a caller's guard from establishing
that the shared variable is a string, even if the lambda is never called.

**Implementation.** The checker rejects both uses of the shared variable
as a string. Testing a local copy taken after the call can establish
the type of that copy.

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

**Decision. Open.** Should a saved comparison narrow `x` in `saved`?
Should `repeated` also compile? Its second test relies on knowing which
assignment ran under the same flag. It never tests `x` for undefined.

**Implementation.** The checker accepts both returns while the relevant
variables keep their values.

## 37. Can a test on an optional-chain result narrow its local receiver?

```ets
function read(x: string | undefined): string {
    if (x?.length !== undefined) { return x; }
    return "absent";
}
```

**Decision. Open.** The comparison can succeed only when `x` is a string.
Should that establish the type of `x` at the return, or must the function
test `x` directly? Question 29 covers a receiver known to be absent.

**Implementation.** The checker accepts the return. When a property can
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

**Decision. Open.** Do the successful checks establish types for the later
reads of `x` in both functions? For an erased target, even a successful
check establishes only what the VM tested. For example, a string check can
succeed for `"no"` when the assertion target is `"yes"`.

**Implementation.** The checker accepts both functions. After an assertion
from `Object` to `"yes"`, it allows a later read of the operand as `string`
and keeps its spelling unknown.

## 39. Does a required property keep an explicitly declared undefined value?

```ets
interface Choice { value: string | undefined; }
const a: Choice = { value: undefined };
const b: Required<Choice> = { value: undefined };
```

**Decision. Open.** Both literals supply the key. Should `Required<Choice>`
require the key to be present while preserving its declared value type,
or must `b.value` be a string?

**Implementation.** The checker accepts `a` and rejects `b` because it
expects a string at the supplied key.
