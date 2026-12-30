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

while (null) export function foo() {}


/* @@? 16:14 Error Syntax error ESY0300: Expected a loop body for 'while'. */
/* @@? 16:14 Error Syntax error ESY0227: Unexpected token 'export'. */
/* @@? 16:14 Error Semantic error ESE71336: Exported function 'foo' requires a type annotation. */
