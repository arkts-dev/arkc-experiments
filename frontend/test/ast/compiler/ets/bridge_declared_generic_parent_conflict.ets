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
class OtherInput extends A {}
interface Input<T> { read(value: T): int; }
interface Other<T> { read(value: T): int { return 22; } }
declare class Parent<U extends A> implements Input<U> { read(value: U): int; }
// The inherited implementation accepts B, not every value of its bound A.
class /* @@ conflict */Combined extends Parent<B> implements Other<OtherInput> {}

/* @@@ conflict Error Semantic error ESE293851: Bridge for member 'read' conflicts with a member of 'Parent<B>'. */
