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

class Record<K, V> {
    value: int = 0;
}

type Scores = Map<string, int>;

let calls = 0;

function scores(): Scores {
    calls++;
    return { "a": 1 };
}

function main(): void {
    const row: Record<string, int> = { value: 7 };
    arktest.assertEQ(row.value, 7);
    const copy: Scores = { ...scores(), "b": row.value };
    arktest.assertEQ(calls, 1);
    arktest.assertEQ(copy.get("a"), 1);
    arktest.assertEQ(copy.get("b"), 7);
}
