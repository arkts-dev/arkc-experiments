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

class RefineReadonlyBase { field: int = 1; }
class RefineReadonlyChild extends RefineReadonlyBase {}
function write(value: Readonly<RefineReadonlyBase>): void {
    if (value instanceof RefineReadonlyChild) { /* @@ readonly */value.field = 2; }
}
/* @@@ readonly Error Semantic error ESE4002: Cannot assign to a readonly field field */
/* @@@ readonly Error Semantic error ESE0338: The 'Readonly' property cannot be reassigned. */
function writeBound<T extends Readonly<RefineReadonlyBase>>(value: T): void {
    if (value instanceof RefineReadonlyChild) { /* @@ bound */value.field = 2; }
}
/* @@@ bound Error Semantic error ESE4002: Cannot assign to a readonly field field */
/* @@@ bound Error Semantic error ESE0338: The 'Readonly' property cannot be reassigned. */
