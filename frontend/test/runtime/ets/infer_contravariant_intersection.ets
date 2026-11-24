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

interface First { first(): int }
interface Second { second(): int }
class Both implements First, Second {
    first(): int { return 2; }
    second(): int { return 3; }
}
function combine<T>(first: (value: T) => int, second: (value: T) => int): (value: T) => int {
    return (value: T): int => first(value) + second(value);
}
function main(): void {
    const operation = combine((value: First): int => value.first(), (value: Second): int => value.second());
    arktest.assertEQ(operation(new Both()), 5);
}
