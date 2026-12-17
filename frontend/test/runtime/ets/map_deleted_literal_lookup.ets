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

class Item { read(): int { return 7; } }
function lookup(record: Map<string, Item>): Item | undefined { return record.get("yes"); }
function bindLookup(view: ReadonlyMap<string, Item>): (key: string) => Item | undefined {
    return view.get;
}
function main() {
    const record: Map<string, Item> = { "yes": new Item() };
    const getter = bindLookup(record);
    arktest.assertEQ(lookup(record)?.read(), 7);
    arktest.assertEQ(getter("yes")?.read(), 7);
    arktest.assertTrue(record.delete("yes"));
    arktest.assertEQ(lookup(record), undefined);
    arktest.assertEQ(getter("yes"), undefined);
}
