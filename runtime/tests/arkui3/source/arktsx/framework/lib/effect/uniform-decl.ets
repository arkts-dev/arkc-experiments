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

export const UNIFORM_TIME: int = 0
export const UNIFORM_RESOLUTION: int = 1
export const UNIFORM_MOUSE: int = 2
export const UNIFORM_BACKGROUND: int = 3
export const UNIFORM_STATIC_FLOAT: int = 4
export const UNIFORM_CUSTOM_FLOAT: int = 5

export class UniformDecl {
    kind: number
    name: string
    value: number = 0.0

    constructor(kind: number, name: string) {
        this.kind = kind
        this.name = name
    }
}
