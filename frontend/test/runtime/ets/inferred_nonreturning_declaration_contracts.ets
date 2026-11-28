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

function fail(): never { throw new Error("expected"); }
function directThrow() { throw new Error("expected"); }
function wrapper() { fail(); }
async function asyncDirectThrow() { throw new Error("expected"); }
async function asyncWrapper() { fail(); }

class Base {
    read() { fail(); }
}

class Child extends Base {
    read(): void {}
}

class ThrowingBase {
    read() { throw new Error("expected"); }
}

class ReturningChild extends ThrowingBase {
    read(): void {}
}

function throughThrowingBase(value: ThrowingBase): int {
    value.read();
    return 8;
}

function throughBase(value: Base): int {
    value.read();
    return 7;
}

function main(): void {
    const throws: () => void = directThrow;
    const arrow: () => never = () => { throw new Error("expected"); };
    const noValue: () => void = wrapper;
    // The existing pre-check PromiseVoid phase annotates both async bodies.
    const asyncThrows: () => Promise<void> = asyncDirectThrow;
    const asyncNoValue: () => Promise<void> = asyncWrapper;
    arktest.assertEQ(throughBase(new Child()), 7);
    arktest.assertEQ(throughThrowingBase(new ReturningChild()), 8);
    let caught = 0;
    try { throws(); } catch (error) { caught++; }
    try { noValue(); } catch (error) { caught++; }
    try { arrow(); } catch (error) { caught++; }
    arktest.assertEQ(caught, 3);
}
