## Selected phases in `es2panda`

Examples illustrate transformations. See [GetPhaseList](../compiler/lowering/phase.cpp)
for execution order and [AST ownership](ast-ownership.md) for what each
phase can read and change.

- `plugins-after-parse`: call compiler plugins that work immediately after parsing, if any.

- `TopLevelStatements`: move top-level statements into a synthetic class. For example,
```
class C {
  public constructor() {}
}

let x = 33

function f(): int {
  return x
}
```
becomes
```
class C {
  public constructor() {}
}

abstract class example {
  public static main() {}

  public static _$init$_() {
    x = 33;
  }

  public static x = 33;

  public static f(): int {
    return x;
  }


  public static _$trigger_cctor$_() {}

}
```

- `SyntaxLowering` rewrites local syntax in child-first order before
  scope creation. It expands bracket types into lexical references to
  `Array` or `ReadonlyArray`, except for annotation fields. It visits
  both types in an ambient index signature before creating the getter
  and setter.
```
declare class A  {
  [index: number]: string  // indexer declaration
}
```
is converted to:
```
declare class A  {
  $_get(index: number): string
  $_set(index: number, value: string): void
}
```

- The same syntax pass expands optional chains. The generated block
  evaluates the receiver once. A nullish receiver skips the selector
  and its arguments at runtime. The checker still diagnoses independent
  errors in skipped expressions.
```
c?.f()
```
is replaced by
```
({let gensym$_1 = c;
  ((gensym$_1 == null) ? undefined : gensym$_1.f())})
```

- An expression-bodied arrow becomes a block with a return. An explicit
  primitive `void` return annotation produces an expression statement.
```
(): int => 33
```
is replaced with
```
(): int => { return 33 }
```

- `DefaultParametersLowering` moves each initializer into a conditional
  at the beginning of the body. The caller passes `undefined` for an
  omitted argument. Initializers execute in parameter order, so a later
  one can use an earlier result. Declaration output retains the written
  parameter name and marks the parameter optional.

- `ScopesInitPhase` creates lexical scopes and declaration bindings for
  the resulting tree, including generated temporaries.

- `SyntaxLowering` also turns interface properties into accessors before
  scope creation. A readonly property has only a getter. Only a written
  `?` supplies defaults. An explicit union with `undefined` still requires
  an implementation. The checker matches class fields to resolved accessor
  signatures after substituting type arguments.
```
interface I {
  v: int
}
```
is converted to
```
interface I {
  get v(): int
  set v(v: int)
}
```

- `EnumLoweringPhase` generates a final class extending `std.core.Enum`.
  Each constant is a static readonly instance. The base class stores its
  name and ordinal. The concrete class stores the declared value and
  exposes it through the instance method `valueOf()`. Static `valueOf(name)`
  looks up the constant by name and throws `IllegalArgumentError` on a miss.
  `fromValue(value)` searches by payload in reverse declaration order.
  `values()` returns a new fixed array of the same instances in declaration order.

- `PrepareModuleDeclarations` produces the requested syntax dump. Parse-only
  compilation stops here. Otherwise it places the synthetic global class after
  imports and drops the import scaffolding of the simultaneous compilation root.

- `ResolveIdentifiers` binds imports and lexical names on the prepared modules.
  Member lookup and overload resolution can still require type information.

- `CheckerPhase` records semantic facts on the bound occurrences. It leaves
  syntax intact. A skipped operand can lack a type.

- `FieldAccessorPhase` creates the methods needed for fields that implement
  interface properties, including inherited storage. It binds and checks
  the new methods before lint, metadata serialization and declaration generation.
  See [AST ownership](ast-ownership.md) for the phase and hook contracts.

- Typed body construction applies enum payload conversions and converts conditional arms before merging their results.
- Typed body construction emits the checked null test and conditional branches
  for optional chains. For string addition it joins adjacent string constants
  on the left spine. A grouped right operand is evaluated separately so calls,
  conversions and exceptions keep their source order.

```
enum Commands {
  Open = "fopen",
  Close = "fclose"
}

function f(d: Commands): boolean {
   return d == Commands.Close
}
```
gets translated to
```
enum Commands {
  Open = "fopen",
  Close = "fclose"
}

function f(d: Commands): boolean {
    return (#Commands.toString(d) == #Commands.toString(Commands.Close));
}
```

- Typed body construction expands array spreads and packs rest arguments using the checked operand types.
```
    let a = [1, 2, 3];
    let b = [-1, -2, ...a, -3, -4];
```
becomes
```
    let a = [1, 2, 3];
    let b = ({let length: int = ((4 + a.length) + 0);
    type typeOfTempArray = double;

    let tempArrayVar: typeOfTempArray[] = new typeOfTempArray[length];
    let newArrayIndex = 0;
    tempArrayVar[newArrayIndex] = -1
    newArrayIndex++
    tempArrayVar[newArrayIndex] = -2
    newArrayIndex++
    let elementOfSpread2: double;
    for (elementOfSpread2 of a) {
      tempArrayVar[newArrayIndex] = elementOfSpread2;
      newArrayIndex++;
    }
    tempArrayVar[newArrayIndex] = -3
    newArrayIndex++
    tempArrayVar[newArrayIndex] = -4
    newArrayIndex++
    tempArrayVar});
```

- `plugins-after-check` sees the selected signatures. A typed plugin can register
  input slots, body transformations and argument operations while retaining
  the checked call and its trailing lambda.
  The compiler checks overloads and inherited methods against their physical
  signatures once the plugin supplies implicit parameter types. Generated bridges
  forward these parameters together with the converted source arguments.

- `BuildTypedBodies` translates checked functions to typed IR. It preserves the
  selected overload and applied types, evaluates receivers before arguments, and
  gives a compound update one receiver and key for both its read and its write.
  A discarded result still performs runtime checks. `Unbox` assigns physical
  slots and verifies the body before emission. Method bridges enter this path
  with their selected virtual target.

- Stackless compilation builds each body once. Object literals retain their
  checked inputs until their implementation class is available. A method
  receives the generated receiver, parameter slots and captured storage,
  then builds its typed body from the original checked method.
  Local write analysis is shared by the body and its nested closures. A lazy
  argument also creates a capture boundary. Its implementation can receive
  the lexical receiver, shared cells and the implicit inputs it uses.
- Only stackful compilation runs the compatibility phases for updates, async
  functions, boxed locals and closures before building residual bodies.

- `ConstStringToCharLowering`: convert single-char string constants to char constants where appropriate
```
public static f(c: char) {}
f("c")
```
is converted to
```
public static f(c: char) {}
f(99)
```

- Stackful `BoxingForLocals` boxes local variables that are both
  + effectively non-constant (get modified somewhere)
  + captured in a lambda or local class
```
function f() {
  let c = 33;
  let lam = (): int => {
    return c;
  };
  c = 44;
}
```
converts to
```
function f() {
  let c = new IntBox(33 as int);
  let lam = (): int => {
    return c.get() as int;
  };
  c.set(44 as int) as int;
}
```

- `StackfulClosureLowering`: build lambda classes for the explicit stackful mode. Stackless closures are lowered from checked bodies.
```
class C {
  private p = 1;

  public f(): int {
    let ll = 2;
    let lam = () {
      return (this.p + ll);
    };
    return lam();
  }
}
```
converts to
```
class C {
  private p = 1;

  public f(): int {
    let ll = 2;
    let lam = new %%lambda-lambda_invoke-0(this, ll);
    return lam();
  }

  public lambda_invoke-0(ll: int): int {
    return (this.p + ll);
  }

}

final class %%lambda-lambda_invoke-0 implements arkruntime.Function0<Any> {
  public $this: C;

  public ll: int;

  public constructor($this: C, ll: int) {
    this.$this = $this;
    this.ll = ll;
  }

  public invoke(): Any {
    return this.$this.lambda_invoke-0(this.ll);
  }
}
```

Calls keep the checked arrow signature. Code generation invokes the matching functional interface directly and packs arguments for `FunctionN` after evaluating them in order.

- The checker selects the map constructor, setter and traversal methods. A
  typed sequence allocates the map once and visits its entries in source order.
  A spread invokes the source map's virtual `forEach` with a callback that
  writes to the destination, including when an override retains that callback.

In
```
class C {
  private x: int[] = [1, 3, 5];

  public $_get(ind: int): int {
    return this.x[ind];
  }

  public $_set(ind: int, val: int): void {
    this.x[ind] = val;
  }
}

function main() {
  let c = new C();
  c[1] = c[2];
}
```
the last line converts to
```
  c.$_set(1, c.$_get(2));
```

- Typed `for ... of` binds the receiver once. Native arrays use indexed
  loads. Object iterables invoke the checked iterator methods and test `done`
  before reading a value. A union selects its traversal without duplicating
  the loop body.
```
class A {
    data: string[] = ['a', 'b', 'c'];
    $_iterator() {
      return new CIterator(this);
    }
}

class CIterator implements Iterator<string> {
    index = 0;
    base: A;
    constructor (base: A) {
        this.base = base;
    }
    next(): IteratorResult<string> {
        if (this.index >= this.base.data.length) {
            return {
                done: true,
                value: undefined
            }
        }
        return {
          done: this.index >= this.base.data.length,
          value: this.base.data[this.index++]
        }
    }
}

function main(): void {
    let res = "";
    let a = new A();
    for (let x of a) res += x;
}
```
the `for of` loop converts to
```
    let gensym$_4 = a.$_iterator();
    let gensym$_5 = gensym$_4.next();
    while (!gensym$_5.done) {
      let x = gensym$_5.value!;
      res = (res + x) as String;
      gensym$_5 = gensym$_4.next();
    }
```

Union member reads, writes, and calls use typed branches that select the applicable receiver.
Each branch uses the field, accessor, or method resolved by the checker for that type. The receiver
and any operands shared by the branches are evaluated only once. All arms of a union call
must agree on the callable kind so the compiler can evaluate implicit arguments once,
after the receiver and before the visible arguments.

- Array and tuple literals retain their checked element types through code generation. Rest arguments use the same construction operations. A source spread requires a fresh copy. Only its generated copy expression needs checking, and the original call keeps its selected overload.

- `LocalClassConstructionPhase`: support for local classes and captured variables in them.
```
  function f() {
    let v = 4;

    class C {
      m(): int {
        return v;
      }
    }

    let c = new C();
  }

```
is converted to (roughly)
```
  function f() {
    let v = 4;

    class C {
      m(): int {
        return this.field#0;
      }

      constructor(v: int) {
        this.field#0 = v;
      }

      field#0: int;
    }

    let c = new C(v);
   }
```

- `InterfaceObjectLiteralLowering` creates synthetic classes for object literals of interface type:
```
interface I {
  n: int
  s: string
}

let o: I = {n: 33, s: "ouch"}
```
where `I` by this stage (after InterfacePropwertyDeclarationPhase) looks like
```
interface I {
  public abstract n(n: int)

  public abstract n(): int
  public abstract n(n: int)
  public abstract s(s: string)

  public abstract s(): string
  public abstract s(s: string)

}
```
the initialization is converted to (approximately)
```
let o: I = {n: 33, s: "ouch"} as $anonymous_class$I

class $anonymous_class$I implements I {
  private _n: int;

  set n(n: int) {
    this._n = n;
  }

  get n(): int {
    return this._n;
  }

  private _s: String;

  set s(s: String) {
    this._s = s;
  }

  get s(): String {
    return this._s;
  }

  constructor() {}
}
```

The checker selects the constructor and each field or setter for a class literal. For a generated implementation, the lowering binds the remaining properties to constructor parameters or backing fields. Code generation constructs the object once and emits the selected stores and calls directly.

String construction evaluates the operand once. Code generation reuses strings directly, converts a fixed array of boxed characters to a value array for the native constructor, and uses the ordinary string conversion for the `Any` overload.

Ordered string comparisons remain binary expressions through lowering. Code generation calls `String.compareTo` once and compares its result with zero. String equality still uses the equality instruction.

- `AnnotationCopyLowering` attaches parameter annotations for source checking.
  Emission reads explicit arguments and omitted defaults from their checked
  declarations. `DeclGenPhase` supplies the source declaration text for the
  module's binary annotation.

- Finish public syntax edits in the parse hook. Binding closes public AST writes.
  The checked hook supports typed transformations and the lowered hook supports
  inspection. A rejected edit puts the context in the error state.

