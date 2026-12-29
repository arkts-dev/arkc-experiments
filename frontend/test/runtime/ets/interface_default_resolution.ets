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

class Token {}
interface Overloaded {
    read(value: Token): int { return 1; }
    read(value: Object): int { return 2; }
}
class Reader implements Overloaded {}
function read(value: Overloaded): int { return value.read(new Token()); }

export interface Base { value(): int; }
export interface LeftEntry extends Base { value(): int { return 3; } }
export interface RightEntry extends Base { value(): int { return 4; } }
// Declaring this interface does not promise that a field-only literal can
// implement it. An unused exported declaration must not create an invalid class.
export interface NeedsOverride extends LeftEntry, RightEntry {}
class ExplicitReader implements NeedsOverride { value(): int { return 5; } }

interface First { value(): int { return 10; } }
interface Second { value(): int { return 20; } }
class Both implements First, Second {}
function first(x: First): int { return x.value(); }
function second(x: Second): int { return x.value(); }

interface Callback { run: () => int }
function answer(): int { return 42; }

function main() {
    const both = new Both();
    arktest.assertEQ(first(both), 10);
    arktest.assertEQ(second(both), 20);
    arktest.assertEQ(read(new Reader()), 1);
    const literal: Overloaded = {};
    arktest.assertEQ(read(literal), 1);
    arktest.assertEQ(new ExplicitReader().value(), 5);
    const explicit: NeedsOverride = { value(): int { return 6; } };
    arktest.assertEQ(explicit.value(), 6);
    const callback: Callback = { run: answer };
    arktest.assertEQ(callback.run(), 42);
    const selected: Callback | LeftEntry = {};
    arktest.assertEQ((selected as LeftEntry).value(), 3);
}
