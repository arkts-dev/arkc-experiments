/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

enum LongEnum:long {
     Neg = -0x1_1111_1111,
     Pos = 0x1_1111_1111,
     Min = -923372036854775808,
     Max = 923372036854775808
}

enum DoubleEnum:double{
     Neg = -3.141592653589,
     Pos =  3.141592653589,
     Min = -2.718281828459,
     Max =  1.61803398875
}

function main() : void {
     let l = +LongEnum.Neg
     arktest.assertEQ(+LongEnum.Min,LongEnum.Min.valueOf())
     arktest.assertEQ(+LongEnum.Max,LongEnum.Max.valueOf())
     arktest.assertEQ(+LongEnum.Neg,LongEnum.Neg.valueOf())
     arktest.assertEQ(+LongEnum.Pos,LongEnum.Pos.valueOf())
     let x = +DoubleEnum.Neg
     arktest.assertEQ(+DoubleEnum.Min,DoubleEnum.Min.valueOf())
     arktest.assertEQ(+DoubleEnum.Max,DoubleEnum.Max.valueOf())
     arktest.assertEQ(+DoubleEnum.Neg,DoubleEnum.Neg.valueOf())
     arktest.assertEQ(+DoubleEnum.Pos,DoubleEnum.Pos.valueOf())
}