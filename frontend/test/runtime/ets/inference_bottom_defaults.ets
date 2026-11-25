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

class Cell<T> {
    readonly value: T;
    constructor(value: T) { this.value = value; }
}
type Result<T> = T | Cell<T>;
function fail(): never { throw new Error("expected"); }
function unionResult<T = string>(operation: () => T | Cell<T>): T | Cell<T> { return operation(); }
function aliasResult<T = string>(operation: () => Result<T>): Result<T> { return operation(); }
function twoResults<T = string, U = Error>(operation: () => T | U): Cell<T | U> { throw new Error("expected"); }
function constructorResult<T = string>(operation: () => Cell<T>): Cell<T> { return operation(); }
function missing<T = string>(): Cell<T> { throw new Error("expected"); }
function covered<T = string>(value: T | undefined): Cell<T> { throw new Error("expected"); }
function contra<T = string>(operation: (input: T) => T | Cell<T>): (input: T) => T | Cell<T> { return operation; }
function failInt(value: int): never { throw new Error("expected"); }
function main() {
    let caught = 0;
    try { const value = unionResult(fail); const exact: Cell<never> = value; } catch (error) { caught++; }
    try { const value = aliasResult(fail); const exact: Cell<never> = value; } catch (error) { caught++; }
    try { const value = twoResults(fail); const exact: Cell<never> = value; } catch (error) { caught++; }
    try { const value = constructorResult(fail); const exact: Cell<string> = value; } catch (error) { caught++; }
    try { const value = missing(); const exact: Cell<string> = value; } catch (error) { caught++; }
    try { const value = covered(undefined); const exact: Cell<string> = value; } catch (error) { caught++; }
    const operation = contra(failInt);
    const exact: (input: int) => int | Cell<int> = operation;
    try { exact(3); } catch (error) { caught++; }
    arktest.assertEQ(caught, 7);
}
