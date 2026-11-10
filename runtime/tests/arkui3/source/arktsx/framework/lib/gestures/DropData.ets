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

export enum DataType {
    WebData = 1,
    CustomData = 2,
    Text = 3,
    Path = 4,
}

/**
 * Class for data which can be received in web application
 */
export class WebData {
    public readonly name: string
    /** MIME type */
    public readonly type: string
    public readonly data?: Promise<ArrayBuffer>

    constructor(
        name: string, 
        /** MIME type */
        type: string,
        data?: Promise<ArrayBuffer>
    ) {
        this.name = name
        this.type = type
        this.data = data
    }
}

/** 
 * Class for Data which can be received from Drop action
 * from components with {@link Draggable} option
 */
export class CustomData {
    public tag: string
    public data: object | undefined
    constructor(
        tag: string,
        data: object | undefined
    ) {
        this.tag = tag
        this.data = data
    }
}

export class DropData<T> {
    /** 
     * Property which defines type of values 
     * 
     * All Possible scenarios:
     * - If `type` is `DataType.WebData` then type `T` is `WebData` 
     * - If `type` if `DataType.CustomData` then type `T` is `CustomData`
     * - If `type` is `DataType.Text` then type `T` is `string` 
     * - If `type` is `DataType.Path` then type `T` is `string` 
     * - and so on...
     * 
    */
    public readonly type: DataType
    /** 
     * Values with received data
     */
    public readonly values: T[]

    constructor(
        type: DataType,
        values: T[]
    ) {
        this.type = type
        this.values = values
    }

    static webData(values: WebData[]): DropData<WebData> { return new DropData<WebData>(DataType.WebData, values) }
    static customData(tag: string, value: object | undefined): DropData<CustomData> { return new DropData<CustomData>(DataType.CustomData, [new CustomData(tag, value)]) }
    static text(value: string): DropData<string> { return new DropData<string>(DataType.Text, [value]) }
    static paths(values: string[]): DropData<string> { return new DropData<string>(DataType.Path, values) }
}