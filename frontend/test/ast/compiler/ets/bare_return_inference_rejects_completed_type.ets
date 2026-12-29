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

function needArray<T>(action: () => Array<T>, seed: T): Array<T> { return action(); }
function main(): void {
    /* @@ call */needArray(() => { /* @@ result */return; }, 1);
}

/* @@@ result Error Semantic error ESE0032: Missing return value. */
/* @@? 18:28 Error Semantic error ESE0046: Type '(() => undefined)' is not compatible with type '(() => Array<Int>)' at index 1 */
