/**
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

module typed_closure_entries

class Maker {
    private static mix(bias: int, value: int): int { return bias + value; }

    make(offset: int): (value: int) => int {
        const adjust = (value: int): int => Maker.mix(offset, value);
        return (value: int): int => adjust(value) + 1;
    }
}

function packed(offset: int): (
    p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int,
    p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int, p16: int
) => int {
    return (p0, p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, p11, p12, p13, p14, p15, p16) =>
        offset + p0 + p8 + p16;
}

function main(): void {
    const maker = new Maker();
    const addTwo = maker.make(2);
    const addThree = maker.make(3);
    arktest.assertEQ(addTwo(4), 7);
    arktest.assertEQ(addThree(4), 8);
    arktest.assertEQ(addTwo(5), 8);
    arktest.assertEQ(packed(4)(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16), 28);
}
