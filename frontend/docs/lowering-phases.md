## Phases in `es2panda` as of 2024.10.20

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

- `DefaultParameterLowering`: handle functions with default parameters
```
class C {
  f(x: string = "oh") {}
}
```
converts into
```
class C {
  public f() {
    this.f("oh");
  }

  public f(x: string) {}
}
```

- `AmbientLowering` creates getter and setter for each indexer method in ambient classes (14.3.1 spec point), e.g.:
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

- `ScopesInitPhase`: create `Scope` structures for all scopes; create `Variable` structures for every class name, function name and variable name in the program

- `OptionalLowering`: handle `a?.f` constructions
```
c?.f()
```
is replaced by
```
({let gensym$_1 = c;
  ((gensym$_1 == null) ? undefined : gensym$_1.f())})
```

- `StructLowering`: something to do with struct definitions, but those are not supported by the parser yet

- `ExpressionLambdaConstruction`: handle lambdas with expression bodies
```
(): int => 33
```
is replaced with
```
(): int => { return 33 }
```

- `InterfacePropertyDeclarationPhase`: handle property declarations in interfaces.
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

- `ResolveIdentifiers`: assign variables to all identifier usages.

- `CheckerPhase`: assign types to all nodes that need to have a type. Subsequent phases are started under the assumption that all
nodes have appropriate type

- `ImplicitConversionLowering` applies enum value conversions and propagates assignment targets to conditional branches before boxing.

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

- `SpreadConstructionPhase` deals with spread elements in array literals.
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

- `plugins-after-check` runs after call normalization so plugins see trailing lambdas in the argument list.

- `BuildTypedBodies` translates complete straight-line functions with local reads, initializers, calls and returns.
  A statement may discard its result. Checks on an erased result still run before the next statement.
  A typed call evaluates each supplied argument, including an explicit `undefined`, then fills any omitted
  trailing slots with `undefined`. Integer constants keep their integer value up to emission. The checked
  numeric type determines the instruction width independently of the surrounding expression.
  Virtual calls evaluate their receiver before any arguments. Calls through `super` retain the selected direct target.
  For built-in primitive wrappers, a parameterless instance operation can have a matching static implementation
  taking its receiver as the only argument. Both lowering paths use the full signature to select that implementation.
  The typed body retains the selected signature and its applied types. Other bodies still use the AST pipeline.
  While AST lowerings run, intermediate AST dumps omit bodies owned by typed IR.
  `Unbox` assigns physical slots and verifies typed operations before making the original syntax visible again.
  Emission uses the verified body. Method bridges enter this path directly with their selected virtual target.

- `BigIntLowering`: convert bigint constants in field initializer to constructor calls; convert strict equality for bigints to normal equality.

```
class C {
  public v = 1234567890n;
}

let b = (new C().v === 987654321987654321n);
```
is converted to
```
class C {
  public v = new BigInt("1234567890");
}

let b = (new C().v == 987654321987654321n);
```

- `OpAssignmentLowering`: convert compound assignments to simple ones
```
f()[h()]++
```
gets converted to
```
 ({const gensym$_1 = f() as int[];
   const gensym$_2 = h() as int;
   const gensym$_3 = gensym$_1[gensym$_2] as int;
   gensym$_1[gensym$_2] = (gensym$_3 + 1) as int
   gensym$_3})
```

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

- `BoxingForLocals`: box local variables that are both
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

- `LambdaObjectConversion`: convert lambdas into classes that implement functional interfaces.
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

- `MapLiteralLowering`: lower map literals to construction and ordered calls to `Map.set`
```
    let x : Map<number, string> = {
        1:"hello",
        2:"hello2",
    };
```
converts to
```
	let x: Map<number, string> = ({let gensym$_2 = new Map<Double, String>();
      gensym$_2.set(1, "hello")
      gensym$_2.set(2, "hello2")
      gensym$_2});
```

- `ObjectIndexLowering`: convert object index access into getter and setter calls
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

- `ObjectIteratorLowering`: replace `for of` construction involving iterators into explicit iterator calls.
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

- `UnionLowering` does two things:
  1. processes field access to union
  1. cast to primitive type

Union member reads, writes, and calls are lowered to branches that select the applicable receiver type.
Each branch uses the field, accessor, or method resolved by the checker for that type. The receiver
and any operands shared by the branches are evaluated only once.

Union cast to primitive will be updated soon and will look like this:
```
function foo(x: string|int) {
  console.log(x as int)
}
```
will be transformed to:
```
function foo(x: string|int) {
  console.log((x as Numeric).intValue())
}
```
It will return the value of `x` by virtual call if `x` is an instance of `Numeric` type and will throw RTE in the other cases.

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

- `AnnotationCopyLowering` and `AnnotationCopyPostLowering` handle copying of annotation properties. These phases ensure that annotation properties are properly copied and processed during the lowering phase. The phases work together to:
  1. Copy annotation properties from annotation declarations to their usages
  2. Process and validate annotation properties
  3. Ensure proper handling of annotation metadata in the generated code

- `plugins-after-lowering` permits inspection only. Complete all AST edits by the checked hook.
  Mutating the tree or requesting a recheck at this stage puts the context in the error state.

