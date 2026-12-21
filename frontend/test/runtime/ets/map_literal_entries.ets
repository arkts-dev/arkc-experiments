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


let events = "";

class Keys {
    get a(): string {
        events += "a";
        return "same";
    }

    get c(): string {
        events += "c";
        return "same";
    }

    get e(): string {
        events += "e";
        return "same";
    }
}

function value(step: string, result: int): int {
    events += step;
    if (result < 0) {
        throw new Error("entry");
    }
    return result;
}

function entries(keys: Keys, last: int): Map<string, int> {
    return { keys.a: value("b", 1), keys.c: value("d", last), keys.e: value("f", 3) };
}

function add<V>(value: V): Map<string, V> {
    return { "generic": value };
}

function defaultMap(value: Map<string, int> = { "initial": 8 }): Map<string, int> {
    return value;
}

enum Label { Name = "name" }

function callbackMap(): Map<string, () => int> {
    let calls = 0;
    return { "counter": (): int => { return ++calls; } };
}

async function fromCapture(input: int): Promise<Map<string, Map<string, int>>> {
    const make = async (): Promise<Map<string, int>> => {
        return { Label.Name: await Promise.resolve(input) };
    };
    return { "inner": await make() };
}

async function main(): Promise<void> {
    const keys = new Keys();
    const result = entries(keys, 2);
    arktest.assertEQ(events, "abcdef");
    arktest.assertEQ(result.size, 1);
    arktest.assertEQ(result.get("same"), 3);
    events = "";
    try {
        entries(keys, -1);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ(e.message, "entry");
    }
    arktest.assertEQ(events, "abcd");
    const generic = add<int>(8);
    arktest.assertEQ(generic.get("generic"), 8);
    const nested = await fromCapture(17);
    arktest.assertEQ(nested.get("inner")!.get("name"), 17);
    const counter = callbackMap().get("counter")!;
    arktest.assertEQ(counter(), 1);
    arktest.assertEQ(counter(), 2);
    defaultMap().set("initial", 0);
    arktest.assertEQ(defaultMap().get("initial"), 8);
    const empty: Map<string, int> = {};
    arktest.assertEQ(empty.size, 0);
}
