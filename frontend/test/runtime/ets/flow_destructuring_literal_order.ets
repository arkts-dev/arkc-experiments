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

class Cell {
    step: (n: int) => int = (n: int) => n;
}

function main(): void {
    let cell: Cell | undefined = undefined;
    let saved: Cell | undefined;
    [cell.step, saved] = [(n: int) => n + 1, cell = new Cell()];
    arktest.assertEQ(saved.step(3), 4);
    let width: short;
    let callback: (n: int) => int;
    [width, callback] = [1, (n) => n + 1];
    arktest.assertEQ(width, 1);
    arktest.assertEQ(callback(3), 4);
}
