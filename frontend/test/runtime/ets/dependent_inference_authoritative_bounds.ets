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

function inferBeforeBound<T extends D, D>(value: T, bound: D): T {
    return value;
}

function inferAfterBound<T, D extends T>(bound: T, value: D): D {
    return value;
}

function inferChainedBound<T, F extends T, D extends F>(first: T, last: D, middle: F): D {
    return last;
}

function main(): void {
    let first: string = inferBeforeBound("first", "bound");
    let second: string = inferAfterBound("bound", "second");
    let third: string = inferChainedBound("first", "third", "middle");
    arktest.assertEQ(first, "first");
    arktest.assertEQ(second, "second");
    arktest.assertEQ(third, "third");
}
