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

export class Reader {
    constructor fromNumber(x: int);
    overload constructor { fromNumber }
}

/* @@? 18:13 Error Syntax error ESY0121: Field type annotation expected. */
/* @@? 18:26 Error Syntax error ESY0228: Unexpected token, expected '('. */
/* @@? 18:39 Error Syntax error ESY0194: Parameter declaration should have an explicit type annotation. */
/* @@? 18:39 Error Syntax error ESY0229: Unexpected token, expected ',' or ')'. */
/* @@? 19:1 Error Syntax error ESY0331: Ambient functions, constructors, and methods cannot have bodies. Ambient modules and namespaces can contain only ambient declarations. */
/* @@? 19:1 Error Syntax error ESY0227: Unexpected token '}'. */
