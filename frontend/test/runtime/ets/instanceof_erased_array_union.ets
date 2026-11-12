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

type PrimitiveValue = undefined | string | number | boolean | string[];

function retain(value: PrimitiveValue): PrimitiveValue {
    if (value instanceof Array) {
        return value;
    }
    return [];
}

function strings(value: PrimitiveValue): string[] {
    if (value instanceof Array) {
        return value;
    }
    return [];
}

function arrays(value: string[] | number[] | string): string[] | number[] {
    if (value instanceof Array) {
        return value;
    }
    const empty: string[] = [];
    return empty;
}

const words: string[] = ["kept"];
const numbers: number[] = [42.0];
arktest.assertEQ(strings(words)[0], "kept");
arktest.assertEQ(strings("scalar").length, 0);
arktest.assertEQ(strings(undefined).length, 0);
arktest.assertEQ(strings(3.0).length, 0);
arktest.assertEQ(strings(true).length, 0);
arktest.assertTrue(retain(words) === words);
arktest.assertTrue(arrays(words) === words);
arktest.assertTrue(arrays(numbers) === numbers);
arktest.assertEQ(arrays("scalar").length, 0);
