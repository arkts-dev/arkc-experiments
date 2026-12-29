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

function foo1(f: () => void) {
    try {

    } catch (e) {
        arktest.assertTrue(false, "expected}
}

class A {}

function foo2(let f = ((x:A {}

function foo3() {
    foo2(() => {}});
    foo2(() => {});
}


/* @@? 20:35 Error Syntax error ESY0265: Newline is not allowed in strings */
/* @@? 21:1 Error Syntax error ESY0229: Unexpected token, expected ',' or ')'. */
/* @@? 23:1 Error Syntax error ESY0040: Illegal start of CLASS expression. */
/* @@? 25:1 Error Syntax error ESY0135: Nested functions are not allowed. */
/* @@? 25:15 Error Syntax error ESY0112: Unexpected token, expected an identifier. */
/* @@? 25:15 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 25:15 Error Syntax error ESY0229: Unexpected token, expected ',' or ')'. */
/* @@? 25:15 Error Syntax error ESY0230: Expected '{', got 'let'. */
/* @@? 25:19 Error Semantic error ESE0351: Variable 'f' has already been declared. */
/* @@? 25:23 Error Semantic error ESE0143: Unresolved reference x */
/* @@? 25:26 Error Syntax error ESY0228: Unexpected token, expected ')'. */
/* @@? 25:27 Error Syntax error ESY0228: Unexpected token, expected ')'. */
/* @@? 25:29 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 27:1 Error Syntax error ESY0135: Nested functions are not allowed. */
/* @@? 28:18 Error Syntax error ESY0229: Unexpected token, expected ',' or ')'. */
/* @@? 28:19 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 29:5 Error Semantic error ESE0143: Unresolved reference foo2 */
