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

import { Data, Typeface } from "arktsx.graphics"
import { ImagePainter } from '../graphics/imagePainter'

export enum ResourceType {
    Drawable,
    Font,
    Text,
    Digit,
    Bool,
    Color,
    Raw
}

export class Resource<T> {
    private _id: string
    private _type: ResourceType
    private _value: T
    get id(): string { return this._id }
    get type(): ResourceType { return this._type }
    get value(): T { return this._value }

    constructor(id: string, type: ResourceType, value: T) {
        this._id = id
        this._type = type
        this._value = value
    }
}

export class DrawableResource extends Resource<ImagePainter> {
    constructor(id: string, type: ResourceType, value: ImagePainter) {
        super(id, type, value)
    }
}

export class FontResource extends Resource<Typeface> {
    constructor(id: string, type: ResourceType, value: Typeface) {
        super(id, type, value)
    }
}

export class TextResource extends Resource<String> {
    constructor(id: string, type: ResourceType, value: String) {
        super(id, type, value)
    }
}

export class DigitResource extends Resource<Number> {
    constructor(id: string, type: ResourceType, value: Number) {
        super(id, type, value)
    }
}

export class BoolResource extends Resource<Boolean> {
    constructor(id: string, type: ResourceType, value: Boolean) {
        super(id, type, value)
    }
}

export class RawResource extends Resource<Data> {
    constructor(id: string, type: ResourceType, value: Data) {
        super(id, type, value)
    }
}

