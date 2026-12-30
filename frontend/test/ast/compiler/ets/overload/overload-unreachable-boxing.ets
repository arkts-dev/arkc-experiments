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

function foo1(a: Double) {}
function foo1(a: double) {}
function foo2(a: Int) {}
function foo2(a: int) {}
function foo3(a: Boolean) {}
function foo3(a: boolean) {}

/* @@? 17:1 Error Semantic error ESE0130: Another overload of 'foo1' has the same parameter types. */
/* @@? 19:1 Error Semantic error ESE0130: Another overload of 'foo2' has the same parameter types. */
/* @@? 21:1 Error Semantic error ESE0130: Another overload of 'foo3' has the same parameter types. */
