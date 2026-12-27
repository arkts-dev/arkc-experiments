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

class Source {
    static evaluations: int = 0;

    static evaluate(): int {
        Source.evaluations++;
        return 41 + Source.evaluations;
    }

    static name(value: string): string { return value + "!"; }
}

enum Numbered: int {
    First = Source.evaluate(),
    Second = Numbered.First.valueOf() + 1,
}

enum Named: string { Greeting = Source.name("hello") }

enum Implicit { First = 1 + 1, Second, Third }

enum Tiny: byte { First = 60 + 50, Next }
enum Small: short { First = 25 * 100, Next }
enum Single: float { First = 8 / 2 }

enum SuccessorWidth: long {
    MaxInt = 2147483647,
    NextInt,
    FirstLong = 2147483648,
    NextLong,
}

enum LongBits: long {
    Value = 4294967296,
    Shifted = Value >> 2,
}

function take(value: int): int { return value; }

function main(): void {
    arktest.assertEQ(take(Numbered.First), 42);
    arktest.assertEQ(take(Numbered.Second), 43);
    arktest.assertEQ(take(Numbered.First), 42);
    arktest.assertEQ(Source.evaluations, 1);
    arktest.assertEQ(Named.Greeting.valueOf(), "hello!");
    arktest.assertEQ(Implicit.Third.valueOf(), 4);
    arktest.assertEQ(Tiny.Next.valueOf(), 111);
    arktest.assertEQ(Small.Next.valueOf(), 2501);
    arktest.assertEQ(Single.First.valueOf(), 4.0f);
    arktest.assertEQ(SuccessorWidth.NextInt.valueOf(), -2147483648 as long);
    arktest.assertEQ(SuccessorWidth.NextLong.valueOf(), 2147483649);
    arktest.assertEQ(LongBits.Shifted.valueOf(), 1073741824 as long);
}
