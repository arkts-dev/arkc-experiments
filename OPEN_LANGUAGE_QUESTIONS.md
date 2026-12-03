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

## 22. Fixed-array element types

**Decision.** `FixedArray<Int>` is a valid annotation. Literals and filled constructors check their
initializers against the element type. A filled constructor evaluates its initializer once, even
when the length is zero. Allocation requires a known runtime component class, so a
generic body may construct `FixedArray<Array<T>>` from a literal but cannot construct `FixedArray<T>`.
An unfilled reference array also requires its element type to match the erased slot type.

**Implementation.** Reads from a reference array check for undefined when the element type excludes it.
An assertion from `Any` to `FixedArray<Int>` warns, and an `instanceof` test against that type is rejected.

## 23. Runtime class of a generic rest array

**Decision.** A call that packs individual arguments into a fixed array needs the component
class required by its applied signature. Three cases are open.

- May an erased generic function omit every rest argument when the component class
  depends on a type parameter?
- When the only rest argument is a spread, should the copy preserve the input's runtime
  class? A variable of type `FixedArray<Object>` can refer to a fixed array whose VM
  component class is `std.core.String`. With that class, storing a fresh `Object` in the copy throws
  `ArrayStoreError`.
- Can an arrow or bound method reference be created if its invoke method must reconstruct
  a rest array of unknown class? The caller's rest type can be narrower than the
  implementation's rest type through ordinary arrow subtyping.

**Implementation.** A scalar rest argument requires a known component class at the call
or constructor invocation. The compiler still accepts empty and spread-only calls whose
target array class depends on substitution. Their result can have the VM class of the
bound. An arrow can also lose the component class in its generated invoke method.

```ets
function collect<T>(...xs: FixedArray<T>): FixedArray<T> { return xs; }
function empty<T>(): FixedArray<T> { return collect<T>(); }
```

`collect<string>()` creates a `String[]`. Calling `empty<string>()` creates a `Y[]`
inside `empty` and throws `ClassCastError` on return. The callee can retain the array it
received, so replacing it at the return site would change its identity.

The standard library's `Array<T>.toSpliced(start)` calls the variadic overload on the
same receiver with an empty rest array. An override on `Array<Any>` receives the call.
An override on `Array<string>` throws `ClassCastError` on entry because it requires
`String[]`. Whether a call to one overload must invoke an override of the other is open.

```ets
function make<T extends Object>(): (...xs: FixedArray<T>) => FixedArray<T> {
    return (...xs: FixedArray<T>): FixedArray<T> => xs;
}
const xs = make<string>()("value"); // The caller expects the VM class std.core.String[].
```

## 24. Promise resolution of an object that also implements PromiseLike

**Decision.** Open. A nominal value can also implement `PromiseLike<U>` with an unrelated
fulfilled type. Should resolving a promise with such a value adopt the thenable, and what
fulfillment type can the caller rely on when the value is passed through a base type?

**Implementation.** For a `Data extends Array<int> implements PromiseLike<null>` that
fulfills with null, the resolver of `Promise<Array<int>>` accepts a `Data`. The runtime
adopts its null fulfillment. Awaiting that promise as an array throws `ClassCastError`.

## 25. Undefined elements in fixed-array inputs to Promise combinators

**Decision.** Open. Should an undefined element require a type argument that includes
`undefined`, or should the fixed-array overloads include `undefined` in the fulfillment
type? The same question applies to `all`, `allSettled`, `any` and `race`.

**Implementation.** All four overloads accept `FixedArray<PromiseLike<U> | U | undefined>`.
Their result types account only for `Awaited<U>`. In the following example the promise
fulfills, then reading the first element as an integer throws `ClassCastError`.

```ets
const slots = new FixedArray<int | undefined>(1);
const result = await Promise.all(slots);
const first: int = result[0];
```

The checker infers `Array<int>` for `result`. With `Promise.all<int | undefined>(slots)`,
the first element has type `int | undefined` and its value is `undefined`.
