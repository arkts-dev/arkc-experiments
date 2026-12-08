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

class Root {}
class A extends Root {}
class B extends Root {}

class Steps {
    trace: int = 0;
    step(x: A): B {
        this.trace = this.trace * 10 + 1;
        return new B();
    }
    step(x: Root): A {
        this.trace = this.trace * 10 + 2;
        return new A();
    }
}

function feedsNextArgument(x: Root, count: int): int {
    if (!(x instanceof A)) { return 0; }
    const steps = new Steps();
    while (count-- > 0) { x = steps.step(x); }
    return steps.trace;
}

function freshA(): A { return new A(); }

function writesIndependently(x: Root, count: int): int {
    if (!(x instanceof A)) { return 0; }
    const steps = new Steps();
    while (count-- > 0) {
        steps.step(x);
        x = freshA();
    }
    return steps.trace;
}

function freshFromSeed(seed: int): A {
    arktest.assertEQ(seed, 1);
    return new A();
}

function writesInFinalizer(x: Root, count: int, seed: int): int {
    if (!(x instanceof A)) { return 0; }
    const steps = new Steps();
    while (count-- > 0) {
        try { steps.step(x); }
        finally { x = freshFromSeed(seed); }
    }
    return steps.trace;
}

class FinalizerStore {
    trace: int = 0;
    copy(value: A): B { this.trace = 1; return new B(); }
    copy(value: Root): A { this.trace = 2; return new A(); }
}

function writesOnBothCompletions(x: Root, fallback: Root, count: int, fail: boolean): int {
    if (!(x instanceof A)) { return 0; }
    const steps = new Steps();
    const store = new FinalizerStore();
    const error = new Error("failed iteration");
    let seed: Root = x;
    try {
        while (count-- > 0) {
            try {
                if (fail) { seed = fallback; throw error; }
                steps.step(x);
            } finally {
                x = store.copy(seed);
            }
        }
    } catch (caught) {
        arktest.assertTrue(caught === error);
        return store.trace;
    }
    return steps.trace;
}

function freshWithCallback(callback: () => void): A {
    callback();
    return new A();
}

function writesThroughCallback(x: Root, count: int, trailing: boolean): int {
    if (!(x instanceof A)) { return 0; }
    const steps = new Steps();
    while (count-- > 0) {
        steps.step(x);
        if (trailing) {
            x = freshWithCallback() {};
        } else {
            x = freshWithCallback(() => {});
        }
    }
    return steps.trace;
}

function feedsBothArguments(x: Root, y: Root, count: int, rightFirst: boolean): int {
    if (!(x instanceof A) || !(y instanceof A)) { return 0; }
    const steps = new Steps();
    while (count-- > 0) {
        let nextX: Root;
        let nextY: Root;
        if (rightFirst) {
            nextY = steps.step(x);
            nextX = steps.step(y);
        } else {
            nextX = steps.step(y);
            nextY = steps.step(x);
        }
        x = nextX;
        y = nextY;
    }
    return steps.trace;
}

function nestedLoops(x: Root, count: int): int {
    const steps = new Steps();
    outer: while (count-- > 0) {
        x = freshA();
        let inner = 2;
        do {
            steps.step(x);
            if (inner > 1) { continue; }
        } while (--inner > 0);
        x = new B();
        if (count > 0) { continue outer; }
    }
    return steps.trace;
}

function main() {
    arktest.assertEQ(feedsNextArgument(new A(), 2), 22);
    arktest.assertEQ(writesIndependently(new A(), 2), 11);
    arktest.assertEQ(writesInFinalizer(new A(), 2, 1), 11);
    arktest.assertEQ(writesOnBothCompletions(new A(), new B(), 2, false), 11);
    arktest.assertEQ(writesOnBothCompletions(new A(), new B(), 2, true), 2);
    arktest.assertEQ(writesThroughCallback(new A(), 2, false), 11);
    arktest.assertEQ(writesThroughCallback(new A(), 2, true), 11);
    arktest.assertEQ(feedsBothArguments(new A(), new A(), 2, false), 2222);
    arktest.assertEQ(feedsBothArguments(new A(), new A(), 2, true), 2222);
    arktest.assertEQ(nestedLoops(new B(), 2), 1111);
}
