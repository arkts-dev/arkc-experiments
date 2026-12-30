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

class A {}

set a(this: A, ...args:number[]){}
set b(this: A, args ?: number) {}

/* @@? 18:16 Error Syntax error ESY36775: A setter cannot have a rest parameter. */
/* @@? 19:16 Error Syntax error ESY13534: A setter parameter cannot be optional. */
