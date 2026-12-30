/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

function main() {
    let x1 = [1, "a"]
    let y1: [int, string] = /* @@ label */[/* @@ label1 */...x1]
    let x2 = [2, "b"]
    let y2: [boolean, int, string] = /* @@ label2 */[true, /* @@ label3 */...x2]
}


/* @@@ label Error Semantic error ESE0231: The initializer has 1 elements. The tuple requires 2. */
/* @@@ label1 Error Semantic error ESE0055: Cannot spread 'Array<Int|String>' into a tuple. */
/* @@@ label2 Error Semantic error ESE0231: The initializer has 2 elements. The tuple requires 3. */
/* @@@ label3 Error Semantic error ESE0055: Cannot spread 'Array<Int|String>' into a tuple. */