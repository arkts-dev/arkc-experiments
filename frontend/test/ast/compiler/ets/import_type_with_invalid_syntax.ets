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

import type * /* @@ label1 */from './export_type.ets'

// A malformed namespace import introduces no local bindings.
let a = new /* @@ label2 */A();
class C implements /* @@ label3 */B {}
let c = new C()


/* @@@ label1 Error Syntax error ESY0228: Unexpected token, expected 'as'. */
/* @@@ label2 Error Semantic error ESE0371: Cannot find type 'A'. */
/* @@@ label3 Error Semantic error ESE0371: Cannot find type 'B'. */
/* @@@ label3 Error Semantic error ESE0179: Interface expected here. */
