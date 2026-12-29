/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

function main(): void {
   let A: Array<number> = new Array<number>();
   let a: Number[][][];
   
   a = new Number[A.length + 2.][4.00][A.length + 3.0000];
   
   arktest.assertEQ(a.length, 2)
   arktest.assertEQ(a[1].length, 4)
   arktest.assertEQ(a[0][3].length, 3)
}

/* @@? 20:33 Error Syntax error ESY97506: Cannot allocate multiple array dimensions in one expression. */
