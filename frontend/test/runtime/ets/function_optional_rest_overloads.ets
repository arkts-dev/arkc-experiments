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

function pick(value: boolean): int { return 1; }
function pick(value: boolean, extra?: boolean): int { return 2; }
function pick(value?: boolean): int { return 3; }
function pick(...values: boolean[]): int { return 4; }

function defaults(value: boolean): int { return value ? 1 : 2; }
function defaults(value: boolean, extra: boolean = false): int { return extra ? 4 : 3; }
function defaults(value: boolean = true): int { return value ? 5 : 6; }
function defaults(...values: boolean[]): int { return 10 + values.length; }

function main(): void {
    arktest.assertEQ(pick(), 3);
    arktest.assertEQ(pick(undefined), 3);
    arktest.assertEQ(pick(true), 1);
    arktest.assertEQ(pick(true, false), 2);
    arktest.assertEQ(pick(true, undefined), 2);
    arktest.assertEQ(pick(true, false, true), 4);

    arktest.assertEQ(defaults(), 5);
    arktest.assertEQ(defaults(undefined), 5);
    arktest.assertEQ(defaults(true), 1);
    arktest.assertEQ(defaults(false), 2);
    arktest.assertEQ(defaults(true, false), 3);
    arktest.assertEQ(defaults(true, undefined), 3);
    arktest.assertEQ(defaults(true, true), 4);
    arktest.assertEQ(defaults(true, false, true), 13);
}
