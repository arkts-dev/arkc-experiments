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

class A { private f(cb: (x: string) => string): int { return cb("a").length; } }
class B { f(cb: (x: string) => string): int { return cb("a").length; } }
function invalid(value: A | B): int { return /* @@ call */value.f(x => x); }

/* @@@ call Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ call Error Semantic error ESE0127: No matching call signature for f(((p1: String) => String)) */
/* @@@ call Error Semantic error ESE0139: Signature f(cb: ((p1: String) => String)): Int is not visible here. */
