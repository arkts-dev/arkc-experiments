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

class ArrowHolder {
    callback: (value: int) => int;
    constructor(callback: (value: int) => int) { this.callback = callback; }
    get action(): (value: int) => int { return this.callback; }
}
function retain(callback: (value: int) => int): (value: int) => int {
    return callback;
}
function main(): void {
    let offset = 3;
    let callback: (value: int) => int = (value: int): int => value + offset;
    let holder = new ArrowHolder(retain(callback));
    arktest.assertEQ(holder.action(4), 7);
    let functions: Array<(value: int) => int> = [retain(holder.action)];
    arktest.assertEQ(functions[0](5), 8);
    offset = 10;
    arktest.assertEQ(functions[0](5), 15);
}
