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

module typed_reference_assertions

interface Style {
    readonly label: string;
    tone: string;
}

let effects = 0;
function mark(step: int, value: string): string {
    effects = effects * 10 + step;
    return value;
}

function styled(): Style {
    return {label: mark(1, "bright"), tone: mark(2, "blue")} as Style;
}

function listed(): FixedArray<string> {
    return [mark(3, "left"), mark(4, "right")] as FixedArray<string>;
}

class Slot<T> {
    item: T;
    constructor(item: T) { this.item = item; }
}

function expose(value: Object): Object { return value; }

function nullable(value: Any): Style | null | undefined {
    return value as (Style | null | undefined);
}

function discardUndefined(value: Style | undefined): void {
    value as Style;
    mark(9, "unreachable");
}

function discardErased(value: Slot<Style>): void {
    value.item as Style;
    mark(9, "unreachable");
}

type Seventeen =
    (a0: int, a1: int, a2: int, a3: int, a4: int, a5: int, a6: int, a7: int, a8: int,
     a9: int, a10: int, a11: int, a12: int, a13: int, a14: int, a15: int, a16: int) => int;

function discardWrongArity(value: Object): void {
    value as Seventeen;
    mark(9, "unreachable");
}

function reject(action: () => void): void {
    try {
        action();
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}

interface Ready<T> {
    read(): string;
}

interface Marked {
    marker(): boolean;
}

class Both implements Ready<undefined>, Marked {
    override read(): string { return "ready"; }
    override marker(): boolean { return true; }
}

class OnlyReady implements Ready<undefined> {
    override read(): string { return "read too soon"; }
}

type MaybeMarked = Marked | undefined;

function checked(value: Ready<undefined>): string {
    value as MaybeMarked;
    return value.read();
}

function main(): void {
    arktest.assertEQ(checked(new Both()), "ready");
    reject(() => { checked(new OnlyReady()); });
    const style = styled();
    arktest.assertEQ(style.label, "bright");
    arktest.assertEQ(style.tone, "blue");
    const names = listed();
    arktest.assertEQ(names[0], "left");
    arktest.assertEQ(names[1], "right");
    arktest.assertEQ(effects, 1234);
    arktest.assertTrue(nullable(null) === null);
    arktest.assertTrue(nullable(undefined) === undefined);
    reject(() => { discardUndefined(undefined); });
    const erased = expose(new Slot<Style | undefined>(undefined)) as Slot<Style>;
    reject(() => { discardErased(erased); });
    const shorter = (a0: int, a1: int, a2: int, a3: int, a4: int, a5: int, a6: int, a7: int, a8: int,
                   a9: int, a10: int, a11: int, a12: int, a13: int, a14: int, a15: int): int => a15;
    reject(() => { discardWrongArity(expose(shorter)); });
    arktest.assertEQ(effects, 1234);
}
