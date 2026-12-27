/*
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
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

let receivers = 0;
let argumentsRead = 0;

class Box {
    prefix: string = "ab";

    read(value: string): string {
        return this.prefix + value;
    }
}

function box(present: boolean): Box | null {
    receivers++;
    return present ? new Box() : null;
}

function argument(): string {
    argumentsRead++;
    return "c";
}

function size(present: boolean, value: int = box(present)?.read(argument()).length ?? 0): int {
    return value;
}

function main(): void {
    arktest.assertEQ(size(false), 0);
    arktest.assertEQ(receivers, 1);
    arktest.assertEQ(argumentsRead, 0);
    arktest.assertEQ(size(true), 3);
    arktest.assertEQ(receivers, 2);
    arktest.assertEQ(argumentsRead, 1);
    arktest.assertEQ(size(true, 42), 42);
    arktest.assertEQ(receivers, 2);

    const nested = (present: boolean): int => box(present)?.read(argument()).length ?? 7;
    arktest.assertEQ(nested(false), 7);
    arktest.assertEQ(nested(true), 3);
    arktest.assertEQ(receivers, 4);
    arktest.assertEQ(argumentsRead, 2);
}
