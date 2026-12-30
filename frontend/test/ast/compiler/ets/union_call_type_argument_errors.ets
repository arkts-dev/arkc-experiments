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

class A { f<T>(value: T): T { return value; } }
class B { f<U>(value: U): U { return value; } }
function unknown(value: A | B): Any { return /* @@ call */value.f</* @@ type */Missing>(1); }

/* @@@ call Error Semantic error ESE0244: The member must have the same type in every member of the union. */
/* @@@ type Error Semantic error ESE0371: Cannot find type 'Missing'. */
