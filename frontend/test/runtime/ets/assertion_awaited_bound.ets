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

function castAwaited<T extends Promise<string>>(value: Object): Awaited<T> { return value as Awaited<T>; }
function castNestedAwaited<T extends Promise<Promise<string>>>(value: Object): Awaited<T> { return value as Awaited<T>; }
function castAwaitedArray<T extends Promise<string>>(value: Object): FixedArray<Awaited<T>> {
    return value as FixedArray<Awaited<T>>;
}
function castNestedAwaitedArray<T extends Promise<string>>(value: Object): FixedArray<FixedArray<Awaited<T>>> {
    return value as FixedArray<FixedArray<Awaited<T>>>;
}
function main(): void {
    let values: FixedArray<string> = ["array"];
    arktest.assertEQ(castAwaitedArray<Promise<string>>(values)[0], "array");
    let nested: FixedArray<FixedArray<string>> = [values];
    arktest.assertEQ(castNestedAwaitedArray<Promise<string>>(nested)[0][0], "array");
    let wrong: FixedArray<int> = [1];
    arktest.expectThrow(() => { castAwaitedArray<Promise<string>>(wrong); },
                       (error: Error) => error instanceof ClassCastError);
    // Awaited<T> describes the resolved value, not the Promise carrier in T's bound.
    arktest.assertEQ(castAwaited<Promise<string>>("ok"), "ok");
    arktest.assertEQ(castNestedAwaited<Promise<Promise<string>>>("nested"), "nested");
    arktest.expectThrow(() => { castAwaited<Promise<string>>(1); }, (error: Error) => error instanceof ClassCastError);
}
