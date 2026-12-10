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


interface Entry<T> { value: T }
type MaybeEntry<T> = Entry<T> | undefined;
function second<T>(entry: MaybeEntry<T>, value: T): T { return value; }

function initialize(): string {
    let value: string | undefined = undefined;
    return second({value: (value = "ok")}, value);
}

function clear(): undefined {
    let value: string | undefined = "ok";
    return second({value: (value = undefined)}, value);
}

interface NumericEntry<T> { value: T; effect: string | undefined }
function readWidth<T>(entry: NumericEntry<T>, value: T): T { return entry.value; }

function numericWidth(): Any {
    let source: string | undefined = "ok";
    let narrow: short = 2;
    let other: byte = 3;
    return readWidth({value: 1, effect: (source = undefined)}, source === undefined ? narrow : other);
}

function conditionalNumericWidth(flag: boolean): Any {
    let source: string | undefined = "ok";
    let narrow: short = 2;
    let other: byte = 3;
    return readWidth(flag ? {value: 1, effect: (source = undefined)} : {value: 2, effect: (source = undefined)},
                     source === undefined ? narrow : other);
}

function nestedNumericWidth(flag: boolean, inside: boolean, narrow: short): short {
    return readWidth({value: flag ? (inside ? 3 : 4) : 5, effect: undefined}, narrow);
}

class Message { text: string = ""; }

function first<T>(value: T, example: T): T { return value; }
function secondMessage<T>(example: T, value: T): T { return value; }
function make<T = Message>(value: T): T { return value; }

function main(): void {
    arktest.assertEQ(first<Message>({text: "explicit"}, new Message()).text, "explicit");
    arktest.assertEQ(secondMessage(new Message(), {text: "earlier"}).text, "earlier");
    arktest.assertEQ(make({text: "default"}).text, "default");
    arktest.assertEQ(initialize(), "ok");
    arktest.assertEQ(clear(), undefined);
    const width = numericWidth();
    const yes = conditionalNumericWidth(true);
    const no = conditionalNumericWidth(false);
    arktest.assertTrue(width instanceof Short);
    arktest.assertEQ(width as Short, 1);
    arktest.assertTrue(yes instanceof Short);
    arktest.assertTrue(no instanceof Short);
    arktest.assertEQ(yes as Short, 1);
    arktest.assertEQ(no as Short, 2);
    arktest.assertEQ(nestedNumericWidth(true, true, 6), 3);
    arktest.assertEQ(nestedNumericWidth(true, false, 6), 4);
    arktest.assertEQ(nestedNumericWidth(false, false, 6), 5);
}
