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

class A {
    protected static _val: number = 0;
    protected static get val(): number { return A._val; }
    protected static set val(i: number) {
        A._val = i
    }
}

function main(): void {
    let j: number = A.val
    A.val = 1
}


/* @@? 25:23 Error Semantic error ESE0139: Signature 'val(): Double' is not accessible here. */
/* @@? 26:7 Error Semantic error ESE0139: Signature 'val(i: Double): undefined' is not accessible here. */
