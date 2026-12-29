/**
 * Copyright (c) 2025 - 2026 Huawei Device Co., Ltd.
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

import { MyClass, MyInterface, WithStaticField, Explicit, WithParameter, Options } from "./extern_api";
function callMethod(my: MyClass): string { return my.foo(); }
function callInterface(my: MyInterface): void { my.foo(); }
let a = new WithStaticField();
let b = new Explicit();
let c = new WithParameter("test");
export interface DerivedOptions extends Options { other: int; }
function makeOptions(): Options { return { value: 7 }; }
