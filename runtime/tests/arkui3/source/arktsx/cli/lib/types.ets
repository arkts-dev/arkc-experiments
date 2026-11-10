/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

export enum ArgType {
    FLAG,
    STRING,
    INT,
    FLOAT
}

export class OptionDef {
    readonly name: string
    readonly shortName: string
    readonly type: ArgType
    readonly description: string
    readonly defaultValue: string
    readonly hasDefault: boolean
    readonly required: boolean

    constructor(
        name: string,
        shortName: string,
        type: ArgType,
        description: string,
        defaultValue: string,
        hasDefault: boolean,
        required: boolean
    ) {
        this.name = name
        this.shortName = shortName
        this.type = type
        this.description = description
        this.defaultValue = defaultValue
        this.hasDefault = hasDefault
        this.required = required
    }
}

export class PositionalDef {
    readonly name: string
    readonly description: string
    readonly required: boolean

    constructor(name: string, description: string, required: boolean) {
        this.name = name
        this.description = description
        this.required = required
    }
}
