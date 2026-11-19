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

interface LiteralCarrierValue<T> {
    item: T;
    readonly tag: T;
}

type LiteralCarrierAlias<T> = LiteralCarrierValue<T>;

function readCarrier<T>(value: LiteralCarrierValue<T>): T {
    return value.item;
}

function main(): void {
    let text: LiteralCarrierAlias<string> = {item: "first", tag: "text"};
    let numeric: LiteralCarrierValue<int> = {item: 7, tag: 9};
    text.item = "second";
    numeric.item = 11;
    arktest.assertEQ(readCarrier(text), "second");
    arktest.assertEQ(readCarrier(numeric), 11);
    arktest.assertEQ(text.tag, "text");
    arktest.assertEQ(numeric.tag, 9);
}
