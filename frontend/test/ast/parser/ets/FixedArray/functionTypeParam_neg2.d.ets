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

class Environment {
    static foo1(prps: {key:string}[]):void;
    static foo2(props1: {key:string}[], props2: int):void;
    static foo3(props1: , props2: int):void;
    static foo4(props:FixedArray<int>):void;
    static foo5(x: <<k*, y::::, z:()()---,):void;
    static foo6(x: <<k*,):void;
    static foo7(props1: {key:string, value:int}[], props2: FixedArray<int>): void;
}


/* @@? 17:23 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 18:25 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 19:25 Error Syntax error ESY0138: Expected a type. */
/* @@? 21:37 Error Syntax error ESY0230: Expected '=>', got '('. */
/* @@? 21:20 Error Syntax error ESY0138: Expected a type. */
/* @@? 21:28 Error Syntax error ESY0138: Expected a type. */
/* @@? 22:20 Error Syntax error ESY0138: Expected a type. */
/* @@? 23:25 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 23:36 Error Syntax error ESY0227: Unexpected token ','. */