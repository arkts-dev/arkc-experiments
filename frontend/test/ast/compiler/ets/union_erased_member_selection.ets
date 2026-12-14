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

interface First {}
interface Second {}
class Other implements First {}
class Special implements First, Second {}
interface I<T extends First> { read(value: T): int; }
interface J<T extends Second> { read(value: T): int; }
class Both implements I<Other>, J<Special> {
    read(value: Other): int { return 11; }
    read(value: Special): int { return 22; }
}
function read(value: I<Special> | J<Special>, argument: Special): int {
    return /* @@ dispatch */value.read(argument);
}
function readReverse(value: J<Special> | I<Special>, argument: Special): int {
    return /* @@ reverse */value.read(argument);
}

/* @@@ dispatch Error Semantic error ESE1010340: Cannot resolve access to 'read' for receiver type 'I<Special>|J<Special>'. */
/* @@@ reverse Error Semantic error ESE1010340: Cannot resolve access to 'read' for receiver type 'J<Special>|I<Special>'. */

/* @@@ dispatch Warning Warning W6529: Narrow the union receiver before calling this method. */
/* @@@ reverse Warning Warning W6529: Narrow the union receiver before calling this method. */
