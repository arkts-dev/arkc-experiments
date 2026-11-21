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

class ReadonlyUnionAccess {
    value: int = 1;
    change(): void { this.value++; }
}
function field(): void {
    let view: Readonly<ReadonlyUnionAccess> | ReadonlyUnionAccess = new ReadonlyUnionAccess();
    view.value = 2;
}
function method(): void {
    let view: Readonly<ReadonlyUnionAccess> | ReadonlyUnionAccess = new ReadonlyUnionAccess();
    view.change();
}
function indexed(): void {
    let view: readonly Array<Number> | Array<Number> = new Array<Number>(1);
    view[0] = 2;
}

/* @@? 22:5 Error Semantic error ESE4002: Cannot assign to a readonly field value */
/* @@? 26:5 Error Semantic error ESE0027: Cannot call readonly type methods. */
/* @@? 30:5 Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
