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

let effects = 0;
function first(): int { effects += 1; return 1; }
function second(): int { effects += 10; return 2; }
function main(): void {
    arktest.assertEQ((0.0 / 0.0) ? 1 : 2, 2);
    arktest.assertEQ((0.0f % 0.0f) ? first() : second(), 2);
    arktest.assertEQ(effects, 10);
    arktest.assertTrue(!(0.0 / 0.0));
    arktest.assertEQ((1.0 / 0.0) ? 1 : 2, 1);
    arktest.assertEQ((-1.0 / 0.0) ? 1 : 2, 1);
    arktest.assertEQ(0.0 ? 1 : 2, 2);
    arktest.assertEQ(-0.0 ? 1 : 2, 2);
    arktest.assertEQ(0n ? 1 : 2, 2);
    arktest.assertEQ(1n ? 1 : 2, 1);
}
