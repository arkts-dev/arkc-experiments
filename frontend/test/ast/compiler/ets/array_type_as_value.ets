/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

class A {a0 : number[] = []}

function main(){
    let v1 = [number[]]
    let v2 : A = {a0: number[]}
    if(Int[]){}
    while(number[]){}
    let v3 = int[] && true
    let v4 = long[] || false
}

/* @@? 19:21 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 20:29 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 21:11 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 22:17 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 23:5 Error Syntax error ESY0301: Expected a condition for 'while'. */
/* @@? 23:17 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 24:18 Error Syntax error ESY15348: An element access requires an index. */
