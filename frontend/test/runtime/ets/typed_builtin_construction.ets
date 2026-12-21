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

module typed_builtin_construction

let conversions = 0;
class Label {
    override toString(): string {
        conversions++;
        return "label";
    }
}

function text(value: Any): string { return new String(value); }
function textOfNumber(value: int): string { return new String(value); }
function copy(value: string): string { return new String(value); }
function boxedCharacters(chars: FixedArray<char>): string { return new String(chars); }
function primitiveCharacters(chars: ValueArray<char>): string { return new String(chars); }
function box(value: int): Int { return new Int(value); }
function list(): Array<int> { return new Array<int>(1, 2, 3); }
function empty(): Array<int> { return new Array<int>(); }

function main(): void {
    arktest.assertEQ(text(new Label()), "label");
    arktest.assertEQ(conversions, 1);
    arktest.assertEQ(textOfNumber(42), "42");
    arktest.assertEQ(text(undefined), "undefined");
    arktest.assertEQ(copy("text"), "text");

    const chars: FixedArray<char> = [c'a', c'b'];
    const values: ValueArray<char> = [c'x', c'y'];
    arktest.assertEQ(boxedCharacters(chars), "ab");
    arktest.assertEQ(primitiveCharacters(values), "xy");
    const holes: FixedArray<char | undefined> = new FixedArray<char | undefined>(1);
    // @SuppressWarnings("unchecked-cast")
    arktest.expectThrow(() => { boxedCharacters(holes as FixedArray<char>); });

    arktest.assertEQ(box(7), 7);
    arktest.assertEQ(list()[2], 3);
    arktest.assertEQ(empty().length, 0);
}
