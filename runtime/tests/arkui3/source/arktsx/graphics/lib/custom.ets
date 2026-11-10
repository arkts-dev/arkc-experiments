/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

// THIS FILE IS NOT INTENDED TO BE EXTENDABLE. QUITE THE OPPOSITE. THIS FILE NEEDS TO BE ANALYZED AND REMOVED.

import { Shader, ColorFilter, Blender, Typeface, RuntimeEffect, Matrix33, Data, SamplingMode, SamplingModeKind } from './generated'

export class FontFamilyName {

    public name: string
    public language: string

    constructor(name: string, language: string) {
        this.name = name
        this.language = language
    }
}

export namespace custom {
    export function implTypefaceTypefaceGetFamilyNames(self:Typeface): Array<FontFamilyName> {
        return []
    }
}


// Is it right?
export const samplingModeDefault: SamplingMode = SamplingMode.create(SamplingModeKind.FILTER_MIPMAP, 0, 0)

export function makeTranslate(dx: float, dy: float): Matrix33 {
    return Matrix33.create(1.0f, 0.0f, dx,
                           0.0f, 1.0f, dy,
                           0.0f, 0.0f, 1.0f)
}

export function makeScale(dx: float, dy: float = dx): Matrix33 {
    return Matrix33.create(dx, 0.0f, 0.0f,
                           0.0f, dy, 0.0f,
                           0.0f, 0.0f, 1.0f)
}

export function makeConcat(this: Matrix33, rhs: Matrix33): Matrix33 {
    return Matrix33.create(
       this.a11 * rhs.a11 + this.a12 * rhs.a21 + this.a13 * rhs.a31,
       this.a11 * rhs.a12 + this.a12 * rhs.a22 + this.a13 * rhs.a32,
       this.a11 * rhs.a13 + this.a12 * rhs.a23 + this.a13 * rhs.a33,

       this.a21 * rhs.a11 + this.a22 * rhs.a21 + this.a23 * rhs.a31,
       this.a21 * rhs.a12 + this.a22 * rhs.a22 + this.a23 * rhs.a32,
       this.a21 * rhs.a13 + this.a22 * rhs.a23 + this.a23 * rhs.a33,

       this.a31 * rhs.a11 + this.a32 * rhs.a21 + this.a33 * rhs.a31,
       this.a31 * rhs.a12 + this.a32 * rhs.a22 + this.a33 * rhs.a32,
       this.a31 * rhs.a13 + this.a32 * rhs.a23 + this.a33 * rhs.a33,
    )
}
