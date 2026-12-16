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

function zeroArgumentCast(value: Any): () => void { return value as () => void; }
function main(): void {
    let entered = 0;
    const rest = (...tail: string[]): void => {
        arktest.assertEQ(tail.length, 0);
        entered++;
    };
    arktest.expectThrow(() => { zeroArgumentCast(rest); }, (error: Error) => error instanceof ClassCastError);
    rest();
    arktest.assertEQ(entered, 1);
    const requiredHead = (head: string, ...tail: string[]): void => {};
    arktest.expectThrow(() => { zeroArgumentCast(requiredHead); }, (error: Error) => error instanceof ClassCastError);
}
