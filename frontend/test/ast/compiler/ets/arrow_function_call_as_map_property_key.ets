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

const a: Map<number, string> = {
    [((): number => 2)()]: '1'
}

const b: Map<number, (x: string) => number> = {
    [(():number => +("foo"))()]: function (y: string): number {
        return y.length;
    },
    [(():number => +("bar"))()]: (y: string):number => y.length
};

/* @@? 17:5 Error Syntax error ESY0016: Unexpected token. */
/* @@? 21:5 Error Syntax error ESY0016: Unexpected token. */
/* @@? 21:34 Error Syntax error ESY0320: ArkTS does not support function expressions. Use an arrow function. */
/* @@? 24:5 Error Syntax error ESY0016: Unexpected token. */
