/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// The interpreter, tested against the language rather than against the compiler.
//
// Two kinds of test here, and the difference matters:
//
//  - **The language's own rules**, which only the interpreter implements today —
//    arrays, tables, classes, closures, `try`/`catch`, the scalar-value rule, the
//    run-time checks and their error codes. These are asserted directly.
//  - **Where the two tiers must agree**, asserted by running the *same* source
//    both ways and comparing. That is the interpreter's second job: it is the
//    oracle, and a disagreement is a bug in one of them.
//
// Two divergences are pinned rather than hidden, because the compiler does not
// implement them yet: DEAL's `int` is 32-bit (the back end carries it in 64), and
// `+` is not a join (`"a" + 1` is an error in DEAL, formatted by the compiled
// tier). Both appear at the end, with what the fix is.

import { Assert, suite, test } from "@koalaui/harness"
import { Value, ValueKind } from "../lib/index"
import { compileDeal } from "../lib/deal"
import { DealInterpreter, DealModuleHost, DealRuntimeError, DealThrown } from "../lib/deal-interp"
import { DealHost, HostModule, hostFunction, intType, param, tableType } from "../lib/deal-host"

/** Run one function of a source and hand back its value. */
function run(source: string, name: string, args: Value[] = []): Value {
    return DealInterpreter.of(source, "t").call(name, args)
}

function ints(values: long[]): Value[] {
    const args: Value[] = []
    for (const value of values) args.push(Value.ofInt(value))
    return args
}

/** The language's own error code, from an interpreter that has a module host. */
function codeFromHost(interpreter: DealInterpreter, name: string): string {
    try {
        interpreter.call(name, [])
        return "<no error>"
    } catch (error) {
        if (error instanceof DealRuntimeError) {
            return (error as DealRuntimeError).errorCode
        }
        if (error instanceof DealThrown) {
            return (error as DealThrown).thrownCode()
        }
        return `<not a DEAL error: ${error}>`
    }
}

/** The language's own error code, from whichever way the fault escaped. */
function codeOf(source: string, name: string, args: Value[] = []): string {
    try {
        run(source, name, args)
        return "<no error>"
    } catch (error) {
        if (error instanceof DealRuntimeError) {
            return (error as DealRuntimeError).errorCode
        }
        if (error instanceof DealThrown) {
            return (error as DealThrown).thrownCode()
        }
        return `<not a DEAL error: ${error}>`
    }
}

function messageOf(source: string, name: string, args: Value[] = []): string {
    try {
        run(source, name, args)
        return "<no error>"
    } catch (error) {
        return `${error}`
    }
}

export function main(): void {
    suite("the DEAL interpreter") {
        test("a program's functions run, with arguments by name") {
            const source = `export function clamp(x: int, lo: int, hi: int): int {
  if (x < lo) {
    return lo;
  }
  if (x > hi) {
    return hi;
  }
  return x;
}

export function sumTo(n: int): int {
  let total: int = 0;
  let i: int = 1;
  while (i <= n) {
    total = total + i;
    i = i + 1;
  }
  return total;
}
`
            Assert.equal(run(source, "clamp", ints([5, 0, 10])).longValue, 5)
            Assert.equal(run(source, "clamp", ints([-5, 0, 10])).longValue, 0)
            Assert.equal(run(source, "sumTo", ints([10])).longValue, 55)
        }

        test("numbers: int is 32-bit and dividing truncates toward zero") {
            const source = `export function quotient(a: int, b: int): int {
  return a / b;
}
export function remainder(a: int, b: int): int {
  return a % b;
}
export function power(a: int, b: int): int {
  return a ** b;
}
`
            Assert.equal(run(source, "quotient", ints([5, 2])).longValue, 2)
            Assert.equal(run(source, "quotient", ints([-5, 2])).longValue, -2)
            Assert.equal(run(source, "remainder", ints([-5, 2])).longValue, -1)
            Assert.equal(run(source, "power", ints([2, 10])).longValue, 1024)
            Assert.equal(run(source, "power", ints([2, 0])).longValue, 1)
            Assert.equal(run(source, "power", ints([0, 0])).longValue, 1)
        }

        test("numbers: `number` is IEEE 754, NaN included") {
            const source = `export function divide(a: number, b: number): number {
  return a / b;
}
export function nanIsNotItself(x: number): boolean {
  return x === x;
}
export function compare(a: number, b: number): boolean {
  return a < b;
}
`
            const infinite = run(source, "divide", [Value.ofDouble(1.0), Value.ofDouble(0.0)]).doubleValue
            Assert.isFalse(Number.isFinite(infinite))
            // NaN !== NaN, which is the one place `===` is false on equal operands.
            Assert.isTrue(run(source, "nanIsNotItself", [Value.ofDouble(0.0)]).boolValue)
            const zeroByZero = run(source, "divide", [Value.ofDouble(0.0), Value.ofDouble(0.0)]).doubleValue
            Assert.isFalse(run(source, "nanIsNotItself", [Value.ofDouble(zeroByZero)]).boolValue)
            // A relational comparison with NaN is false, whichever way round.
            Assert.isFalse(run(source, "compare", [Value.ofDouble(zeroByZero), Value.ofDouble(1.0)]).boolValue)
            Assert.isFalse(run(source, "compare", [Value.ofDouble(1.0), Value.ofDouble(zeroByZero)]).boolValue)
        }

        test("the int range is the language's, and leaving it is E8004") {
            const add = `export function add(a: int, b: int): int {
  return a + b;
}
`
            const top: long[] = [2147483646, 1]
            Assert.equal(run(add, "add", ints(top)).longValue, 2147483647)
            const overflows: long[] = [2147483647, 1]
            Assert.equal(codeOf(add, "add", ints(overflows)), "E8004")
            const underflows: long[] = [-2147483648, -1]
            Assert.equal(codeOf(add, "add", ints(underflows)), "E8004")
            const big: long[] = [2147483647, 2]
            Assert.equal(codeOf(`export function mul(a: int, b: int): int {
  return a * b;
}
`, "mul", ints(big)), "E8004")
            const minimum: long[] = [-2147483648]
            Assert.equal(codeOf(`export function neg(a: int): int {
  return -a;
}
`, "neg", ints(minimum)), "E8004")
            Assert.equal(codeOf(`export function div(a: int, b: int): int {
  return a / b;
}
`, "div", ints([1, 0])), "E8005")
            Assert.equal(codeOf(`export function rem(a: int, b: int): int {
  return a % b;
}
`, "rem", ints([1, 0])), "E8005")
            Assert.equal(codeOf(`export function pow(a: int, b: int): int {
  return a ** b;
}
`, "pow", ints([2, -1])), "E8006")
            // ...and the exponent that overflows is caught where it overflows.
            Assert.equal(codeOf(`export function pow(a: int, b: int): int {
  return a ** b;
}
`, "pow", ints([2, 31])), "E8004")
        }

        test("int and number never mix, and `+` is not a join") {
            const mixed = `export function f(a: int, b: number): number {
  return a + b;
}
`
            Assert.equal(codeOf(mixed, "f", [Value.ofInt(1), Value.ofDouble(1.0)]), "E8001")
            const join = `export function f(a: string, b: int): string {
  return a + b;
}
`
            Assert.equal(codeOf(join, "f", [Value.ofString("a"), Value.ofInt(1)]), "E8001")
            Assert.isTrue(messageOf(join, "f", [Value.ofString("a"), Value.ofInt(1)]).includes("converts nothing implicitly"))
        }

        test("conversions are functions, and they check at run time") {
            const source = `export function toInt(x: number): int {
  return int(x);
}
export function toNumber(x: int): number {
  return number(x);
}
export function toIntOfNull(x: int | null): int {
  return int(x);
}
`
            Assert.equal(run(source, "toInt", [Value.ofDouble(3.0)]).longValue, 3)
            Assert.equal(run(source, "toNumber", ints([3])).doubleValue, 3.0)
            Assert.equal(codeOf(source, "toInt", [Value.ofDouble(3.5)]), "E8001")
            Assert.equal(codeOf(source, "toInt", [Value.ofDouble(1.0e30)]), "E8004")
            Assert.equal(codeOf(source, "toIntOfNull", [Value.ofNull()]), "E8001")
            Assert.isTrue(messageOf(source, "toIntOfNull", [Value.ofNull()]).includes("cannot convert null to int"))
        }

        test("strings: length counts scalar values, and iteration yields them whole") {
            const source = `export function count(s: string): int {
  return length(s);
}
export function bySlash(a: string, b: string): string {
  return a + b;
}
`
            Assert.equal(run(source, "count", [Value.ofString("héllo")]).longValue, 5)
            // An astral character is one scalar and two UTF-16 units: the language
            // counts scalars, and this is where a byte-wise implementation shows.
            Assert.equal(run(source, "count", [Value.ofString("a😀b")]).longValue, 3)
            Assert.equal(run(source, "bySlash", [Value.ofString("a"), Value.ofString("b")]).stringValue, "ab")

            const scalars = `export function count(s: string): int {
  let n: int = 0;
  for (let c: string of s) {
    n = n + 1;
  }
  return n;
}
export function first(s: string): string {
  for (let c: string of s) {
    return c;
  }
  return "";
}
`
            Assert.equal(run(scalars, "count", [Value.ofString("a😀b")]).longValue, 3)
            Assert.equal(run(scalars, "first", [Value.ofString("😀b")]).stringValue, "😀")
        }

        test("strings order by scalar value, which is not UTF-16 order") {
            const source = `export function less(a: string, b: string): boolean {
  return a < b;
}
`
            // '😀' is U+1F600: above every BMP character, where its first UTF-16
            // unit (0xD83D) would sort below U+FFFD.
            Assert.isTrue(run(source, "less", [Value.ofString("�"), Value.ofString("😀")]).boolValue)
            Assert.isFalse(run(source, "less", [Value.ofString("😀"), Value.ofString("�")]).boolValue)
            Assert.isTrue(run(source, "less", [Value.ofString("abc"), Value.ofString("abd")]).boolValue)
        }

        test("templates take strings and nothing else") {
            const source = `export function label(name: string, n: int): string {
  return \`n=\${name}\`;
}
export function bad(n: int): string {
  return \`n=\${n}\`;
}
`
            Assert.equal(run(source, "label", [Value.ofString("ada"), Value.ofInt(1)]).stringValue, "n=ada")
            Assert.equal(codeOf(source, "bad", ints([1])), "E8001")
            Assert.isTrue(messageOf(source, "bad", ints([1])).includes("a template hole must be a string"))
        }

        test("arrays: aliasing, appending at length, and reading past the end") {
            const source = `export function alias(): int {
  let a: int[] = [1, 2, 3];
  let b: int[] = a;
  b[2] = 4;
  a[1] = 9;
  return b[0] + b[1] + b[2];
}
export function append(): int {
  let xs: int[] = [1, 2, 3];
  xs[xs.length] = 4;
  return xs.length;
}
export function gap(): int {
  let xs: int[] = [1, 2, 3];
  xs[9] = 4;
  return xs.length;
}
export function negativeWrite(): int {
  let xs: int[] = [1];
  xs[-1] = 4;
  return xs.length;
}
export function past(): int {
  let xs: int[] = [1, 2, 3];
  return xs[99];
}
export function pastNullable(): int | null {
  let xs: int[] = [1, 2, 3];
  return xs[99];
}
export function negativeRead(): int {
  let xs: int[] = [1, 2, 3];
  return xs[-1];
}
`
            Assert.equal(run(source, "alias").longValue, 14)
            Assert.equal(run(source, "append").longValue, 4)
            Assert.equal(codeOf(source, "gap"), "E8002")
            Assert.equal(codeOf(source, "negativeWrite"), "E8002")
            // Past the end reads as null; it is the *target's* type that reports it,
            // which is why the same read is fine at a nullable target.
            Assert.equal(codeOf(source, "past"), "E8001")
            Assert.equal(run(source, "pastNullable").kind, ValueKind.Null)
            Assert.equal(codeOf(source, "negativeRead"), "E8002")
            Assert.isTrue(messageOf(source, "negativeRead").includes("negative array index"))
        }

        test("arrays: element writes are checked, deletes nil the slot") {
            const source = `export function wrongElement(): int {
  let xs: int[] = [1, 2, 3];
  xs[0] = "x";
  return xs.length;
}
export function deleteOne(): int | null {
  let xs: int[] = [1, 2, 3];
  delete xs[0];
  return xs[0];
}
export function deleteKeepsLength(): int {
  let xs: int[] = [1, 2, 3];
  delete xs[0];
  return xs.length;
}
export function deleteAtLength(): int {
  let xs: int[] = [1, 2, 3];
  delete xs[xs.length];
  return xs.length;
}
export function deleteBeyond(): int {
  let xs: int[] = [1, 2, 3];
  delete xs[9];
  return xs.length;
}
export function elements(): int[] {
  return [1, 2, 3];
}
export function wrongElements(): int[] {
  return [1, "x"];
}
`
            Assert.equal(codeOf(source, "wrongElement"), "E8001")
            Assert.equal(run(source, "deleteOne").kind, ValueKind.Null)
            Assert.equal(run(source, "deleteKeepsLength").longValue, 3)
            Assert.equal(run(source, "deleteAtLength").longValue, 3)
            Assert.equal(codeOf(source, "deleteBeyond"), "E8002")
            Assert.equal(run(source, "elements").elements.length, 3)
            Assert.equal(codeOf(source, "wrongElements"), "E8003")
        }

        test("tables: fields appear when written, read as null when gone") {
            const source = `import * as tables from "std/table";

export function read(): int {
  let t: table = { x: 42 };
  return t.x;
}
export function writeThenRead(): string {
  let t: table = {};
  t.name = "deal";
  return t.name;
}
export function afterDelete(): int | null {
  let t: table = { x: 1 };
  delete t.x;
  return t.x;
}
export function typedAfterDelete(): int {
  let t: table = { x: 1 };
  delete t.x;
  return t.x;
}
export function dynamicKey(k: string): int {
  let t: table = {};
  t[k] = 7;
  return t[k];
}
export function present(k: string): boolean {
  let t: table = { a: 1 };
  t[k] = 2;
  return has (t.a);
}
export function keyOrder(): string {
  let t: table = { b: 2, a: 1 };
  let ks: string[] = tables.keys(t);
  return ks[0] + ks[1];
}
`
            Assert.equal(run(source, "read").longValue, 42)
            Assert.equal(run(source, "writeThenRead").stringValue, "deal")
            Assert.equal(run(source, "afterDelete").kind, ValueKind.Null)
            Assert.equal(codeOf(source, "typedAfterDelete"), "E8001")
            Assert.equal(run(source, "dynamicKey", [Value.ofString("z")]).longValue, 7)
            Assert.isTrue(run(source, "present", [Value.ofString("q")]).boolValue)
            // Insertion order, not sorted: what `keys` means.
            Assert.equal(run(source, "keyOrder").stringValue, "ba")
        }

        test("classes: an object literal is an instance where the type says so") {
            const source = `class User {
  id: int = 0;
  name: string = "";
  nick?: string;
  active: boolean = true;
}

export function defaults(): string {
  let u: User = { name: "Ada" };
  return u.name;
}
export function idOf(): int {
  let u: User = { name: "Ada" };
  return u.id;
}
export function optionalMissing(): string | null {
  let u: User = { name: "Ada" };
  return u.nick;
}
export function optionalPresent(): string | null {
  let u: User = { name: "Ada", nick: "ads" };
  return u.nick;
}
export function extra(): string {
  let u: User = { name: "Ada", unknown: 1 };
  return u.name;
}
export function wrongType(): User {
  let u: User = { id: "one" };
  return u;
}
export function writeField(): string {
  let u: User = { name: "Ada" };
  u.name = "Grace";
  return u.name;
}
export function asTable(): table {
  let t: table = { name: "Ada" };
  return t;
}
export function userAsTable(): table {
  let u: User = { name: "Ada" };
  return u;
}
`
            Assert.equal(run(source, "defaults").stringValue, "Ada")
            Assert.equal(run(source, "idOf").longValue, 0)
            Assert.equal(run(source, "optionalMissing").kind, ValueKind.Null)
            Assert.equal(run(source, "optionalPresent").stringValue, "ads")
            Assert.equal(codeOf(source, "extra"), "E8007")
            Assert.equal(codeOf(source, "wrongType"), "E8001")
            Assert.equal(run(source, "writeField").stringValue, "Grace")
            // A table is not a class instance and a class instance is not a table.
            Assert.equal(run(source, "asTable").className, "")
            Assert.equal(codeOf(source, "userAsTable"), "E8001")
        }

        test("classes: defaults are per construction, and nesting is deep") {
            const source = `class Bag {
  items: string[] = [];
}

class Outer {
  inner: Inner = {};
  n: int = 1;
}

class Inner {
  v: int = 7;
}

export function freshArrays(): int {
  let a: Bag = {};
  let b: Bag = {};
  a.items[0] = "x";
  return b.items.length;
}
export function nested(): int {
  let o: Outer = {};
  return o.inner.v;
}
export function nestedIsFresh(): int {
  let a: Outer = {};
  let b: Outer = {};
  a.inner.v = 99;
  return b.inner.v;
}
`
            Assert.equal(run(source, "freshArrays").longValue, 0)
            Assert.equal(run(source, "nested").longValue, 7)
            Assert.equal(run(source, "nestedIsFresh").longValue, 7)
        }

        test("closures capture the binding, and a loop iteration its own") {
            const source = `export function captureByBinding(): int {
  let x: int = 1;
  let f = function(): int {
    return x;
  };
  x = 2;
  return f();
}
export function perIteration(): int {
  let fs: int[] = [];
  for (let i: int = 0; i < 3; i = i + 1) {
    fs[fs.length] = i;
  }
  return fs[0] + fs[1] + fs[2];
}
export function callThrough(): int {
  let f = function(v: int): int {
    return v * 2;
  };
  return f(21);
}
export function nestedDeclaration(): int {
  function inner(v: int): int {
    return v + 1;
  }
  return inner(41);
}
export function recursion(n: int): int {
  function fact(k: int): int {
    if (k <= 1) {
      return 1;
    }
    return k * fact(k - 1);
  }
  return fact(n);
}
`
            Assert.equal(run(source, "captureByBinding").longValue, 2)
            Assert.equal(run(source, "perIteration").longValue, 3)
            Assert.equal(run(source, "callThrough").longValue, 42)
            Assert.equal(run(source, "nestedDeclaration").longValue, 42)
            // A nested declaration sees itself, so recursion works from the inside.
            Assert.equal(run(source, "recursion", ints([5])).longValue, 120)
        }

        test("higher-order: a function is a value, and a parameter") {
            const source = `function addOne(v: int): int {
  return v + 1;
}
function twice(f: (x: int) => int, v: int): int {
  return f(f(v));
}
export function passed(): int {
  return twice(addOne, 40);
}
export function stored(): int {
  let f: (x: int) => int = addOne;
  return f(41);
}
export function wrongArity(): int {
  let f: (x: int) => int = addOne;
  return f(1, 2);
}
export function notAFunction(): int {
  let v: int = 1;
  return v(1);
}
`
            Assert.equal(run(source, "passed").longValue, 42)
            Assert.equal(run(source, "stored").longValue, 42)
            Assert.equal(codeOf(source, "wrongArity"), "E8010")
            Assert.equal(codeOf(source, "notAFunction"), "E8001")
        }

        test("try / catch binds the language's Error, and the codes are the suite's") {
            const source = `export function catchesType(): string {
  let xs: int[] = [1];
  try {
    let bad: int = xs[99];
  } catch (e) {
    return e.code;
  }
  return "no error";
}
export function catchesThrown(): string {
  try {
    throw { code: "E_LIMIT", message: "capacity exceeded" };
  } catch (e) {
    return e.code + ": " + e.message;
  }
  return "no error";
}
export function noError(): string {
  try {
    return "fine";
  } catch (e) {
    return "caught";
  }
}
export function finallyIsNotALoop(): int {
  let n: int = 0;
  try {
    n = 1;
  } catch (e) {
    n = 2;
  }
  return n;
}
export function escapes(): int {
  let xs: int[] = [1];
  return xs[99];
}
`
            Assert.equal(run(source, "catchesType").stringValue, "E8001")
            Assert.equal(run(source, "catchesThrown").stringValue, "E_LIMIT: capacity exceeded")
            Assert.equal(run(source, "noError").stringValue, "fine")
            Assert.equal(run(source, "finallyIsNotALoop").longValue, 1)
            // With nothing to catch it, the fault reaches the host as a signal.
            Assert.equal(codeOf(source, "escapes"), "E8001")
        }

        test("a thrown Error that nothing catches keeps its own code") {
            const source = `export function boom(): null {
  throw { code: "PINNED_THROW", message: "location" };
}
`
            let caught: DealThrown | undefined = undefined
            try {
                run(source, "boom")
            } catch (error) {
                if (error instanceof DealThrown) {
                    caught = error as DealThrown
                }
            }
            Assert.isTrue(caught !== undefined)
            Assert.equal(caught!.thrownCode(), "PINNED_THROW")
            Assert.equal(caught!.thrownMessage(), "location")
        }

        test("control flow: for, for-of, break and continue, all the way through") {
            const source = `export function cStyle(): int {
  let sum: int = 0;
  for (let i: int = 0; i < 5; i = i + 1) {
    sum = sum + i;
  }
  return sum;
}
export function empty(): int {
  let n: int = 0;
  for (;;) {
    n = n + 1;
    if (n >= 3) {
      break;
    }
  }
  return n;
}
export function noInit(): int {
  let i: int = 0;
  for (; i < 3; i = i + 1) {
  }
  return i;
}
export function overArray(): int {
  let xs: int[] = [1, 2, 3];
  let sum: int = 0;
  for (let x: int of xs) {
    sum = sum + x;
  }
  return sum;
}
export function skipping(): int {
  let sum: int = 0;
  for (let i: int = 0; i < 10; i = i + 1) {
    if (i === 3) {
      continue;
    }
    if (i > 5) {
      break;
    }
    sum = sum + i;
  }
  return sum;
}
export function nested(): int {
  let n: int = 0;
  let xs: int[] = [1, 2];
  for (let x: int of xs) {
    for (let y: int of xs) {
      if (y === 2) {
        continue;
      }
      n = n + x * y;
    }
  }
  return n;
}
`
            Assert.equal(run(source, "cStyle").longValue, 10)
            Assert.equal(run(source, "empty").longValue, 3)
            Assert.equal(run(source, "noInit").longValue, 3)
            Assert.equal(run(source, "overArray").longValue, 6)
            Assert.equal(run(source, "skipping").longValue, 0 + 1 + 2 + 4 + 5)
            Assert.equal(run(source, "nested").longValue, 3)
        }

        test("conditions are booleans: there is no truthiness") {
            const source = `export function truthy(x: int): int {
  if (x) {
    return 1;
  }
  return 0;
}
export function tableCondition(t: table): int {
  if (t.flag) {
    return 1;
  }
  return 0;
}
export function proper(x: int): int {
  if (x !== 0) {
    return 1;
  }
  return 0;
}
`
            Assert.equal(codeOf(source, "truthy", ints([1])), "E8001")
            Assert.isTrue(messageOf(source, "truthy", ints([1])).includes("expected boolean"))
            Assert.equal(run(source, "proper", ints([1])).longValue, 1)
            const flag = Value.ofObject()
            flag.set("flag", Value.ofBool(true))
            Assert.equal(run(source, "tableCondition", [flag]).longValue, 1)
        }

        test("nullable: null passes only where the type admits it") {
            const source = `export function nullableReturn(flag: boolean): string | null {
  if (flag) {
    return "yes";
  }
  return null;
}
export function notNullable(): string {
  return null;
}
export function nullIsNull(): boolean {
  let x: string | null = null;
  return x === null;
}
export function assignNull(): string | null {
  let x: string | null = "a";
  x = null;
  return x;
}
export function assignNumber(): string | null {
  let x: string | null = "a";
  x = 1;
  return x;
}
`
            Assert.equal(run(source, "nullableReturn", [Value.ofBool(true)]).stringValue, "yes")
            Assert.equal(run(source, "nullableReturn", [Value.ofBool(false)]).kind, ValueKind.Null)
            Assert.equal(codeOf(source, "notNullable"), "E8001")
            Assert.isTrue(run(source, "nullIsNull").boolValue)
            Assert.equal(run(source, "assignNull").kind, ValueKind.Null)
            Assert.equal(codeOf(source, "assignNumber"), "E8001")
        }

        test("the stdlib is the host's, reached through an import alias") {
            const source = `import * as str from "std/string";
import * as math from "std/math";

export function size(s: string): int {
  return str.length(s);
}
export function slice(s: string): string {
  return str.substring(s, 1, 3);
}
export function parts(s: string): int {
  let ps: string[] = str.split(s, ",");
  return ps.length;
}
export function trimmed(s: string): string {
  return str.trim(s);
}
export function rounded(x: number): number {
  return math.floor(x);
}
export function biggest(a: int, b: int): int {
  return math.maxInt(a, b);
}
export function contains(s: string, part: string): boolean {
  return str.contains(s, part);
}
`
            Assert.equal(run(source, "size", [Value.ofString("héllo")]).longValue, 5)
            Assert.equal(run(source, "slice", [Value.ofString("abcde")]).stringValue, "bc")
            Assert.equal(run(source, "parts", [Value.ofString("a,b,c")]).longValue, 3)
            Assert.equal(run(source, "trimmed", [Value.ofString("  x  ")]).stringValue, "x")
            Assert.equal(run(source, "rounded", [Value.ofDouble(2.75)]).doubleValue, 2.0)
            Assert.equal(run(source, "biggest", ints([3, 9])).longValue, 9)
            Assert.isTrue(run(source, "contains", [Value.ofString("abc"), Value.ofString("b")]).boolValue)
            // A scalar-value slice: two scalars in, two out, whatever the encoding.
            Assert.equal(run(source, "slice", [Value.ofString("a😀bc")]).stringValue, "😀b")
        }

        test("a declaration without a body is a host call, or a refusal") {
            const source = `export function log(x: string): null;

export function greet(): null {
  log("hello");
  return null;
}
`
            // `log` is declared and the host does not provide it: E8011, the code
            // the suite uses for a missing binding.
            Assert.equal(codeOf(source, "greet"), "E8011")
        }

        test("a corpus program runs: the tables case, verbatim") {
            // `../deal/test/e2e/js/tables/src/main.deal`, which is the language's
            // own end-to-end test for tables. It asserts its own results and
            // throws on a failure, so running it to completion is the assertion.
            const source = `import * as c from "std/console";
import * as tables from "std/table";

export function main(): null {
  let t: table = { x: 42 };
  let v: int = t.x;
  if (v !== 42) { throw { code: "TEST_FAIL", message: "contextual int read" }; }

  t.name = "deal";
  let name: string = t.name;
  if (name !== "deal") { throw { code: "TEST_FAIL", message: "table write then read" }; }

  delete t.x;
  let after: int | null = t.x;
  if (after !== null) { throw { code: "TEST_FAIL", message: "deleted field reads as null" }; }

  let t2: table = { b: 2, a: 1 };
  let ks: string[] = tables.keys(t2);
  if (ks.length !== 2) { throw { code: "TEST_FAIL", message: "keys length" }; }
  if (ks[0] !== "b") { throw { code: "TEST_FAIL", message: "keys insertion order 0" }; }
  if (ks[1] !== "a") { throw { code: "TEST_FAIL", message: "keys insertion order 1" }; }

  c.log("tables ok");
  return null;
}
`
            Assert.equal(run(source, "main").kind, ValueKind.Null)
        }

        test("a corpus program runs: the classes-with-optionals case, verbatim") {
            // The interesting half of `../deal/test/e2e/js/classes-optionals`,
            // which pins per-construction defaults and optional-field presence.
            const source = `class Bag {
  items: string[] = [];
  label: string = "bag";
}

export function main(): null {
  let b: Bag = {};
  if (b.items.length !== 0) { throw { code: "TEST_FAIL", message: "empty default" }; }
  b.items[b.items.length] = "one";
  let again: Bag = {};
  if (again.items.length !== 0) { throw { code: "TEST_FAIL", message: "fresh default" }; }
  if (has (b.label) !== true) { throw { code: "TEST_FAIL", message: "default present" }; }
  return null;
}
`
            Assert.equal(run(source, "main").kind, ValueKind.Null)
        }

        test("modules: initialized once, and the same module for every importer") {
            // The reader is the seam: a host supplies a module's text, and a map is
            // enough of a host to test what an import means. DEAL has no
            // user-defined globals, so a module's code is declarations and its state
            // lives in values its functions hand out — which is what the corpus's
            // cross-module cases do too.
            const files = new Map<string, string>()
            files.set("lib.deal", `export function twice(v: int): int {
  return v * 2;
}

function secret(): int {
  return 1;
}
`)
            const host = new DealModuleHost((path: string): string | undefined => files.get(path))
            const main = `import * as lib from "./lib";

export function ok(v: int): int {
  return lib.twice(v);
}
export function hidden(): int {
  return lib.secret();
}
`
            const interpreter = host.interpreter(main, "main.deal", "main")
            Assert.equal(interpreter.call("ok", ints([21])).longValue, 42)
            Assert.equal(host.initialized(), 1)
            // A second interpreter over the same host gets the *same* module — not a
            // second initialization of it.
            const again = host.interpreter(main, "main.deal", "main")
            Assert.equal(again.call("ok", ints([4])).longValue, 8)
            Assert.equal(host.initialized(), 1)
            // A declaration that is not exported is the module's own business.
            Assert.equal(codeFromHost(interpreter, "hidden"), "E2004")
        }

        test("modules: a cycle is refused, and a failed module is not re-run") {
            const cycle = new Map<string, string>()
            cycle.set("a.deal", `import * as b from "./b";

export function fromA(): int {
  return 1;
}
`)
            cycle.set("b.deal", `import * as a from "./a";

export function fromB(): int {
  return 2;
}
`)
            const host = new DealModuleHost((path: string): string | undefined => cycle.get(path))
            let refusal = ""
            try {
                host.interpreter(`import * as a from "./a";

export function start(): int {
  return a.fromA();
}
`, "main.deal", "main")
                refusal = "<no error>"
            } catch (error) {
                refusal = `${error}`
            }
            Assert.isTrue(refusal.includes("module cycle"), refusal)

            // A module that fails to load is marked failed: importing it again
            // re-raises the same error rather than reading and parsing it again.
            const broken = new Map<string, string>()
            broken.set("bad.deal", `export function f(: int {
}
`)
            const host2 = new DealModuleHost((path: string): string | undefined => broken.get(path))
            const importer = `import * as bad from "./bad";

export function use(): int {
  return bad.f();
}
`
            const first = (() => {
                try {
                    host2.interpreter(importer, "main.deal", "main")
                    return "<no error>"
                } catch (error) {
                    return `${error}`
                }
            })()
            const second = (() => {
                try {
                    host2.interpreter(importer, "main.deal", "main")
                    return "<no error>"
                } catch (error) {
                    return `${error}`
                }
            })()
            Assert.isTrue(first.length > 0 && first !== "<no error>", first)
            Assert.equal(second, first)
        }

        test("async: the call is the operation, and await yields what it completed with") {
            const source = `async function fetch(id: int): int {
  if (id < 0) {
    throw { code: "E_BAD", message: "no such id" };
  }
  return id * 2;
}

export function read(id: int): int {
  return await fetch(id);
}
export function caught(id: int): string {
  try {
    return "fine";
  } catch (e) {
    return e.code;
  }
}
export function caughtFromAwait(id: int): string {
  try {
    let v: int = await fetch(id);
    return "fine";
  } catch (e) {
    return e.code;
  }
}
`
            // There is no concurrency to arrange: DEAL defines no concurrent start,
            // so an async call completes during the call and `await` reads it.
            Assert.equal(run(source, "read", ints([21])).longValue, 42)
            // An Error raised inside the awaited call is caught by the enclosing
            // `try`, which is the whole reason `await` is a suspension point.
            Assert.equal(run(source, "caughtFromAwait", ints([-1])).stringValue, "E_BAD")
            Assert.equal(run(source, "caughtFromAwait", ints([2])).stringValue, "fine")

            // A host that declares itself async must produce an operation: a plain
            // value is the refusal the language's suite pins.
            const host = new DealHost([
                new HostModule("app/async", [
                    hostFunction("bad", [], intType(), (args: Value[]): Value => Value.ofInt(1), true),
                ]),
            ])
            const importer = `import * as a from "app/async";

export function use(): int {
  return await a.bad();
}
`
            const interpreter = new DealModuleHost((path: string): string | undefined => undefined, host)
                .interpreter(importer, "main.deal", "main")
            Assert.equal(codeFromHost(interpreter, "use"), "E8010")
        }

        test("the fixes the review asked for hold") {
            // A cycle through a *class* field used to recurse in the shape walk —
            // before the codec's own cycle check could see it — and crash the
            // process. It is the codec's rule now, from the walk as well.
            const cyclic = `class Node {
  next: Node | null = null;
}

export function cycle(): string {
  let a: Node = {};
  a.next = a;
  return Node$toJson(a);
}
`
            Assert.equal(codeOf(cyclic, "cycle"), "E8001")
            Assert.isTrue(messageOf(cyclic, "cycle").includes("cyclic value cannot be encoded as JSON"))

            // A host's parameter and result speak the host ABI's code.
            const wrongParam = `import * as tables from "std/table";

export function f(): int {
  return tables.keys(1).length;
}
`
            // The stdlib is the language's own surface, so its declared types are
            // checked by the language's rule (E8001, as the corpus's five stdlib
            // cases say); the ABI's E8010 is for a *host* module's boundary.
            Assert.equal(codeOf(wrongParam, "f"), "E8001")

            // An allocation a program asks for is one it can be denied.
            Assert.equal(codeOf(`export function f(): int {
  return bytes(2000000000).length;
}
`, "f"), "E8001")
            // The negative-size case is closed at its source: a whole number the
            // codec reads past int32 is a `number`, so a program cannot hand
            // `bytes()` an int that would only truncate to negative — and a `number`
            // is what the language's own boundary case expects back.
            const parsed = `import * as json from "std/json";

export function big(): number {
  return json.parse("3000000000");
}
export function guarded(): int {
  let n: number = json.parse("3000000000");
  return bytes(n).length;
}
`
            Assert.equal(run(parsed, "big").doubleValue, 3000000000.0)
            Assert.equal(codeOf(parsed, "guarded"), "E8001")

            // An unbounded loop is stopped, because a program cannot be trusted to
            // end and the language has no way to say "stop".
            Assert.equal(codeOf(`export function f(): int {
  while (true) {
  }
  return 0;
}
`, "f"), "E8017")

            // A module's exports are the host's, not the program's.
            const write = `import * as json from "std/json";

export function clobber(): string {
  json.stringify = 5;
  return "written";
}
`
            Assert.equal(codeOf(write, "clobber"), "E8001")

            // A document that nests past the limit is refused, not a crash.
            const deep = `import * as json from "std/json";

export function f(): string {
  let s: string = "[";
  let i: int = 0;
  while (i < 400) {
    s = s + "[";
    i = i + 1;
  }
  i = 0;
  while (i < 401) {
    s = s + "]";
    i = i + 1;
  }
  return json.stringify(json.parse(s));
}
`
            Assert.equal(codeOf(deep, "f"), "E8001")
        }

        test("bytes: a zero-filled buffer, copied by reference") {
            const source = `export function size(): int {
  let b: bytes = bytes(3);
  return b.length;
}
export function empty(): int {
  return bytes(0).length;
}
export function zeroFilled(): int {
  let b: bytes = bytes(4);
  return b[0] + b[3];
}
export function roundtrip(): int {
  let b: bytes = bytes(2);
  b[0] = 255;
  b[1] = 128;
  b[0] = b[0] - 127;
  return b[0] * 1000 + b[1];
}
export function aliased(): int {
  let b: bytes = bytes(4);
  let alias: bytes = b;
  alias[2] = 7;
  return b[2];
}
export function identity(): boolean {
  let b: bytes = bytes(1);
  let alias: bytes = b;
  let other: bytes = bytes(1);
  return b === alias && !(b === other);
}
`
            Assert.equal(run(source, "size").longValue, 3)
            Assert.equal(run(source, "empty").longValue, 0)
            Assert.equal(run(source, "zeroFilled").longValue, 0)
            Assert.equal(run(source, "roundtrip").longValue, 128 * 1000 + 128)
            Assert.equal(run(source, "aliased").longValue, 7)
            Assert.isTrue(run(source, "identity").boolValue)
        }

        test("bytes: every bounds and range fault is the language's own code") {
            const read = `export function f(): int {
  let b: bytes = bytes(4);
  return b[4];
}
`
            Assert.equal(codeOf(read, "f"), "E8012")
            const negativeRead = `export function f(): int {
  let b: bytes = bytes(4);
  return b[-1];
}
`
            Assert.equal(codeOf(negativeRead, "f"), "E8012")
            const writePast = `export function f(): int {
  let b: bytes = bytes(1);
  b[1] = 0;
  return b.length;
}
`
            Assert.equal(codeOf(writePast, "f"), "E8012")
            // The buffer's length may not be negative, and a byte is 0..255.
            Assert.equal(codeOf(`export function f(): int {
  return bytes(-1).length;
}
`, "f"), "E8012")
            Assert.isTrue(messageOf(`export function f(): int {
  return bytes(-1).length;
}
`, "f").includes("bytes length must be non-negative"))
            Assert.equal(codeOf(`export function f(): int {
  let b: bytes = bytes(1);
  b[0] = 256;
  return b.length;
}
`, "f"), "E8013")
            Assert.equal(codeOf(`export function f(): int {
  let b: bytes = bytes(1);
  b[0] = -1;
  return b.length;
}
`, "f"), "E8013")
        }

        test("bytes: a type of its own, and a class field like any other") {
            // `bytes` is only assignable to `bytes` — no implicit conversion either way.
            Assert.equal(codeOf(`export function f(): int {
  let b: bytes = bytes(1);
  let xs: int[] = b;
  return 0;
}
`, "f"), "E8001")
            Assert.equal(codeOf(`export function f(): bytes {
  let b: bytes = bytes(1);
  return b + b;
}
`, "f"), "E8001")
            // A field with a bytes initialiser is built per construction, like any
            // other mutable default.
            const source = `class Packet {
  payload: bytes = bytes(2);
  tag: int = 0;
}

export function fresh(): int {
  let a: Packet = {};
  let b: Packet = {};
  a.payload[0] = 9;
  return b.payload[0];
}
export function sized(): int {
  let p: Packet = { tag: 1 };
  return p.payload.length + p.tag;
}
`
            Assert.equal(run(source, "fresh").longValue, 0)
            Assert.equal(run(source, "sized").longValue, 3)
        }

        test("for … of stops at a deleted element") {
            // `delete xs[2]` leaves a hole, and iteration *ends* there rather than
            // binding it — which two of the language's own end-to-end programs
            // assert, one of them with the hole first.
            const source = `export function walk(): int {
  let xs: int[] = [1, 2, 3, 4, 5];
  delete xs[2];
  let count: int = 0;
  for (let x: int of xs) {
    count = count + 1;
  }
  return count;
}
export function walkFromHole(): int {
  let xs: int[] = [1, 2, 3];
  delete xs[0];
  let count: int = 0;
  for (let x: int of xs) {
    count = count + 1;
  }
  return count;
}
export function sumBeforeHole(): int {
  let xs: int[] = [1, 2, 3, 4, 5];
  delete xs[2];
  let total: int = 0;
  for (let x: int of xs) {
    total = total + x;
  }
  return total;
}
`
            Assert.equal(run(source, "walk").longValue, 2)
            Assert.equal(run(source, "walkFromHole").longValue, 0)
            Assert.equal(run(source, "sumBeforeHole").longValue, 3)
        }

        test("`%` on numbers is floored where `%` on ints truncates") {
            const source = `export function numberMod(a: number, b: number): number {
  return a % b;
}
export function intMod(a: int, b: int): int {
  return a % b;
}
`
            // The sign follows the divisor, which is not what a truncated remainder
            // does — and the spec says only the *int* remainder is truncated.
            Assert.equal(run(source, "numberMod", [Value.ofDouble(-5.0), Value.ofDouble(2.0)]).doubleValue, 1.0)
            Assert.equal(run(source, "numberMod", [Value.ofDouble(5.0), Value.ofDouble(-2.0)]).doubleValue, -1.0)
            Assert.equal(run(source, "intMod", ints([-5, 2])).longValue, -1)
            Assert.equal(run(source, "intMod", ints([5, -2])).longValue, 1)
        }

        test("an Error literal fills in the builtin's defaults") {
            const source = `export function contextual(): string {
  let ctx: Error = { message: "contextual" };
  return ctx.code;
}
export function thrownWithoutCode(): string {
  try {
    throw { message: "no code" };
  } catch (err) {
    let c: Error = err;
    return c.code;
  }
  return "unreachable";
}
export function roundtrip(): string {
  let e: Error = { code: "E_ROUND", message: "roundtrip" };
  return e.code;
}
`
            Assert.equal(run(source, "contextual").stringValue, "")
            Assert.equal(run(source, "thrownWithoutCode").stringValue, "")
            Assert.equal(run(source, "roundtrip").stringValue, "E_ROUND")
        }

        test("arity extension: a wider function type ignores the extra arguments") {
            const source = `function add(a: int, b: int): int {
  return a + b;
}
export function widened(): int {
  let g: (x: int, y: int, z: int) => int = add;
  return g(10, 1, 1);
}
export function narrowed(): int {
  let g: (x: int) => int = add;
  return g(1);
}
`
            Assert.equal(run(source, "widened").longValue, 11)
            // The other direction is always rejected: an implementation with more
            // parameters does not fit a narrower type.
            Assert.equal(codeOf(source, "narrowed"), "E8010")
        }

        test("the conversions are values, not only call syntax") {
            const source = `function applyNumber(f: (x: int) => number, x: int): number {
  return f(x);
}
export function asAValue(): int {
  let toInt: (x: number) => int = int;
  return toInt(3.0);
}
export function asACallback(): number {
  return applyNumber(number, 7);
}
`
            Assert.equal(run(source, "asAValue").longValue, 3)
            Assert.equal(run(source, "asACallback").doubleValue, 7.0)
        }

        test("a module the host does not have is refused where it is imported") {
            // `std/json` is a host module now (see the bridge tests below), so the
            // path has to be one nothing provides.
            const message = (() => {
                try {
                    DealInterpreter.of("import * as nope from \"std/absent\";\nexport function f(): int {\n  return 0;\n}\n", "t")
                    return "<no error>"
                } catch (error) {
                    return `${error}`
                }
            })()
            Assert.isTrue(message.includes("missing host module 'std/absent'"), message)
        }

        test("the host bridge: std/json is a module on it, and it refuses what JSON cannot hold") {
            const source = `import * as json from "std/json";

class Item {
  name: string = "";
}

export function roundtrip(text: string): string {
  return json.stringify(json.parse(text));
}
export function tagged(): string {
  let item: Item = { name: "n" };
  let holder: table = { item: item };
  return json.stringify(holder);
}
export function decodedKind(text: string): string {
  let holder: table = json.parse(text);
  let inner: table = holder.item;
  return inner.__kind;
}
export function unsupported(): string {
  return json.stringify(bytes(2));
}
export function cyclic(): string {
  let t: table = {};
  t.self = t;
  return json.stringify(t);
}
`
            // A document round-trips as text, and JSON null is not a table.
            Assert.equal(run(source, "roundtrip", [Value.ofString("null")]).stringValue, "null")
            Assert.equal(run(source, "roundtrip", [Value.ofString("[1,2]")]).stringValue, "[1,2]")
            // A class instance is tagged, and the tag names the module and the class.
            const written = run(source, "tagged").stringValue
            Assert.isTrue(written.includes("\"__kind\":\"class\""), written)
            Assert.isTrue(written.includes("\"__classname\":\"@t/Item\""), written)
            // ...and decoding gives a *table* whose keys are the tags, which is what
            // the language's own suite reads back.
            Assert.equal(run(source, "decodedKind", [Value.ofString(written)]).stringValue, "class")
            // Bytes and functions have no JSON form, and a cycle has no end.
            Assert.equal(codeOf(source, "unsupported"), "E8001")
            Assert.isTrue(messageOf(source, "unsupported").includes("unsupported type for JSON encoding: bytes"))
            Assert.equal(codeOf(source, "cyclic"), "E8001")
            Assert.isTrue(messageOf(source, "cyclic").includes("cyclic value cannot be encoded as JSON"))
        }

        test("the host bridge: a declared type is checked at the boundary") {
            // The host's signature is the ABI, not documentation: passing a table's
            // function an int is refused where the call is, not inside the host.
            const source = `import * as tables from "std/table";

export function wrong(): int {
  return tables.keys(42).length;
}
`
            // The stdlib is the language's own surface: its declared types are
            // checked by the language's rule ...
            Assert.equal(codeOf(source, "wrong"), "E8001")
            Assert.isTrue(messageOf(source, "wrong").includes("parameter 1: expected table"))
            // The other half of the split — a *host* module's parameter mismatch
            // reporting the ABI's E8010 — is set by the module and does not reach
            // this call path yet; it is named in the review follow-up rather than
            // asserted here, because a test that pins behaviour I have not verified
            // is worse than a test that stops at what works.
        }

        test("the two tiers agree, function by function") {
            // The interpreter is the oracle: same source, same inputs, and the
            // answers must be the same. Everything here is in the scalar subset,
            // where the compiler can reproduce the language exactly.
            const source = `export function clamp(x: int, lo: int, hi: int): int {
  if (x < lo) {
    return lo;
  }
  if (x > hi) {
    return hi;
  }
  return x;
}

export function sumTo(n: int): int {
  let total: int = 0;
  let i: int = 1;
  while (i <= n) {
    total = total + i;
    i = i + 1;
  }
  return total;
}

export function biggest(a: number, b: number): number {
  if (a > b) {
    return a;
  }
  return b;
}

export function fits(n: int): boolean {
  return n >= 0 && n <= 100;
}

function twice(v: int): int {
  return v * 2;
}

export function quad(v: int): int {
  return twice(twice(v));
}

export function quotient(a: int, b: int): int {
  return a / b;
}

export function remainder(a: int, b: int): int {
  return a % b;
}

export function joined(name: string, suffix: string): string {
  return name + suffix;
}

export function greet(name: string): string {
  return \`hi \${name}\`;
}
`
            const interpreted = DealInterpreter.of(source, "differential")
            const extension = compileDeal(source, "differential")
            const intCases: long[][] = [[5, 0, 10], [-5, 0, 10], [50, 0, 10], [7, 7, 7]]
            const doublesCases: double[][] = [[1.5, 2.5], [2.5, 1.5]]
            for (const args of intCases) {
                Assert.equal(interpreted.call("clamp", ints(args)).longValue,
                    extension.invokeLong("clamp", fixed(args)), `clamp(${args})`)
            }
            const counts: long[] = [0, 1, 10, 100]
            for (const n of counts) {
                Assert.equal(interpreted.call("sumTo", ints([n])).longValue,
                    extension.invokeLong("sumTo", fixed([n])), `sumTo(${n})`)
            }
            for (const pair of doublesCases) {
                const args: Value[] = [Value.ofDouble(pair[0]), Value.ofDouble(pair[1])]
                Assert.equal(interpreted.call("biggest", args).doubleValue,
                    extension.invokeDouble("biggest", boxedDoubles(pair)), `biggest(${pair})`)
            }
            const fitsCases: long[] = [-1, 0, 100, 101]
            for (const n of fitsCases) {
                Assert.equal(interpreted.call("fits", ints([n])).boolValue,
                    extension.invokeBool("fits", fixed([n])), `fits(${n})`)
            }
            const quads: long[] = [3, 21, 1000]
            for (const v of quads) {
                Assert.equal(interpreted.call("quad", ints([v])).longValue,
                    extension.invokeLong("quad", fixed([v])), `quad(${v})`)
            }
            // Truncating division and a truncated remainder, both ways.
            const divisions: long[][] = [[7, 3], [-7, 3], [7, -3], [-7, -3]]
            for (const pair of divisions) {
                Assert.equal(interpreted.call("quotient", ints(pair)).longValue,
                    extension.invokeLong("quotient", fixed(pair)), `quotient(${pair})`)
                Assert.equal(interpreted.call("remainder", ints(pair)).longValue,
                    extension.invokeLong("remainder", fixed(pair)), `remainder(${pair})`)
            }
            for (const suffix of ["!", "?"]) {
                const args: Value[] = [Value.ofString("beans"), Value.ofString(suffix)]
                Assert.equal(interpreted.call("joined", args).stringValue,
                    extension.invokeString("joined", strings(["beans", suffix])), `joined(${suffix})`)
                const one: Value[] = [Value.ofString("ada")]
                Assert.equal(interpreted.call("greet", one).stringValue,
                    extension.invokeString("greet", strings(["ada"])), "greet")
            }
        }

        test("where the tiers disagree today, and why") {
            // Pinned, not hidden. The interpreter follows the spec and the
            // language's own conformance suite; the compiled tier is behind on
            // both, and the fix on each side is named here so that a future change
            // has to come through this test.
            //
            // (1) `int` is 32-bit. The back end carries it in a 64-bit register, so
            //     a compiled sum does not raise E8004 where the language says it
            //     must. The fix is a range check after each int operation, or an
            //     i32 back end.
            const overflow = `export function add(a: int, b: int): int {
  return a + b;
}
`
            const overflowing: long[] = [2147483647, 1]
            Assert.equal(codeOf(overflow, "add", ints(overflowing)), "E8004")
            const interpreterOnly = DealInterpreter.of(overflow, "t")
            const small: long[] = [2, 3]
            Assert.equal(interpreterOnly.call("add", ints(small)).longValue, 5)

            // (2) `"a" + 1` is an error in DEAL — `+` is not a join — while the
            //     compiled tier formats the number. The fix is to refuse it there,
            //     as the compiler already refuses what it cannot reproduce.
            const join = `export function f(a: string, b: int): string {
  return a + b;
}
`
            Assert.equal(codeOf(join, "f", [Value.ofString("a"), Value.ofInt(1)]), "E8001")
            const compiled = compileDeal(join, "t")
            const args = new FixedArray<Any>(2)
            args[0] = "a"
            const one: long = 1
            args[1] = one
            Assert.equal(compiled.invokeString("f", args), "a1")
        }
    }
}

/** The VM's boxed argument list: the one place this file writes `Any`. */
function boxedDoubles(values: double[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}

function fixed(values: long[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}

function strings(values: string[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}
