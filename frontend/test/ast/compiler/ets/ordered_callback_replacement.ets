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
function invoke(first: () => void, arg: Cell | undefined, last: () => int): int {
    first();
    return last();
}
function apply(): int {
    let saved: Cell | undefined = new Cell();
    return /* @@ call */invoke(() => {}, saved = undefined, /* @@ lambda */() => /* @@ replaced */saved.value);
}
function main(): void { apply(); }

/* @@@ call Error Semantic error ESE0127: No matching call signature for invoke((() => undefined), undefined, ...) */
/* @@@ lambda Error Semantic error ESE0046: Type '(() => *ERROR_TYPE*)' is not compatible with type '(() => Int)' at index 3 */
/* @@@ replaced Error Semantic error ESE0010: Value is possibly nullish. */
