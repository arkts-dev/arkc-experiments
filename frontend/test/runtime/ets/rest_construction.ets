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

module rest_construction

let trace: int = 0;

function mark(x: int): int {
    trace = trace * 10 + x;
    return x;
}

function collect(...xs: int[]): int[] {
    return xs;
}

function pair<T>(...xs: [T, string]): [T, string] {
    return xs;
}

class Items {
    values: int[];

    constructor(...items: int[]) {
        this.values = items;
    }
}

function main(): void {
    const source = collect(2, 3);
    const result = new Items(mark(1), ...collect(mark(2), mark(3)), mark(4));
    arktest.assertEQ(result.values.join(","), "1,2,3,4");
    const p = pair(mark(5), "item");
    arktest.assertEQ(p[0], 5);
    arktest.assertEQ(p[1], "item");
    arktest.assertEQ(trace, 12345);

    const nested = collect(...collect(...source), 4);
    nested[0] = 8;
    arktest.assertEQ(source[0], 2);
    arktest.assertEQ(nested.join(","), "8,3,4");
    const arrays: int[][] = [[], [mark(6)], collect(mark(7))];
    arrays[0].push(8);
    arktest.assertEQ(arrays[0][0], 8);
    arktest.assertEQ(arrays[1][0], 6);
    arktest.assertEQ(arrays[2][0], 7);
    arktest.assertEQ(trace, 1234567);
}
