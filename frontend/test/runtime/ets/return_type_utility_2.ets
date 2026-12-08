/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function foo<R extends Function>(a0: ReturnType<R>): ReturnType<R> { return a0; }

function withCallable<F extends Function>(fn: F, value: ReturnType<F>): F { return fn; }

function fromSymbolicResult<F extends Function>(value: ReturnType<F>): ReturnType<F> { return foo(value); }

class A { check: boolean = true }

function withDefault<F extends Function = () => A>(value: ReturnType<F>): ReturnType<F> { return value; }

type Result<F extends Function> = ReturnType<F>;

function choose<F extends Function>(value: Result<F>, fn: F): F { return fn; }

function eitherResult<F extends Function, G extends Function>(value: Result<F> | Result<G>): Result<F | G> {
    return foo(value);
}

function widen<F extends Function, G extends F>(value: Result<G>): Result<F> { return value; }

function chooseWithBound<F extends Function, G extends F>(value: Result<G>, fn: F): F {
    return choose(value, fn);
}

function main(): void {
    let a: A|Int = foo<(()=>A) | (()=>Int)>(new A());
    let b: A|Int = foo<(()=>A) | (()=>Int)>(2);

    let c: ReturnType<ReturnType<()=>(()=>A)>> = new A();
    arktest.assertTrue(c.check)

    let d: ReturnType<ReturnType<()=>(()=>A)> | ReturnType<()=>(()=>Int)>> = new A();
    arktest.assertTrue(d.check)
    let e: ReturnType<ReturnType<()=>(()=>A)> | ReturnType<()=>(()=>Int)>> = 3;
    arktest.assertEQ(e, 3);

    const fn = withCallable((): string => "ok", "x");
    arktest.assertEQ(fn(), "ok");
    arktest.assertTrue(fromSymbolicResult<() => A>(new A()).check);
    arktest.assertTrue(withDefault(new A()).check);
    const format = choose("example", (n: int): string => n.toString());
    arktest.assertEQ(format(7), "7");
    arktest.assertEQ(eitherResult<() => string, () => Int>("a"), "a");
    arktest.assertEQ(eitherResult<() => string, () => Int>(2), 2);
    arktest.assertEQ(widen<() => Object, () => string>("value"), "value");
    const callback = chooseWithBound<() => Object, () => string>("input", () => new A());
    arktest.assertTrue(callback() instanceof A);
}
