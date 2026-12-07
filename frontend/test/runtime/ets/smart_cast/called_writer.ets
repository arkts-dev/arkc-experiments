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

function replace(x: string | undefined): string {
    const write = (): void => { x = "written"; };
    write();
    return x!;
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function conditional(x: string | undefined, change: boolean): int {
    const maybe = (): void => {
        if (change) { x = "written"; }
    };
    maybe();
    return select(x);
}

function finalWrite(x: string | undefined, early: boolean): string {
    const write = (): void => {
        try {
            if (early) { return; }
            x = undefined;
        } finally {
            x = "last";
        }
    };
    write();
    return x!;
}

function throwsBeforeWrite(x: string | undefined, fail: boolean): int {
    const write = (): void => {
        if (fail) { throw new Error("stop"); }
        x = "done";
    };
    try { write(); } catch (_) { return select(x); }
    return select(x);
}

function invoke(action: () => void): void { action(); }

function escaped(x: string | undefined): int {
    const clear = (): void => { x = undefined; };
    if (x !== undefined) {
        invoke(clear);
        return select(x);
    }
    return 0;
}

function compareCalls(x: string | undefined, y: string | undefined): int {
    let saved: boolean = false;
    const save = (arg: string | undefined): void => { saved = arg !== undefined; };
    save(x);
    const first = saved;
    save(y);
    return first && saved ? select(y) : 0;
}

function twoWriters(x: string | undefined): int {
    const set = (): void => { x = "set"; };
    const clear = (): void => { x = undefined; };
    set();
    invoke(clear);
    return select(x);
}

function catchAfterWrite(x: string | undefined): int {
    const clear = (): void => {
        x = undefined;
        throw new Error("stop");
    };
    if (x !== undefined) {
        try { clear(); } catch (_) { return select(x); }
    }
    return 0;
}

function main() {
    arktest.assertEQ(compareCalls("one", undefined), 0);
    arktest.assertEQ(compareCalls(undefined, "two"), 0);
    arktest.assertEQ(twoWriters("v"), 2);
    arktest.assertEQ(catchAfterWrite("v"), 2);
    arktest.assertEQ(conditional(undefined, false), 2);
    arktest.assertEQ(finalWrite(undefined, true), "last");
    arktest.assertEQ(finalWrite(undefined, false), "last");
    arktest.assertEQ(throwsBeforeWrite(undefined, true), 2);
    arktest.assertEQ(throwsBeforeWrite(undefined, false), 2);
    arktest.assertEQ(escaped("value"), 2);
    arktest.assertEQ(replace(undefined), "written");
    arktest.assertEQ(replace("old"), "written");
}
