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

/**
 * This class encapsulates the width and height of a component in a single object.
 */
export class Size {
    readonly width: number
    readonly height: number

    constructor(width: number, height: number = width) {
        this.width = width
        this.height = height
    }

    equals(size: Size): boolean {
        return this.width == size.width && this.height == size.height
    }

    copy(): Size {
        return size(this.width, this.height)
    }

    toString(): string {
        return `[${this.width}, ${this.height}]`
    }

    static readonly Zero: Size = new Size(0)

    static equivalent(oldS: Size, newS: Size): boolean {
        return oldS.width == newS.width && oldS.height == newS.height
    }
}


export function size(width: number, height: number = width): Size {
    return new Size(width, height)
}

/** @internal */
export class MutableSize {
    private cached?: Size
    private width: number
    private height: number

    constructor(width: number, height: number = width) {
        this.height = height
        this.width = width
    }

    public getSize(): Size {
        let cached = this.cached
        if (cached) return cached
        cached = size(this.width, this.height)
        this.cached = cached
        return cached
    }

    public getWidth(): number {
        return this.width
    }

    public setWidth(width: number): void {
        if (this.width === width) return
        this.cached = undefined
        this.width = width
    }

    public getHeight(): number {
        return this.height
    }

    public setHeight(height: number): void {
        if (this.height === height) return
        this.cached = undefined
        this.height = height
    }
}
