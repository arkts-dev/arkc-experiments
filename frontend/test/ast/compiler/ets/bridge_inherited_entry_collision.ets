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

class A {}
class B extends A {}
class C extends B {}
class OtherInput extends A {}
class DerivedInput extends B {}
interface Input<T> { read(value: T): int; }
interface Other<T> { read(value: T): int { return 22; } }
class Parent<T extends A> implements Input<T> { read(value: T): int { return 11; } }
class Combined extends Parent<A> implements Other<OtherInput> {}

/* @@? 24:7 Error Semantic error ESE293851: Bridge for member 'read' conflicts with a member of 'Parent<A>'. */
