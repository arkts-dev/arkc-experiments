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

function absent(count: int[]): null {
    count[0]++;
    return null;
}

function argument(count: int[]): int {
    count[1]++;
    return 0;
}

final class Leaf {
    next(i: int): int { return i + 2; }
}

function call(x: Leaf | null, count: int[]): int | undefined {
    return x?.next(argument(count));
}

function main() {
    const count: int[] = [0, 0];
    const missing: undefined = absent(count)?.missing(argument(count));
    const indexed: undefined = absent(count)?.[argument(count)];
    const invoked: undefined = absent(count)?.(argument(count));
    const chained: undefined = absent(count)?.missing.value(argument(count));
    arktest.assertEQ(missing, undefined);
    arktest.assertEQ(indexed, undefined);
    arktest.assertEQ(invoked, undefined);
    arktest.assertEQ(chained, undefined);
    arktest.assertEQ(count[0], 4);
    arktest.assertEQ(call(null, count), undefined);
    arktest.assertEQ(count[1], 0);
    arktest.assertEQ(call(new Leaf(), count), 2);
    arktest.assertEQ(count[1], 1);
}
