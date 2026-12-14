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

function stop(): never { throw new Error("stop"); }
function plain(): int { return 2; }
function read(): int {
    try {
        const first = stop(), second = plain();
        {
            const invalid: int = /* @@ dead_source */"bad";
        }
    } catch (error) { return 1; }
    return 0;
}
/* @@@ dead_source Error Semantic error ESE0318: Type 'String' cannot be assigned to type 'Int' */
