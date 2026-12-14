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
    readNumber(x: int): int;
    overload read { readNumber }
}

/* @@? 16:1 Error Semantic error ESE567795: Method 'readNumber' in Reader cannot overload property readNumber in Reader. */
/* @@? 18:14 Error Semantic error ESE0371: Cannot find type 'read'. */
/* @@? 18:19 Error Syntax error ESY0224: Identifier expected, got 'end of stream'. */
/* @@? 18:19 Error Syntax error ESY0228: Unexpected token, expected ','. */
/* @@? 18:21 Error Semantic error ESE0351: Variable 'readNumber' has already been declared. */
/* @@? 18:32 Error Syntax error ESY0138: Invalid Type. */
/* @@? 19:1 Error Syntax error ESY0227: Unexpected token '}'. */
