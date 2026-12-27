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

module typed_string_interpolation

enum Command { Open = "fopen" }

function describe(command: Command): string {
    return command + "/" + `${command}` + "/" + command;
}

let order = 0;

function mark(digit: int): void { order = order * 10 + digit; }
function numberAt(digit: int): int { mark(digit); return 42; }

class Printed {
    private readonly digit: int;
    private readonly text: string;
    private readonly throws: boolean;

    constructor(digit: int, text: string, throws: boolean) {
        this.digit = digit;
        this.text = text;
        this.throws = throws;
    }

    override toString(): string {
        mark(this.digit);
        if (this.throws) { throw new Error("conversion"); }
        return this.text;
    }
}

function printed(digit: int, conversion: int, text: string, throws: boolean = false): Printed {
    mark(digit);
    return new Printed(conversion, text, throws);
}

function output(): string {
    return `start\n${printed(1, 2, "left")}${numberAt(3)}:${printed(4, 5, "right")}\tend`;
}

function rightNested(): string {
    return printed(1, 4, "left") + (printed(2, 3, "right") + "!");
}

function leftNested(): string {
    return printed(1, 3, "left") + `${numberAt(2)}` + printed(4, 5, "tail");
}

function groupedFragments(): string {
    return printed(1, 2, "left") + "α" + "β" + ("[" + printed(3, 4, "right")) + "]" + "!";
}

function firstConversionThrows(): string {
    return printed(1, 2, "", true) + "a" + ("b" + numberAt(3));
}

function fail(): never {
    mark(6);
    throw new Error("operand");
}

function conversionThrows(): string {
    return `${printed(1, 2, "", true)}${numberAt(3)}`;
}

function operandThrows(): string {
    return `${printed(4, 5, "before")}${fail()}${numberAt(7)}`;
}

function primitives(wide: long, flag: boolean, character: char): string {
    return `${wide}/${flag}/${character}`;
}

function expectFailure(action: () => string, message: string): void {
    try {
        action();
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ((e as Error).message, message);
    }
}

function main(): void {
    arktest.assertEQ(describe(Command.Open), "fopen/Open/fopen");
    arktest.assertEQ(output(), "start\nleft42:right\tend");
    arktest.assertEQ(order, 12345);
    arktest.assertEQ(primitives(1234567890123, true, c'Q'), "1234567890123/true/Q");
    const character: char = c'λ';
    arktest.assertEQ(`Hello ${c'\u0041'} World`, "Hello A World");
    arktest.assertEQ(`42/true/${character}`, primitives(42, true, character));
    arktest.assertEQ("from " + c'λ', "from λ");
    order = 0;
    arktest.assertEQ(rightNested(), "leftright!");
    arktest.assertEQ(order, 1234);
    order = 0;
    arktest.assertEQ(leftNested(), "left42tail");
    arktest.assertEQ(order, 12345);
    order = 0;
    arktest.assertEQ(groupedFragments(), "leftαβ[right]!");
    arktest.assertEQ(order, 1234);
    order = 0;
    expectFailure(firstConversionThrows, "conversion");
    arktest.assertEQ(order, 12);
    order = 0;
    expectFailure(conversionThrows, "conversion");
    arktest.assertEQ(order, 12);
    order = 0;
    expectFailure(operandThrows, "operand");
    arktest.assertEQ(order, 456);
}
