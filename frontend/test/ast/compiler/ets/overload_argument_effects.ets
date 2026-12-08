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
function fromText(width: byte, value: string): int { return value.length + width; }
function fromInt(width: int, value: int): int { return width + value; }
overload take { fromText, fromInt }
function apply(): int {
    let saved: Cell | undefined = new Cell();
    const value = take(1, done(saved = undefined));
    return value + /* @@ replaced */saved.value;
}
function main(): void { apply(); }

/* @@@ replaced Error Semantic error ESE0010: Value is possibly nullish. */

function fromTextArray(values: Array<string>): int { return values.length; }
function fromIntArray(values: Array<int>): int { return values[0]; }
overload takeArray { fromTextArray, fromIntArray }

function applyArray(): int {
    let saved: Cell | undefined = new Cell();
    const value = takeArray([done(saved = undefined)]);
    return value + /* @@ replaced_in_array */saved.value;
}

/* @@@ replaced_in_array Error Semantic error ESE0010: Value is possibly nullish. */
