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

class Base { value: int = 1; }
class Derived extends Base {}
function pickRestPair(...values: [Base, Base]): Base {
    let result = values[0];
    values[0] = new Base();
    return result;
}
function split(value: (...values: [Base, Base]) => Base): (first: Base, ...values: [Base]) => Base {
    return (first, ...tail: [Base]) => value(first, tail[0]);
}
function narrow(value: (...values: [Base, Base]) => Base): (...values: [Derived, Derived]) => Base {
    return value;
}
function positional(first: Base, second: Base): Base { return second; }
function applyPair(value: (...values: [Base, Base]) => Base, values: [Base, Base]): Base {
    return value(...values);
}
function main(): void {
    let left = new Derived();
    let right = new Derived();
    let callback: (...values: [Base, Base]) => Base = pickRestPair;
    arktest.assertTrue(split(callback)(left, right) === left);
    let args: [Derived, Derived] = [left, right];
    arktest.assertTrue(narrow(callback)(...args) === left);
    arktest.assertTrue(args[0] === left);
    arktest.assertTrue(applyPair((...pair: [Base, Base]) => positional(pair[0], pair[1]), [left, right]) === right);
}
