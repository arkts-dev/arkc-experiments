/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

function main(): void {
    const values: Number[] = [1, 2];
    const constant = (): string => "foo";
    const stringify = (x: Number): string => x.toString();
    const indexed = (x: Number, i: int): string => `${x}:${i}`;

    check(Array.from<Number, string>(values, constant), "foo", "foo");
    check(Array.from<Number, string>(values, stringify), "1", "2");
    check(Array.from<Number, string>(values, indexed), "1:0", "2:1");
}

function check(values: string[], first: string, second: string): void {
    arktest.assertEQ(values.length, 2);
    arktest.assertEQ(values[0], first);
    arktest.assertEQ(values[1], second);
}
