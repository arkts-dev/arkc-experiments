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

let order = 0;
function selected(): (value: string) => string {
    order = order * 10 + 1;
    return (value: string): string => value;
}
function input(): string { order = order * 10 + 2; return "value"; }
function throughBound<T extends (value: string) => string>(value: T): string { return value("bound"); }
function empty(): void { order = order * 10 + 3; }
function main(): void {
    arktest.assertEQ(selected()(input()), "value");
    arktest.assertEQ(order, 12);
    arktest.assertEQ(throughBound<(value: string) => string>((value: string): string => value), "bound");
    let consume = (value: undefined): string => "void";
    arktest.assertEQ(consume(empty()), "void");
    arktest.assertEQ(order, 123);
}
