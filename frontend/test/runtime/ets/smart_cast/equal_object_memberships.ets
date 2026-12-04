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

class Subject {}
interface LeftReader { left(): int; }
interface RightReader { right(): int; }

class Both extends Subject implements LeftReader, RightReader {
    left(): int { return 1; }
    right(): int { return 2; }
}

function sum<T extends Subject>(x: T, y: LeftReader | undefined): int {
    if (x instanceof RightReader && y !== undefined && x === y) {
        const left: LeftReader = x;
        const right: RightReader = y;
        return left.left() + right.right();
    }
    return 0;
}

function main() {
    const both = new Both();
    arktest.assertEQ(sum<Subject>(both, both), 3);
    arktest.assertEQ(sum<Subject>(both, new Both()), 0);
    arktest.assertEQ(sum<Subject>(both, undefined), 0);
}
