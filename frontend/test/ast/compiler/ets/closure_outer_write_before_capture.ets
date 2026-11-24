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

class Item { readNumber(): int { return 1; } }

function retain(f: () => int): () => int { return f; }
function read(value: Item | undefined): int {
    value = new Item();
    const f = /* @@ call */retain(() => /* @@ captured */value.readNumber());
    value = undefined;
    return /* @@ invalid */f();
}

/* @@@ captured Error Semantic error ESE0010: Value is possibly nullish. */
/* @@@ call Error Semantic error ESE0127: No matching call signature for retain(...) */

/* @@? 21:35 Error Semantic error ESE0046: Type '(() => *ERROR_TYPE*)' is not compatible with type '(() => Int)' at index 1 */
