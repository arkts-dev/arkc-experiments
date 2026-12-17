/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

enum Key { ID = "id" }
enum Index { First = 1 }

function main(): void {
    const indices: Map<Index, string> = { Index.First: "first" };
    arktest.assertEQ(indices.get(Index.First), "first");

    const original: Map<Key, Key> = { Key.ID: Key.ID };
    const spread: Map<string, string> = { ...original };
    const literal: Map<string, string> = { Key.ID: Key.ID };
    const direct = new Map<string, string>();
    direct.set(Key.ID, Key.ID);
    arktest.assertEQ(direct.get("id"), "id");
    arktest.assertEQ(literal.get("id"), direct.get("id"));
    arktest.assertEQ(spread.get("id"), direct.get("id"));
    arktest.assertEQ(original.get(Key.ID), Key.ID);
}
