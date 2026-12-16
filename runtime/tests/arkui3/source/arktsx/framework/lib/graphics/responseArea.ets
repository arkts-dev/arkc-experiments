/*
 * Copyright (c) 2024 Huawei Device Co., Ltd.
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

import { Alignment, HorizontalAlignment, VerticalAlignment, absoluteHorizontalAlignment, horizontalAlignment, verticalAlignment } from "../layout/alignment";
import { parseNumber } from '../utils'
import { endsWith } from "../utils/tools";

/**
 * Returns {@link RegionBuilder} instance that helps to create complex {@link Region}.
 * 
 * Call {@link RegionBuilder.build build()} method to get builded {@link Region}.
 */
export function regionBuilder(): RegionBuilder {
    return new RegionBuilder()
}

/**
 * Create region with given rect coordinates.
 * 
 * @param x - region x coordinate relative to the upper left corner of the component.
 * @param y - region y coordinate relative to the upper left corner of the component.
 * @param width - region width
 * @param height - region height
 * @returns region
 */
export function region(x?: float, y?: float, width?: float, height?: float): Region {
    return new Region({ xOffset: x, yOffset: y, width: width, height: height })
}

/**
 * Create scaled region.
 *
 * @param widthScale - value for width scale
 * @param heightScale - value for height scale
 * @param alignment - scaled region alignment relative to component. Defalult - Alignment.Center
 * @returns scaled region
 */
export function regionScaled(widthScale?: float, heightScale?: float, alignment: Alignment = Alignment.Center): Region {
    return new Region({
        widthScale: widthScale,
        heightScale: heightScale,
        horizontalAlignment: horizontalAlignment(alignment),
        verticalAlignment: verticalAlignment(alignment)
    })
}

/**
 * Create stretched region.
 * 
 * @param widthPct - value in percent to stretch width
 * @param heightPct - value in percent to stretch height
 * @param alignment - stretched region alignment relative to component. Defalult - Alignment.Center
 * @returns stretched region
 */
export function regionStretched(widthPct?: string, heightPct?: string, alignment: Alignment = Alignment.Center): Region {
    let widthScale: float = 1
    if (widthPct !== undefined) {
        if (endsWith(widthPct, '%')) {
            const percent = parseNumber(widthPct.substring(0, widthPct.length - 1), "widthPct")
            widthScale = (percent / 100).toFloat()
        }
    }
    let heightScale: float = 1
    if (heightPct != undefined) {
        if (endsWith(heightPct, '%')) {
            const percent = parseNumber(heightPct.substring(0, heightPct.length - 1), "heightPct")
            heightScale = (percent / 100).toFloat()
        }
    }
    const result: Region = new Region({
        widthScale: widthScale,
        heightScale: heightScale,
        horizontalAlignment: horizontalAlignment(alignment),
        verticalAlignment: verticalAlignment(alignment)
    })
    return result
}

/**
 * Options for region. 
 */
export interface RegionOptions {
    /** x coordinate */
    // @SuppressWarnings("optional-interface-property")
    left?: float
    /** y coordinate */
    // @SuppressWarnings("optional-interface-property")
    top?: float
    // @SuppressWarnings("optional-interface-property")
    width?: float
    // @SuppressWarnings("optional-interface-property")
    height?: float
    /** scale value for width */
    // @SuppressWarnings("optional-interface-property")
    widthScale?: float
    /** scale value for height */
    // @SuppressWarnings("optional-interface-property")
    heightScale?: float
    // @SuppressWarnings("optional-interface-property")
    horizontalAlignment?: HorizontalAlignment
    // @SuppressWarnings("optional-interface-property")
    verticalAlignment?: VerticalAlignment
    /** delta x to add after region alignment */
    // @SuppressWarnings("optional-interface-property")
    xOffset?: float
    /** delta y to add after region alignment */
    // @SuppressWarnings("optional-interface-property")
    yOffset?: float
    /** 
     * Offset computed as INITIAL component’s width multiplied by xOffsetScale
     * @internal
     */
    // @SuppressWarnings("optional-interface-property")
    xOffsetScale?: float
    /** 
     * Offset computed as INITIAL component’s height multiplied by yOffsetScale
     * @internal
     */
    // @SuppressWarnings("optional-interface-property")
    yOffsetScale?: float
}

/**
 * Builder class to create {@link Region}. 
 * Call {@link RegionBuilder.build build()} method to get builded {@link Region}.
 */
export class RegionBuilder {
    private options: RegionOptions
    private _region: Region

    /**
     * @returns created region
     */
    build(): Region {
        return this._region
    }

    /**
     * Clear builder.
     */
    clear(): void {
        this.options = {}
        this._region = new Region(this.options)
    }

    constructor() {
        this.options = {}
        this._region = new Region(this.options)
    }

    /**
     * Set global response region coordinates.
     * 
     * @param left - region x coordinate
     * @param top - region y coordinate
     * @param width - region width
     * @param height - region height
     * @returns this
     */
    rectGlobal(left?: float, top?: float, width?: float, height?: float): RegionBuilder {
        if (left !== undefined) this.options.left = left
        if (top !== undefined) this.options.top = top
        if (width !== undefined) this.options.width = width
        if (height !== undefined) this.options.height = height
        this._region = new Region(this.options)
        return this
    }

    /**
     * Set region size.
     * 
     * @param width - region width
     * @param height - region height
     * @returns this
     */
    size(width?: float, height?: float): RegionBuilder {
        if (width !== undefined) {
            this.options.widthScale = undefined
            this.options.width = width
        }
        if (height !== undefined) {
            this.options.heightScale = undefined
            this.options.height = height
        }

        this._region = new Region(this.options)
        return this
    }

    /**
     * Set region size scale.
     * 
     * @param widthScale - value for width scale
     * @param heightScale - value for height scale
     * @returns this
     */
    scale(widthScale?: float, heightScale?: float): RegionBuilder {
        if (widthScale !== undefined) {
            this.options.widthScale = (this.options.widthScale ?? 1) * widthScale
        }
        if (heightScale != undefined) {
            this.options.heightScale = (this.options.heightScale ?? 1) * heightScale
        }

        this._region = new Region(this.options)
        return this
    }

    /**
     * Set region size stretch.
     * 
     * @param widthPct - value in percent to stretch width
     * @param heightPct - value in percent to stretch height
     * @returns this
     */
    stretch(widthPct?: string, heightPct?: string): RegionBuilder {
        if (widthPct !== undefined) {
            if (endsWith(widthPct, '%')) {
                const percent = parseNumber(widthPct.substring(0, widthPct.length - 1), "widthPct")
                this.options.widthScale = ((this.options.widthScale ?? 1) * percent / 100).toFloat()
            }
        }
        if (heightPct != undefined) {
            if (endsWith(heightPct, '%')) {
                const percent = parseNumber(heightPct.substring(0, heightPct.length - 1), "heightPct")
                this.options.heightScale = ((this.options.heightScale ?? 1) * percent / 100).toFloat()
            }
        }

        this._region = new Region(this.options)
        return this
    }

    /**
     * Set region alignment. Default - {@link Alignment.StartTop}
     * 
     * @param alignment 
     * @returns this
     */
    align(alignment: Alignment): RegionBuilder {
        this.options.horizontalAlignment = horizontalAlignment(alignment)
        this.options.verticalAlignment = verticalAlignment(alignment)

        this._region = new Region(this.options)
        return this
    }

    /**
     * Set region position translation. Applies after region alignment.
     * 
     * @param xOffset - delta x
     * @param yOffset - delta y
     * @returns this
     */

    translate(xOffset?: float, yOffset?: float): RegionBuilder {
        return this.translateNumber(xOffset, yOffset)
    }

    translate(xOffset?: string, yOffset?: string): RegionBuilder {
        return this.translateString(xOffset, yOffset)
    }
    translateNumber(xOffset?: float, yOffset?: float): RegionBuilder {
        if (xOffset !== undefined) {
            this.options.xOffset = (this.options.xOffset ?? 0) + xOffset
        }
        if (yOffset !== undefined) {
            this.options.yOffset = (this.options.yOffset ?? 0) + yOffset
        }
        this._region = new Region(this.options)
        return this
    }
    /**
     * Set region position translation. Applies after region alignment.
     *
     * Offset computed as INITIAL component’s dimensions multiplied by offsetPct / 100.
     * For example:
     * 
     * xOffsetPct ='100%' means that response region shifted
     * from the top left edge of the component by the component’s initial width.
     * @internal
     */
    translateString(xOffset?: string, yOffset?: string): RegionBuilder {
        if (xOffset !== undefined) {
            if (endsWith(xOffset, '%')) {
                const percent = parseNumber(xOffset.substring(0, xOffset.length - 1), "xOffsetPct")
                this.options.xOffsetScale = ((this.options.xOffsetScale ?? 0) + percent / 100).toFloat()
            }
        }
        if (yOffset !== undefined) {
            if (endsWith(yOffset, '%')) {
                const percent = parseNumber(yOffset.substring(0, yOffset.length - 1), "yOffsetPct")
                this.options.yOffsetScale = ((this.options.yOffsetScale ?? 0) + percent / 100).toFloat()
            }
        }
        this._region = new Region(this.options)
        return this
    }
}

/**
 * Class to calculate component's response region (hitBox) with specific options.
 * Instance could be created by {@link RegionBuilder.build()}.
 * 
 * Call {@link Region.computeRegion computeRegion()} to get result region.
 */
export class Region {
    options?: RegionOptions

    constructor(options: RegionOptions = {}) {
        this.options = options
    }

    /**
     * Compute new region values.
     * 
     * @param left - initial component x coord
     * @param top - initial component y coord
     * @param right - initial component x + boxWidth coord
     * @param bottom - initial component y + boxHeight coord
     * @returns array of new values [left, top, right, bottom]
     */
    computeRegion(left: float, top: float, right: float, bottom: float): Float32Array {
        const options = this.options

        // compute offset with scaled initial component size
        let xOffsetAdditional = 0
        if (options?.xOffsetScale !== undefined) {
            xOffsetAdditional = ((right - left) * options.xOffsetScale!).toInt()
        }

        let yOffsetAdditional = 0
        if (options?.yOffsetScale !== undefined) {
            yOffsetAdditional = ((bottom - top) * options.yOffsetScale!).toInt()
        }

        // size
        let hitBoxWidth = options?.width != undefined
            ? options.width!
            : right - left
        let hitBoxHeight = options?.height != undefined
            ? options.height!
            : bottom - top

        // scaling
        if (options?.widthScale !== undefined) {
            hitBoxWidth = hitBoxWidth * options.widthScale!
        }

        if (options?.heightScale !== undefined) {
            hitBoxHeight = hitBoxHeight * options.heightScale!
        }

        // alignment
        switch (options?.horizontalAlignment) {
            case undefined: {
                if (options?.left !== undefined) {
                    left = options.left!
                }
                break
            }
            default: {
                // @SuppressWarnings("non-exhaustive-switch")
                switch (absoluteHorizontalAlignment(options?.horizontalAlignment!, false)) {
                    case HorizontalAlignment.Left: { break }
                    case HorizontalAlignment.Center: {
                        left = left + (right - left - hitBoxWidth) / 2
                        break
                    }
                    case HorizontalAlignment.Right: {
                        left = right - hitBoxWidth
                        break
                    }
                }
            }
        }
        if (options?.verticalAlignment !== undefined) {
            switch (options.verticalAlignment!) {
                case VerticalAlignment.Top: { break }
                case VerticalAlignment.Center: {
                    top = top + (bottom - top - hitBoxHeight) / 2
                    break
                }
                case VerticalAlignment.Bottom: {
                    top = bottom - hitBoxHeight
                    break
                }
                default: {
                    if (options?.top !== undefined) {
                        top = options.top!
                    }
                }
            }
        } else {
            if (options?.top !== undefined) {
                top = options.top!
            }
        }

        // translate
        left += (options?.xOffset ?? 0) + xOffsetAdditional.toFloat()
        top += (options?.yOffset ?? 0) + yOffsetAdditional.toFloat()

        // return region coordinates [left, top, right, bottom]
        return new Float32Array([left, top, left + hitBoxWidth, top + hitBoxHeight])
    }
}

/**
 * Create component response area.
 * @param regions - response regions.
 * @returns 
 */
export function responseArea(...regions: Region[]): ResponseArea {
    return new ResponseArea(...regions)
}

/**
 * Class that stores all response regions.
 */
export class ResponseArea {
    private _regions: Region[]

    constructor(...regions: Region[]) {
        this._regions = regions
    }

    get regions(): Region[] {
        return this._regions
    }

    addRegions(...regions: Region[]): void {
        for (const region of regions) {
            this._regions.push(region)
        }
    }
}