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

// move this test case to runtime test after the CTE is fixed
class A {
    A = 1;
    static readonly KEY = 0;
    static readonly KEY1 = 1;

    foo() {
        let tuple: [number, string] = [0, "a"];
        arktest.assertEQ(tuple[A.KEY], 0);
        arktest.assertEQ(tuple[A.KEY1], "a");
    }
}


/* @@? 24:9 Error Semantic error ESE0127: No matching call signature for assertEQ(tuple[A.KEY], Int) */
/* @@? 24:32 Error Semantic error ESE0199: Only constant expression allowed for element access on tuples. */
/* @@? 25:9 Error Semantic error ESE0127: No matching call signature for assertEQ(tuple[A.KEY1], String) */
/* @@? 25:32 Error Semantic error ESE0199: Only constant expression allowed for element access on tuples. */
