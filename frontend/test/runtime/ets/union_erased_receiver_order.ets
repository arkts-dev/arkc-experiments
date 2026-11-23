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

class ErasedBase<T> { get(value: T): T { return value; } }
class Specialized extends ErasedBase<String> {
    get(value: Int): Int { return value + 1; }
}
// Source Base<Int> and Specialized are distinct alternatives even though their
// runtime class tests overlap. The concrete subclass's operation takes priority.
function baseFirst(value: ErasedBase<Int> | Specialized): Int { return value.get(7); }
function derivedFirst(value: Specialized | ErasedBase<Int>): Int { return value.get(7); }
function main(): void {
    let base = new ErasedBase<Int>();
    let derived = new Specialized();
    arktest.assertEQ(baseFirst(base), 7);
    arktest.assertEQ(derivedFirst(base), 7);
    arktest.assertEQ(baseFirst(derived), 8);
    arktest.assertEQ(derivedFirst(derived), 8);
}
