/*
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

type HandlerMap = Map<int, (param: Number) => string>

function main(): void {
    let handlerMap: HandlerMap = {
        2: (param: Number):string => { return "1" },
    }

    handlerMap.set(2, 1)
}

/* @@? 23:5 Error Semantic error ESE0127: No matching call signature for set(Int, Int) */
/* @@? 23:23 Error Semantic error ESE0046: Type 'Int' is not compatible with type '((p1: Double) => String)' at index 2 */
