/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

//arkts-no-ctor-signatures-iface

interface I {
    new (s: string): I
}

function fn(i: I) {
    return new i("hello")
}

/* @@? 19:5 Error Syntax error ESY81515: Interfaces cannot declare constructor signatures. */
/* @@? 19:5 Error Syntax error ESY0224: Expected an identifier, got 'new'. */
/* @@? 19:10 Error Semantic error ESE0371: Cannot find type 's'. */
/* @@? 19:11 Error Syntax error ESY0228: Expected ','. */
/* @@? 23:16 Error Semantic error ESE936923: 'i' names a value and cannot be used as a type. */
