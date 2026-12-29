/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

/*---
desc: An integer literal outside int range selects long for the whole enumeration.
---*/

enum Wide { First = 0x7FFF_FFFF_1 }
enum Mixed { A = 10, B = 0x7FFF_FFFF_1 }
enum ExplicitValue { First = 5 as long }

function main(): void {
    let high: long = Wide.First.valueOf()
    arktest.assertEQ(high, 0x7FFF_FFFF_1)
    arktest.assertEQ(Mixed.A.valueOf(), 10 as long)
    arktest.assertEQ(Mixed.B.valueOf(), high)
    arktest.assertEQ(ExplicitValue.First.valueOf(), 5 as long)
}
