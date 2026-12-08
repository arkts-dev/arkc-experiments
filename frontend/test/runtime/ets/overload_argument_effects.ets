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

class Cell { value: int = 4; }
function done(ignored: Cell | undefined): int { return 1; }
function fromText(value: string, next: int): int { return 0; }
function fromInt(value: int, next: int): int { return value + next; }
overload take { fromText, fromInt }
function apply(): int {
    let saved: Cell | undefined = undefined;
    return take(done(saved = new Cell()), saved.value);
}
function main(): void { arktest.assertEQ(apply(), 5); }
