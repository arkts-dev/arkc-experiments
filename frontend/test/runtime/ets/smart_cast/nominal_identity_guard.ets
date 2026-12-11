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

class Text {
    length(): int { return 7; }
}

function read(left: Object, right: Text): int {
    if (left === right) { return left.length(); }
    return 0;
}

function main(): void {
    const word = new Text();
    arktest.assertEQ(read(word, word), 7);
    arktest.assertEQ(read(new Text(), word), 0);
}
