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

class IndexBase<K> {
    calls: int = 0;
    $_set<V>(key: K, value: V): void { this.calls++; }
    $_get<V>(key: V): V { return key; }
}
class Indexed<K> extends IndexBase<K> {}

function writeAndRead<T>(items: Array<T>, target: Indexed<T>, value: T): T {
    const apply: () => T = (): T => {
        items[0] = value;
        target[value] = value;
        return target[items[0]];
    };
    return apply();
}

function main(): void {
    const items = Array.create<string>(1, "before");
    const target = new Indexed<string>();
    arktest.assertEQ(writeAndRead<string>(items, target, "after"), "after");
    arktest.assertEQ(items[0], "after");
    arktest.assertEQ(target.calls, 1);
}
