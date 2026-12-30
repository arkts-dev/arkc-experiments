/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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
    let preA : a;

    type a = Double;

    let a : a;

    a = 1.1;
}

function foo(){

    switch (1) {
        case 0:     
            type dsa = Double;
            let dsa : dsa;
            break
        case 1:
            let asd: asd;
            break
        default :
            type asd = number;
    }

    {
        let asd : asd;
        type asd = number;
        type dsa = Double;
        let dsa : dsa;
    }

    while (true) {
        let asd : asd;
        type asd = Object;
        type dsa = Double;
        let dsa : dsa;
        break;
    }

    for (let k: int = 0; k < 10; k++) {
        let asd : asd;
        type asd = Double;

        type dsa = Double;
        let dsa : dsa;
    }

    try {
        let asd : asd;
        type asd = Double;

        type dsa = Double;
        let dsa : dsa;
    } catch (e){
        let asd : asd;
        type asd = Double;

        type dsa = Double;
        let dsa : dsa;
    }

}

 
/* @@? 17:16 Error Semantic error ESE936923: 'a' names a value and cannot be used as a type. */
/* @@? 19:5 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 21:13 Error Semantic error ESE936923: 'a' names a value and cannot be used as a type. */
/* @@? 30:13 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 31:23 Error Semantic error ESE936923: 'dsa' names a value and cannot be used as a type. */
/* @@? 34:22 Error Semantic error ESE936923: 'asd' names a value and cannot be used as a type. */
/* @@? 37:13 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 41:19 Error Semantic error ESE936923: 'asd' names a value and cannot be used as a type. */
/* @@? 42:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 43:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 44:19 Error Semantic error ESE936923: 'dsa' names a value and cannot be used as a type. */
/* @@? 48:19 Error Semantic error ESE936923: 'asd' names a value and cannot be used as a type. */
/* @@? 49:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 50:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 51:19 Error Semantic error ESE936923: 'dsa' names a value and cannot be used as a type. */
/* @@? 56:19 Error Semantic error ESE936923: 'asd' names a value and cannot be used as a type. */
/* @@? 57:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 59:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 60:19 Error Semantic error ESE936923: 'dsa' names a value and cannot be used as a type. */
/* @@? 64:19 Error Semantic error ESE936923: 'asd' names a value and cannot be used as a type. */
/* @@? 65:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 67:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 68:19 Error Semantic error ESE936923: 'dsa' names a value and cannot be used as a type. */
/* @@? 70:19 Error Semantic error ESE936923: 'asd' names a value and cannot be used as a type. */
/* @@? 71:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 73:9 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 74:19 Error Semantic error ESE936923: 'dsa' names a value and cannot be used as a type. */
