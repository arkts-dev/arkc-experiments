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

interface Reader {
    read(value: int): int
    read(values: Array<int>): int
    read(values: Array<string>): string
}

class Batch {
    constructor(values: Array<int>) {}
    constructor(values: Array<string>) {}
}

/* @@? 19:5 Error Semantic error ESE0131: Another overload of 'read' has the same runtime parameter types. */
/* @@? 24:5 Error Semantic error ESE0131: Another overload of 'constructor' has the same runtime parameter types. */
