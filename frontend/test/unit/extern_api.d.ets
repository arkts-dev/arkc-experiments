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

export class MyClass {
    foo(arg?: int): string;
}
export class WithStaticField { static x: double; constructor(); }
export class Explicit { constructor(); }
export class WithParameter { constructor(x: string); }
export interface MyInterface { foo(arg?: int): void; }
export interface Options { value: int; }
