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

class C {
    /* @@ ctor */declare constructor() {}
    /* @@ field */declare value: int = 0;
}

/* @@@ ctor Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */
/* @@@ field Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */

native /* @@ native_func */declare function f(): void;

/* @@@ native_func Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */

class WithIndex {
    /* @@ index */declare [key: string]: int;
}

@interface WithProperty {
    /* @@ property */declare name: string;
}

function parameter(/* @@ param */declare x: int): void {}

/* @@@ index Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */
/* @@@ property Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */
/* @@@ param Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */
