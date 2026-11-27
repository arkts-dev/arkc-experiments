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

interface Entry { read(value: string): int }
class Parent {
    read(value: Object): int { return 1; }
    /* @@ shadowed */read(value: string): int { return 2; }
}
class /* @@ implementation */Reader extends Parent implements Entry {}

/* @@@ implementation Error Semantic error ESE293852: Ambiguous implementation of member 'read' in 'Reader'. */
/* @@@ shadowed Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(value: String) => Int' will never be selected for a call, as the preceding entity with the signature '(value: Object) => Int' prevails. */
