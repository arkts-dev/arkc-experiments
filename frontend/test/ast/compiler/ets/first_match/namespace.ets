/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

namespace Test {
    export function describe(x: int): string { return x.toString(); }
    export function describe(x: string): string { return x; }
    function hidden(x: int): string { return x.toString(); }
}

function main(): void {
    Test.describe(1);
    Test.describe("hello");
    Test.hidden(1);
}

/* @@? 25:10 Error Semantic error ESE0206: 'hidden' is not exported by 'Test'. */
