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

//! DEFINE_FRONTEND_OPTIONS DEFAULT ARGS
//! RUN_FRONTEND options: "--ets-strings-concat=false"
//! CHECKER append-mode binary strings preserve checked operands
//! RUN entry: "ets_string_append_binary::main"

module ets_string_append_binary

let order = 0;
function mark(step: int): void { order = order * 10 + step; }

class Printed {
    override toString(): string {
        mark(3);
        return "left";
    }
}

function left(): Printed { mark(1); return new Printed(); }
function right(): string { mark(2); return "right"; }
function tail(): string { mark(4); return "tail"; }
function fail(): string { mark(2); throw new Error("right operand"); }

function joined(): string { return left() + right() + tail(); }
function failing(): string { return left() + fail(); }
function numeric(left: int, right: int, text: string): string { return left + right + text; }
function missing(value: string | undefined, text: string): string { return value + text; }
function nullable(value: string | null, text: string): string { return value + text; }

function main(): void {
    arktest.assertEQ(joined(), "leftrighttail");
    arktest.assertEQ(order, 1234);
    arktest.assertEQ(numeric(1, 2, "*"), "3*");
    arktest.assertEQ(missing(undefined, "!"), "undefined!");
    arktest.assertEQ(nullable(null, "!"), "null!");
    order = 0;
    try {
        failing();
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ((e as Error).message, "right operand");
    }
    arktest.assertEQ(order, 12);
}
