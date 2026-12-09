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

import { Box, Type, getInstanceFieldByNameInternal } from "arkruntime";

function checkContainers(): void {
    const key = new Object();
    const weak = new WeakMap<Object, string | null>();
    arktest.assertTrue(weak.get(key) === undefined);
    weak.set(key, null);
    arktest.assertTrue(weak.has(key));
    arktest.assertTrue(weak.get(key) === null);
    const keys = new WeakSet<Object>();
    keys.add(key);
    arktest.assertTrue(keys.has(key));
    arktest.assertTrue(keys.delete(key));
    arktest.assertFalse(keys.has(key));

    const set = new Set<string | null>([null, "value"] as FixedArray<string | null>);
    arktest.assertTrue(set.has(null));
    arktest.assertTrue(set.has("value"));

    const map = new containers.ConcurrentHashMap<int, string>();
    map.set(0, "first");
    map.set(8, "second");
    arktest.assertTrue(map.get(16) === undefined);
    arktest.assertTrue(map.replace(8, "changed"));
    arktest.assertEQ(map.remove(8), "changed");
    arktest.assertTrue(map.get(8) === undefined);
    arktest.assertEQ(map.get(0), "first");

    const strings = new containers.UndefinableStringArray();
    strings.pushBack(undefined);
    strings.pushBack("value");
    arktest.assertTrue(strings.at(0) === undefined);
    arktest.assertEQ(strings.toArray().join("|"), "|value");
}

function checkParsing(): void {
    arktest.expectThrow(() => { Date.parse("not a date"); }, e => e instanceof FormatError);
    arktest.assertEQ(Date.parse("August 19, 1975 23:15:30 UTC"), 177722130000 as long);
    arktest.assertEQ("\uD800x\uD83D\uDE00".toWellFormed(), "\uFFFDx😀");
    arktest.assertTrue(new RegExp("x").match("z") === null);
    arktest.assertTrue(new RegExp("x", "g").match("z") === null);
    arktest.assertTrue(new RegExp("x").exec("z") === null);
    arktest.assertEQ(new RegExp("x", "g").match("xxz")!.length, 2);
    const json = JSON.parseJsonElement('{"value":null}');
    arktest.assertTrue(json.tryGetNull("value") === null);
    arktest.assertTrue(json.tryGetNull("missing") === undefined);
    arktest.assertEQ(JSON.stringifyJsonElement(json), '{"value":null}');
}

function checkNativeLinks(): void {
    const type = Type.from<Object>().getLinker().loadClass("std.core.FinalizableWeakRef");
    const target = new Object();
    const instance = type.getConstructors()[0].createInstance([target] as FixedArray<Any>);
    arktest.assertTrue(getInstanceFieldByNameInternal(type, "prevRef", false)!.getValue(instance) === undefined);
    arktest.assertTrue(getInstanceFieldByNameInternal(type, "nextRef", false)!.getValue(instance) === undefined);
}

function checkBox(): void {
    arktest.assertEQ(new Box<string>("initial").get(), "initial");
    const box = new Box<string | null | undefined>(null);
    arktest.assertTrue(box.get() === null);
    box.set(undefined);
    arktest.assertTrue(box.get() === undefined);
    box.set(null);
    arktest.assertTrue(box.get() === null);
    arktest.assertTrue(Type.PRIMITIVE_INT.isPrimitive());
}

function main(): int {
    const suite = new arktest.ArkTestsuite("Stdlib internal absence");
    suite.addTest("Container absence and nullable values", checkContainers);
    suite.addTest("Parsing and public null results", checkParsing);
    suite.addTest("Native weak-reference links start undefined", checkNativeLinks);
    suite.addTest("Box preserves caller values", checkBox);
    return suite.run();
}
