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
import { Indents } from './indents'
import { clamp, similar } from '../utils/math'

/**
 * Immutable measure constraints offered by a container to a node.
 * `closestParentMaxWidth/Height` are the resolved bounds consumed by [Stretched]
 * sizing (layout/utils): the closest bounded ancestor's finite max minus offsets
 * accumulated along unbounded links (Infinity with no bounded ancestor; equal to
 * maxWidth/Height when the axis itself is bounded). Resolved at construction —
 * no ancestor reference is retained.
 */
export class Constraints {
    public readonly minWidth: number
    public readonly maxWidth: number
    public readonly minHeight: number
    public readonly maxHeight: number
    public readonly closestParentMaxWidth: number
    public readonly closestParentMaxHeight: number

    private constructor(minWidth: number, maxWidth: number, minHeight: number, maxHeight: number,
        closestParentMaxWidth: number, closestParentMaxHeight: number) {
        this.minWidth = minWidth
        this.maxWidth = maxWidth
        this.minHeight = minHeight
        this.maxHeight = maxHeight
        this.closestParentMaxWidth = closestParentMaxWidth
        this.closestParentMaxHeight = closestParentMaxHeight
    }

    // closestParentMax of a derived axis: a finite new max is its own resolved bound;
    // an infinite one falls back to the parent's resolved bound minus the offset
    private static resolvedMax(max: number, parentField: number, offset: number): number {
        if (isFinite(max)) return max
        return parentField - offset
    }

    private static inheritedMaxWidth(max: number, parent: Constraints | undefined): number {
        if (isFinite(max)) return max
        if (parent != undefined) return parent.closestParentMaxWidth
        return Infinity
    }

    private static inheritedMaxHeight(max: number, parent: Constraints | undefined): number {
        if (isFinite(max)) return max
        if (parent != undefined) return parent.closestParentMaxHeight
        return Infinity
    }

    /**
     * Unrestricted size, 0 - +inf. Use such constraints for a virtually infinite layouts areas, such as scrollables
     */
    static someWithOffset(parent: Constraints, widthOffset: number, heightOffset: number): Constraints {
        if (widthOffset == 0 && heightOffset == 0
            && parent.minWidth == 0 && !isFinite(parent.maxWidth)
            && parent.minHeight == 0 && !isFinite(parent.maxHeight)) return parent
        return new Constraints(0, Infinity, 0, Infinity,
            parent.closestParentMaxWidth - widthOffset,
            parent.closestParentMaxHeight - heightOffset)
    }

    /**
     * Restricts size to be no more than parent size minus the offsets (0 - parent.maxWidth - widthOffset)
     */
    static someThatFitsWithOffset(parent: Constraints, widthOffset: number, heightOffset: number): Constraints {
        if (widthOffset == 0 && heightOffset == 0
            && parent.minWidth == 0 && parent.minHeight == 0) return parent
        const maxWidth = parent.maxWidth - widthOffset
        const maxHeight = parent.maxHeight - heightOffset
        return new Constraints(0, maxWidth, 0, maxHeight,
            Constraints.resolvedMax(maxWidth, parent.closestParentMaxWidth, widthOffset),
            Constraints.resolvedMax(maxHeight, parent.closestParentMaxHeight, heightOffset))
    }

    /**
     * Restricts size to be exactly the parent size, with respect to paddings
     */
    static withOffset(parent: Constraints, widthOffset: number, heightOffset: number): Constraints {
        const minWidth = parent.minWidth - widthOffset
        const maxWidth = parent.maxWidth - widthOffset
        const minHeight = parent.minHeight - heightOffset
        const maxHeight = parent.maxHeight - heightOffset
        return new Constraints(minWidth, maxWidth, minHeight, maxHeight,
            Constraints.resolvedMax(maxWidth, parent.closestParentMaxWidth, widthOffset),
            Constraints.resolvedMax(maxHeight, parent.closestParentMaxHeight, heightOffset))
    }

    static bounds(minWidth: number, maxWidth: number, minHeight: number, maxHeight: number, parent?: Constraints): Constraints {
        if (parent != undefined
            && minWidth == parent.minWidth && maxWidth == parent.maxWidth
            && minHeight == parent.minHeight && maxHeight == parent.maxHeight) return parent
        return new Constraints(minWidth, maxWidth, minHeight, maxHeight,
            Constraints.inheritedMaxWidth(maxWidth, parent),
            Constraints.inheritedMaxHeight(maxHeight, parent))
    }

    static bounds(width: number, height: number, parent?: Constraints): Constraints {
        return Constraints.bounds(0, width, 0, height, parent)
    }

    static fixed(width: number, height: number, parent?: Constraints): Constraints {
        if (!isFinite(width) || !isFinite(height)) throw new Error("illegal constraints: " + width + " x " + height)
        return new Constraints(width, width, height, height, width, height)
    }

    /**
     * Offers bounds to a child inside this container's padding.
     *
     * A finite bound is imposed exactly:
     * it becomes the minimum as well as the maximum,
     * and serves as the resolved closest-parent bound,
     * so a stretched descendant resolves against it.
     * An infinite bound leaves the axis free,
     * but still narrows the inherited closest-parent bound by the padding.
     *
     * This instance is returned when the resulting bounds match it.
     * The caller then keeps the same reference across measure
     * passes instead of allocating an equal object each time,
     * which is what the reference shortcut in [similarTo] relies on.
     * @param maxWidth - the offered width, or `Infinity` for an axis left free
     * @param maxHeight - the offered height, or `Infinity` for an axis left free
     * @param padding - the container padding subtracted from both the bounds and the resolved ones
     * @returns this instance when the resulting bounds match it, a new one otherwise
     */
    withBounds(maxWidth: number, maxHeight: number, padding?: Indents): Constraints {
        const amountByX = padding ? padding.amountByX : 0.0
        let parentWidth = this.closestParentMaxWidth - amountByX
        let minWidth = 0.0
        if (isFinite(maxWidth)) {
            maxWidth -= amountByX
            minWidth = maxWidth
            parentWidth = maxWidth
        }
        const amountByY = padding ? padding.amountByY : 0.0
        let parentHeight = this.closestParentMaxHeight - amountByY
        let minHeight = 0.0
        if (isFinite(maxHeight)) {
            maxHeight -= amountByY
            minHeight = maxHeight
            parentHeight = maxHeight
        }
        return !this.similar(minWidth, maxWidth, minHeight, maxHeight, parentWidth, parentHeight)
            ? new Constraints(minWidth, maxWidth, minHeight, maxHeight, parentWidth, parentHeight)
            : this
    }

    withWidthBounds(minWidth: number, maxWidth: number): Constraints {
        if (minWidth == this.minWidth && maxWidth == this.maxWidth) return this
        return new Constraints(minWidth, maxWidth, this.minHeight, this.maxHeight,
            Constraints.inheritedMaxWidth(maxWidth, this),
            this.closestParentMaxHeight)
    }

    withHeightBounds(minHeight: number, maxHeight: number): Constraints {
        if (minHeight == this.minHeight && maxHeight == this.maxHeight) return this
        return new Constraints(this.minWidth, this.maxWidth, minHeight, maxHeight,
            this.closestParentMaxWidth,
            Constraints.inheritedMaxHeight(maxHeight, this))
    }

    withFixedWidth(size: number): Constraints {
        return this.withWidthBounds(size, size)
    }

    withFixedHeight(size: number): Constraints {
        return this.withHeightBounds(size, size)
    }

    clampWidth(size: number): number {
        return clamp(size, this.minWidth, this.maxWidth)
    }

    clampHeight(size: number): number {
        return clamp(size, this.minHeight, this.maxHeight)
    }

    /**
     * Whether the given constraints offer the same bounds as this instance.
     *
     * A missing [that] leaves nothing to compare with, so the result is `false`.
     * Reference equality short-circuits the common case, since [Constraints] is immutable
     * and its combinators return the same instance for value-identical results.
     * @param that - the constraints to compare with, if any
     * @returns `true` if all six numbers match within the tolerance
     */
    similarTo(that?: Constraints): boolean {
        if (that === this) return true
        if (that === undefined) return false
        return this.similar(that.minWidth, that.maxWidth, that.minHeight, that.maxHeight, that.closestParentMaxWidth, that.closestParentMaxHeight)
    }

    /**
     * Whether the given bounds are the same as this instance's, within the tolerance.
     *
     * All six numbers are compared,
     * and the two resolved closest-parent bounds
     * are compared along with the four ordinary ones:
     * [Stretched] descendants resolve their size against those fields,
     * so a change there invalidates the outcome just as a changed bound does.
     * @param minWidth - minimum width to compare with
     * @param maxWidth - maximum width to compare with
     * @param minHeight - minimum height to compare with
     * @param maxHeight - maximum height to compare with
     * @param parentWidth - resolved closest-parent width to compare with
     * @param parentHeight - resolved closest-parent height to compare with
     * @returns `true` if all six numbers match within the tolerance
     */
    similar(minWidth: number, maxWidth: number, minHeight: number, maxHeight: number, parentWidth: number, parentHeight: number): boolean {
        return similar(this.minWidth, minWidth)
            && similar(this.maxWidth, maxWidth)
            && similar(this.minHeight, minHeight)
            && similar(this.maxHeight, maxHeight)
            && similar(this.closestParentMaxWidth, parentWidth)
            && similar(this.closestParentMaxHeight, parentHeight)
    }

    toString(): string {
        return `Constraints { width: [${this.minWidth} - ${this.maxWidth}], ` +
            `height: [${this.minHeight} - ${this.maxHeight}], ` +
            `closestParentMax: ${this.closestParentMaxWidth} x ${this.closestParentMaxHeight} }`
    }
}
