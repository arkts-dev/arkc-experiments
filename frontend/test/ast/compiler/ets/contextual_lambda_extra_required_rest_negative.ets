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

function invokeRest(callback: (first: int, ...remaining: int[]) => int): int {
    return callback(2, 5);
}

function main(): void {
    // The declared callback can receive no remaining arguments; a second required parameter is incompatible.
    invokeRest(/* @@ argument */(first, second) => first + second);
}

/* @@@ argument Error Semantic error ESE639433: The lambda must match the parameter count and rest parameter of '((p1: Int, ...p2: Array<Int>) => Int)'. */
