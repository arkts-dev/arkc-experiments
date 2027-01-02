/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

@interface Anno {
    a: string
    b: int
}

@Anno({a: /* @@ first */1 as string, b: /* @@ second */1 as A})
class Target {}

/* @@@ first Error Semantic error ESE0326: Cannot cast type 'Int' to 'String' */
/* @@@ first Error Semantic error ESE0012: An annotation value must be a compile-time constant. */
/* @@@ second Error Semantic error ESE0326: Cannot cast type 'Int' to 'A' */
/* @@@ second Error Semantic error ESE0318: Type 'A' is not assignable to type 'Int'. */
/* @@@ second Error Semantic error ESE0012: An annotation value must be a compile-time constant. */
