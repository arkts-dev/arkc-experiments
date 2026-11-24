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

class Item { read(): int { return 1; } }
type Empty = never;
function aliased(): Empty { throw new Error("stop"); }
function stop<T extends never>(): T { throw new Error("stop"); }
function explicit<T extends never>(): never { stop<T>(); }
function inferred<T extends never>() { stop<T>(); return 1; }
function aliasedResult() { aliased(); return 1; }
function check<T extends never>(value: Item | undefined): Item {
    value ?? stop<T>();
    return value;
}
function discard(value: Any, callback: () => void): void {}
function afterArguments(): never { discard(stop<never>(), () => {}); }
function main() {
    const first: () => void = inferred<never>;
    const second: () => void = aliasedResult;
    let caught = 0;
    try { first(); } catch (error) { caught += 1; }
    try { second(); } catch (error) { caught += 1; }
    arktest.assertEQ(check<never>(new Item()).read(), 1);
    try { explicit<never>(); } catch (error) { caught += 1; }
    try { afterArguments(); } catch (error) { caught += 1; }
    arktest.assertEQ(caught, 4);
}
