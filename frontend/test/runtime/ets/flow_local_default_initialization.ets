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

class Item {
    constructor(fail: boolean) { if (fail) { throw new Error("expected"); } }
    read(): int { return 17; }
}
function optional(): Item | undefined {
    let value: Item | undefined;
    return value;
}
type Nil = null;
function nullDefault(): Nil { let value: Nil; return value; }
function isNull(value: Object | null | undefined): boolean { return value === null; }
function numberDefault(): int { let value: int; return value; }
function longDefault(): long { let value: long; return value; }
function booleanDefault(): boolean { let value: boolean; return value; }
function explicitAfterSkippedDeclaration(which: int): Item {
    switch (which) {
        case 0: let value: Item; break;
        case 1:
            value = new Item(false);
            return value;
    }
    return new Item(false);
}
function defaultBeforeThrow(fail: boolean): Item | undefined {
    let value: Item | undefined;
    try { value = new Item(fail); } catch (error) { return value; }
    return value;
}
function invoke(action: () => int | undefined): int | undefined { return action(); }
function callbackAfterDefault(): int | undefined {
    let value: int | undefined;
    value = invoke((): int | undefined => value);
    return value;
}
function capturedNull(): null {
    let value: null;
    const action = (): null => value;
    value = action();
    return value;
}
function capturedNullish(): null | undefined {
    let value: null | undefined;
    const action = (): null | undefined => value;
    value = action();
    return value;
}
function capturedAny(): Any {
    let value: Any;
    const action = (): Any => value;
    value = action();
    return value;
}
function capturedNumber(): int {
    let value: int;
    const action = (): int => value;
    value = action();
    return value;
}
function main() {
    arktest.assertEQ(optional(), undefined);
    arktest.assertTrue(isNull(nullDefault()));
    arktest.assertEQ(numberDefault(), 0);
    arktest.assertEQ(longDefault(), 0 as long);
    arktest.assertFalse(booleanDefault());
    arktest.assertEQ(explicitAfterSkippedDeclaration(1).read(), 17);
    arktest.assertEQ(defaultBeforeThrow(true), undefined);
    arktest.assertEQ(callbackAfterDefault(), undefined);
    arktest.assertTrue(isNull(capturedNull()));
    arktest.assertEQ(capturedNullish(), undefined);
    arktest.assertEQ(capturedAny(), undefined);
    arktest.assertEQ(capturedNumber(), 0);
    const value = defaultBeforeThrow(false);
    arktest.assertTrue(value != undefined);
    if (value != undefined) { arktest.assertEQ(value.read(), 17); }
}
