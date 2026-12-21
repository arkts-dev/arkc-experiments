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

module closure_fields

interface Sample<T> {
    readonly label: T;
    readonly count: int;
}

class Counter<T> {
    private label: T;
    private count: int = 0;

    constructor(label: T) { this.label = label; }

    next(step: int, offset: int): () => Sample<T> {
        let calls = offset;
        return () => {
            this.count += step;
            calls++;
            return { label: this.label, count: this.count + calls };
        };
    }
}

function main(): void {
    const counter = new Counter<string>("counter");
    const a = counter.next(2, 10);
    const b = counter.next(3, 20);
    const first = a();
    arktest.assertEQ(first.label, "counter");
    arktest.assertEQ(first.count, 13);
    arktest.assertEQ(b().count, 26);
    arktest.assertEQ(a().count, 19);
    arktest.assertEQ(first.count, 13);
}
