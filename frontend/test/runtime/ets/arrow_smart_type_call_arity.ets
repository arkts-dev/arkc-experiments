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

function main(): void {
    let value: (x: int, y: int) => int = (x: int): int => x;
    arktest.assertEQ(value(7), 7);
    const alias = value;
    arktest.assertEQ(alias(8), 8);
    let nullable: ((x: int, y: int) => int) | undefined = (x: int): int => x;
    if (nullable !== undefined) { arktest.assertEQ(nullable(9), 9); }
}
