/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

let a = 5;
let b = 10;

let x = new int[10](0);
let y = new int[a][b];
let z = new int[a][b][a + b];

/* @@? 20:19 Error Syntax error ESY97506: Cannot allocate multiple array dimensions in one expression. */
/* @@? 21:19 Error Syntax error ESY97506: Cannot allocate multiple array dimensions in one expression. */