/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

function isOutOfBounds(error: Throwable): boolean {
    return error instanceof ArrayIndexOutOfBoundsError;
}

function main(): void {
    const strings = new containers.ArrayAsListString();
    strings.reserve(3);
    arktest.expectThrow(() => { strings.at(0); }, isOutOfBounds);
    arktest.expectThrow(() => { strings.set(0, "hidden"); }, isOutOfBounds);
    strings.pushBack("first");
    strings.set(0, "last");
    arktest.assertEQ(strings.popBack(), "last");
    arktest.expectThrow(() => { strings.at(0); }, isOutOfBounds);

    const integers = new containers.ArrayAsListInt(2, 1);
    integers.reserve(4);
    arktest.assertEQ(integers.popFront(), 1);
    arktest.expectThrow(() => { integers.set(1, 2); }, isOutOfBounds);
    arktest.expectThrow(() => { integers.at(1); }, isOutOfBounds);
    arktest.assertEQ(integers.at(0), 1);

    const optional = new containers.UndefinableStringArray(2);
    arktest.expectThrow(() => { optional.set(0, undefined); }, isOutOfBounds);
    optional.pushBack(undefined);
    arktest.assertEQ(optional.at(0), undefined);
    arktest.expectThrow(() => { optional.at(1); }, isOutOfBounds);
    arktest.expectThrow(() => { optional.at(-1); }, isOutOfBounds);
}
