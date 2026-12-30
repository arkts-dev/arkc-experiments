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

function main() {
    let foo = <T>(p: T): NonNullable<<<<<<<<<<<<<<<<<<<<<<<<<<<T> =>p;
}


/* @@? 17:15 Error Syntax error ESY12842: ArkTS does not support generic lambdas. */
/* @@? 17:38 Error Syntax error ESY0138: Expected a type. */
/* @@? 17:67 Error Syntax error ESY0227: Unexpected token '=>'. */
/* @@? 17:69 Error Syntax error ESY0227: Unexpected token 'p'. */
/* @@? 17:69 Error Semantic error ESE0143: Cannot resolve name 'p'. */
