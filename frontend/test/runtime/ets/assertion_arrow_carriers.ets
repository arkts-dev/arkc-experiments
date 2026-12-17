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

type CarrierTuple = (...args: [string, int]) => string;
type CarrierEmpty = (value?: string, ...args: []) => string;
type CarrierLarge = (p0: string, p1: string, p2: string, p3: string, p4: string, p5: string, p6: string, p7: string, p8: string, p9: string, p10: string, p11: string, p12: string, p13: string, p14: string, p15: string, p16: string) => string;
function castTuple(value: Object): CarrierTuple { return value as CarrierTuple; }
function castEmpty(value: Object): CarrierEmpty { return value as CarrierEmpty; }
function castLarge(value: Object): CarrierLarge { return value as CarrierLarge; }
function main(): void {
    let tuple: CarrierTuple = (...args: [string, int]): string => args[0];
    arktest.assertEQ(castTuple(tuple)("tuple", 1), "tuple");
    let empty: CarrierEmpty = (value?: string, ...args: []): string => value === undefined ? "empty" : value;
    arktest.assertEQ(castEmpty(empty)(undefined), "empty");
    arktest.assertEQ(castEmpty(empty)(), "empty");
    arktest.assertEQ(castEmpty(empty)("present"), "present");
    arktest.assertEQ(empty.unsafeCall(), "empty");
    let large: CarrierLarge = (p0: string, p1: string, p2: string, p3: string, p4: string, p5: string, p6: string, p7: string, p8: string, p9: string, p10: string, p11: string, p12: string, p13: string, p14: string, p15: string, p16: string): string => p0;
    arktest.assertEQ(castLarge(large)("large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large", "large"), "large");
    let entered = 0;
    let wider = (...args: [string, int, boolean]): string => { entered++; return args[0]; };
    // A wider required domain cannot supply the narrower call. The carrier
    // assertion or its argument adapter must reject it before the source body.
    arktest.expectThrow(() => { castTuple(wider)("value", 1); }, (error) => error instanceof ClassCastError);
    arktest.assertEQ(entered, 0);
}
