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
const forwarded = empty<string>(); // throws ClassCastError with the current compiler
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

**Implementation.** The compiler already checks individual rest arguments to functions
and constructors. The empty-call and `invoke` checks are pending. It accepts both failing examples above.
In `empty<string>()` the caller receives an empty array of the wrong VM class. In
`make<string>()("value")` the caller supplies an array of strings, but `invoke` copies
it into an array of objects. Both calls throw `ClassCastError` when the caller checks
the returned array.

Forwarding the caller's array to the arrow body is safe only when it permits the
writes the body can make. For example, an arrow that takes `...xs: FixedArray<Object>`
may store `new Object()` in `xs[0]`, even when called through a function type that
accepts only strings.

**Spread arguments remain open.** Can a call use the VM class of an existing array
when creating the rest array for `...xs`? The following example shows why copying
the input's class unconditionally would be wrong.

```ets
function copy<T>(xs: FixedArray<T>): FixedArray<T> { return collect<T>(...xs); }
const words = ["a"] as FixedArray<string>;
const result = copy<Object>(words);
result[0] = new Object();
```

Today `copy<Object>(words)` throws `ClassCastError` before the write. Copying the
VM class of `words` would instead create an array of strings. The write would then
throw `ArrayStoreError`, even though `result` has type `FixedArray<Object>`.

The empty call also occurs in the standard library. `Array<T>.toSpliced(start)` calls
`this.toSpliced(start, this.actualLength)`, passing no items to the overload with `...items`. A
subclass of `Array<Any>` can override that overload and receive the call. For a subclass
of `Array<string>` the array check throws before the override body runs. Should calling
the one-argument overload be guaranteed to invoke the subclass's override?

## 24. What can `await` return when `resolve` receives a promise through an `Object` parameter?

```ets
async function show(value: Object): Promise<string> {
    const p = new Promise<Object>((resolve, reject) => resolve(value));
    const obj: Object = await p;
    return obj.toString();
}
```

**Implementation.** `show(Promise.resolve<null>(null))` compiles. The value passed to
`resolve` is an object. At runtime the outer promise waits for the inner promise and
takes its value, `null`. Reading the result as `Object` throws `ClassCastError`.

**Decision.** Open. Should `await p` in this example produce the inner promise object or
its value, `null`? If it must produce `null`, can the language allow `resolve(value)`
here? If so, what type should `await p` have? Inside `show`, the compiler knows only
that `value` has type `Object`.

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

**Implementation.** The compiler accepts `first` and gives `numbers` the type
`Array<int>`. At runtime the slot is `undefined`. `Promise.all` puts that value in its
result, and reading it as an `int` throws `ClassCastError`. Explicitly writing
`Promise.all<int>(slots)` is also accepted. With `Promise.all<int | undefined>(slots)`,
the compiler correctly gives the element type `int | undefined`.

**Decision.** Open. For the fixed-array overloads of `all`, `allSettled`, `any` and
`race`, must the caller's type argument include `undefined` when a slot may contain it?
The alternative is to allow `undefined` in the result of every fixed-array call. The
difference shows up both with an explicit type argument and with a fully initialized input.

| Call | Type of `await` if the type argument must cover the input | Type of `await` if every result allows `undefined` |
| --- | --- | --- |
| `Promise.all(slots)` above | `Array<int \| undefined>` | `Array<int \| undefined>` |
| `Promise.all<int>(slots)` above | Compilation error | `Array<int \| undefined>` |
| `Promise.all(xs)` for `xs: FixedArray<int>` | `Array<int>` | `Array<int \| undefined>` |
