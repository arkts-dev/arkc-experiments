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

class Entry { value: string | undefined = undefined }

function pick<T>(entry: Entry, value: T): T { return value; }
function contextual<S, T>(context: S, entry: S, value: T): T { return value; }
function defaultContext<S = Entry, T = string>(entry: S, value: T): T { return value; }
function pass<T>(value: T): T { return value; }

function filledInline(): string {
    let value: string | undefined = undefined;
    return pick({value: (value = "inline")}, value);
}

function filledBeforehand(): string {
    let value: string | undefined = undefined;
    const entry: Entry = {value: (value = "beforehand")};
    return pick(entry, value);
}

function filledNested(): string {
    let value: string | undefined = undefined;
    return pass(pick({value: (value = "nested")}, value));
}

function filledFromEarlierContext(): string {
    let value: string | undefined = undefined;
    return contextual(new Entry(), {value: (value = "earlier")}, value);
}

function filledFromDefaultContext(): string {
    let value: string | undefined = undefined;
    return defaultContext({value: (value = "default")}, value);
}

function fail(): string { throw new Error("before the store"); }

function throwsBeforeStore(): void {
    let value: string | undefined = undefined;
    try {
        pick({value: (value = fail())}, value);
    } catch (e) {
        arktest.assertEQ(value, undefined);
        return;
    }
    arktest.assertTrue(false);
}

function main(): void {
    arktest.assertEQ(filledInline(), "inline");
    arktest.assertEQ(filledBeforehand(), "beforehand");
    arktest.assertEQ(filledNested(), "nested");
    arktest.assertEQ(filledFromEarlierContext(), "earlier");
    arktest.assertEQ(filledFromDefaultContext(), "default");
    throwsBeforeStore();
}
