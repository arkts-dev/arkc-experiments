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

// Wide frames and nested body checks preserve earlier initialization facts.
class Item {
    private value: int;
    constructor(value: int) { this.value = value; }
    read(): int { return this.value; }
}
const first = new Item(7);
const second = new Item(11);
const third = new Item(13);
function wide(): int {
    let local0: Item; let local1: Item; let local2: Item; let local3: Item;
    let local4: Item; let local5: Item; let local6: Item; let local7: Item;
    let local8: Item; let local9: Item; let local10: Item; let local11: Item;
    let local12: Item; let local13: Item; let local14: Item; let local15: Item;
    let local16: Item; let local17: Item; let local18: Item; let local19: Item;
    let local20: Item; let local21: Item; let local22: Item; let local23: Item;
    let local24: Item; let local25: Item; let local26: Item; let local27: Item;
    let local28: Item; let local29: Item; let local30: Item; let local31: Item;
    let local32: Item; let local33: Item; let local34: Item; let local35: Item;
    let local36: Item; let local37: Item; let local38: Item; let local39: Item;
    let local40: Item; let local41: Item; let local42: Item; let local43: Item;
    let local44: Item; let local45: Item; let local46: Item; let local47: Item;
    let local48: Item; let local49: Item; let local50: Item; let local51: Item;
    let local52: Item; let local53: Item; let local54: Item; let local55: Item;
    let local56: Item; let local57: Item; let local58: Item; let local59: Item;
    let local60: Item; let local61: Item; let local62: Item;
    return first.read() + second.read() + third.read();
}
function nested(): int {
    const captured = third;
    const read = (): int => {
        let local0: Item; let local1: Item; let local2: Item; let local3: Item;
        let local4: Item; let local5: Item; let local6: Item; let local7: Item;
        let local8: Item; let local9: Item; let local10: Item; let local11: Item;
        let local12: Item; let local13: Item; let local14: Item; let local15: Item;
        let local16: Item; let local17: Item; let local18: Item; let local19: Item;
        let local20: Item; let local21: Item; let local22: Item; let local23: Item;
        let local24: Item; let local25: Item; let local26: Item; let local27: Item;
        let local28: Item; let local29: Item; let local30: Item; let local31: Item;
        let local32: Item; let local33: Item; let local34: Item; let local35: Item;
        let local36: Item; let local37: Item; let local38: Item; let local39: Item;
        let local40: Item; let local41: Item; let local42: Item; let local43: Item;
        let local44: Item; let local45: Item; let local46: Item; let local47: Item;
        let local48: Item; let local49: Item; let local50: Item; let local51: Item;
        let local52: Item; let local53: Item; let local54: Item; let local55: Item;
        let local56: Item; let local57: Item; let local58: Item; let local59: Item;
        let local60: Item; let local61: Item;
        return captured.read();
    };
    return read() + third.read();
}
function main() {
    arktest.assertEQ(wide(), 31);
    arktest.assertEQ(nested(), 26);
}
