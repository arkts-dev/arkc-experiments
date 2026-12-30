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

namespace Names {
    export type Id<X> = X
    export type Direct = Id<Direct>
    export type Qualified = Names.Id<Qualified>
    export type Both = Names.Id<Names.Both>
    export type Mixed = Array<Mixed> | Names.Mixed
}

/* @@? 18:5 Error Semantic error ESE0311: A type alias cannot depend on itself. */
/* @@? 19:5 Error Semantic error ESE0311: A type alias cannot depend on itself. */
/* @@? 20:5 Error Semantic error ESE0311: A type alias cannot depend on itself. */
/* @@? 21:5 Error Semantic error ESE0311: A type alias cannot depend on itself. */
