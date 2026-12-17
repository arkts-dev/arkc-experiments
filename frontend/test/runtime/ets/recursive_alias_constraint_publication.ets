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

type Entry = string | Array<Entry>;
type Tree<T> = T | Array<Tree<T>>;
type Table = string | Map<string, Table> | Array<Table>;

function first(entry: Entry): string {
    return entry instanceof Array ? first(entry[0]) : entry;
}

function firstTree(tree: Tree<string>): string {
    return tree instanceof Array ? firstTree(tree[0]) : tree;
}

function main(): void {
    let entries: Array<Entry> = ['leaf'];
    let table = new Map<string, Table>();
    let tableEntries: Array<Table> = ['leaf'];
    table.set('key', tableEntries);
    arktest.assertEQ(first(entries), 'leaf');
    let tree: Tree<string> = ['generic'];
    arktest.assertEQ(firstTree(tree), 'generic');
    arktest.assertTrue(table.get('key') instanceof Array);
}
