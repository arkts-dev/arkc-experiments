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

function sum(prefix: int, ...values: [number, number]): number {
    return prefix + values[0] + values[1];
}

class TupleConstructor {
    readonly total: number;
    constructor(prefix: int, ...values: [number, number]) {
        this.total = prefix + values[0] + values[1];
    }
}

type FixedTupleArrow = (text: string, value: int) => string;
type RestTupleArrow = (...values: [string, int]) => string;

class TupleArrowHolder {
    readonly callback: FixedTupleArrow;
    constructor(callback: FixedTupleArrow) {
        this.callback = callback;
    }
}

function fixedTupleBoundary(callback: FixedTupleArrow): FixedTupleArrow {
    arktest.assertEQ(callback("argument", 7), "argument7");
    return callback;
}

function restTupleBoundary(callback: RestTupleArrow): RestTupleArrow {
    arktest.assertEQ(callback("reverse", 8), "reverse8");
    return callback;
}

function main(): void {
    arktest.assertEQ(sum(1, 2, 3), 6);
    arktest.assertEQ(new TupleConstructor(4, 5, 6).total, 15);
    let rest: (...values: [string, int]) => string = (...values: [string, int]): string => {
        return values[0] + values[1].toString();
    };
    arktest.assertEQ(rest("value", 3), "value3");
    let tuple: [string, int] = ["spread", 4];
    arktest.assertEQ(rest(...tuple), "spread4");
    let fixed: FixedTupleArrow = (text: string, value: int): string => rest(text, value);
    arktest.assertEQ(fixed("fixed", 5), "fixed5");
    const fromFixed: RestTupleArrow = (...values) => fixed(values[0], values[1]);
    arktest.assertEQ(fromFixed("rest", 6), "rest6");
    const returned = fixedTupleBoundary(fixed);
    arktest.assertEQ(returned("return", 9), "return9");
    arktest.assertTrue(returned === fixed);
    const holder = new TupleArrowHolder(fixed);
    arktest.assertEQ(holder.callback("field", 10), "field10");
    arktest.assertTrue(holder.callback === fixed);
    arktest.assertEQ(restTupleBoundary(fromFixed)("back", 11), "back11");
}
