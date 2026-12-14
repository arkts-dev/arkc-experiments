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


class A {
    a!: number
}

class B extends A {
}

let a : B = {}

/* @@? 24:13 Error Semantic error ESE0401: Non-optional property 'a' in super type 'A' of type 'B' is missing in object literal. */
/* @@? 18:5 Warning Warning W651699: Initialize this property explicitly instead of using '!'. */
