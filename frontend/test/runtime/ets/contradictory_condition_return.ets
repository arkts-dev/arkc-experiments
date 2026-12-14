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

function answer(x: string | undefined) {
    const present = x != undefined;
    if (present && !present) { return 1; }
    return "ok";
}
function guarded(x: string | undefined) {
    const present = x != undefined;
    if (present) {
        if (!present) { return 1; }
        return "present";
    }
    return "absent";
}
function generic<T>(x: T) {
    const unused = x == undefined;
    if (unused && !unused) { return 1; }
    return "generic";
}
function closure(flag: boolean): () => string {
    return (): string => {
        const present = flag;
        if (present && !present) { return 1; }
        return "closure";
    };
}
function redundant(value: Error): string {
    if (value == undefined || value instanceof Error) {
        return "error";
    }
    return value!.toString();
}
function literal(value: string): string {
    const yes = value == "yes";
    if (yes) { return value; }
    return value.toString();
}
let calls = 0;
function flip(): boolean { ++calls; return calls == 1; }
function repeatedCalls(): int {
    if (flip() && !flip()) { return 1; }
    return 2;
}
function replaced(): int {
    let present = true;
    if (present && !(present = false)) { return 1; }
    return 2;
}
function main() {
    const value: string = answer("a");
    const nil: string = answer(undefined);
    const yes: string = guarded("a");
    const no: string = guarded(undefined);
    const genericValue: string = generic<string>("a");
    arktest.assertEQ(value, "ok");
    arktest.assertEQ(nil, "ok");
    arktest.assertEQ(yes, "present");
    arktest.assertEQ(no, "absent");
    arktest.assertEQ(genericValue, "generic");
    arktest.assertEQ(closure(true)(), "closure");
    arktest.assertEQ(closure(false)(), "closure");
    arktest.assertEQ(redundant(new Error()), "error");
    arktest.assertEQ(literal("yes"), "yes");
    arktest.assertEQ(repeatedCalls(), 1);
    arktest.assertEQ(calls, 2);
    arktest.assertEQ(replaced(), 1);
}
