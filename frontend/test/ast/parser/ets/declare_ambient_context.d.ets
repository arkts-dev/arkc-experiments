/*
* Copyright (c) 2025 Huawei Device Co., Ltd.
* Licensed under the Apache License, Version 2.0 (the "License");
* you may not use this file except in compliance with the License.
* You may obtain a copy of the License at
*
* http://www.apache.org/licenses/LICENSE-2.0
*
* Unless required by applicable low or agreed to in writing, software
* distributed under the License is distributed on an "AS IS" BASIS,
* WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
* See the License for the specific language governing permissions and
* limitations under the License.
*/

/* @@ top */declare namespace A {
    /* @@ nested */declare function foo(): void
}
export /* @@ first */declare /* @@ second */declare class B {
    /* @@ member */declare method(): void
}

/* @@@ top Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
/* @@@ nested Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
/* @@@ first Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
/* @@@ second Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
/* @@@ member Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
