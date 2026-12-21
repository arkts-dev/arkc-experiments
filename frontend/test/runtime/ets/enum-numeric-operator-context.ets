/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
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

enum Color { Red=3, Green=45, Blue=2  }
let i : int = 3 + Color.Green;
arktest.assertEQ(i, 48)

function checkIndex(color: Color): void {
    const slots: FixedArray<int> = [3, 5, 7];
    arktest.assertEQ(-color, -2);
    arktest.assertEQ(slots[color], 7);
    const filled = new FixedArray<int>(color, 42);
    arktest.assertEQ(filled.length, 2);
    arktest.assertEQ(filled[1], 42);
}

checkIndex(Color.Blue);
