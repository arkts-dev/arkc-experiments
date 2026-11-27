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

interface NilEntry<T extends undefined> { read(value: T): T }
class NilReader implements NilEntry<undefined> {
    read(value: undefined): undefined { return value; }
}
function nil(value: NilEntry<undefined>): undefined { return value.read(undefined); }

interface NeverEntry<T, R extends never> { read(value: T): R }
interface ReturningEntry<T> { read(value: T): Object }
class NeverReader implements ReturningEntry<int>, NeverEntry<int, never> {
    read(value: int): never { throw new Error("bridge target"); }
}
function nonreturning(value: NeverEntry<int, never>): never { return value.read(1); }

function returning(value: ReturningEntry<int>): Object { return value.read(1); }

interface Setter<T> { $_set(index: int, value: T): void }
class Store implements Setter<int> {
    total: int = 0;
    $_set(index: int, value: int): void { this.total = index + value; }
}
function set(value: Setter<int>): void { value.$_set(3, 4); }

interface GetterEntry<K, R extends undefined> { $_get(key: K): R }
class GenericGetter<T extends undefined> {
    value: T;
    constructor(value: T) { this.value = value; }
    $_get(key: int): T { return this.value; }
}
class NilGetter extends GenericGetter<undefined> implements GetterEntry<int, undefined> {
    constructor() { super(undefined); }
}
function get(value: GetterEntry<int, undefined>): undefined { return value.$_get(0); }

function main() {
    arktest.assertEQ(nil(new NilReader()), undefined);
    let caught = 0;
    try {
        nonreturning(new NeverReader());
    } catch (error) {
        arktest.assertEQ((error as Error).message, "bridge target");
        caught++;
    }
    try {
        returning(new NeverReader());
    } catch (error) {
        arktest.assertEQ((error as Error).message, "bridge target");
        caught++;
    }
    arktest.assertEQ(caught, 2);
    const store = new Store();
    set(store);
    arktest.assertEQ(store.total, 7);
    arktest.assertEQ(get(new NilGetter()), undefined);
}
