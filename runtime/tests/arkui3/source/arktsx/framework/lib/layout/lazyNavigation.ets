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

import {
    AsyncConditionResolver, Rect
} from "arktsx.graphics"

/**
 * The requested position of a navigated index in the visible range.
 *
 * @see LazyScrollAdapter.navigate
 */
export enum NavigationPosition {
    First = 0,
    Last = 1
}

/** @internal */
export interface NavigationData {
    /**
     * The index of the item to navigate to
     */
    index: long;
    /**
     * The requested position of a navigated index in the visible range.
     */
    position: NavigationPosition;
    /**
     * Additional offset of the target item.
     */
    offset: number;
    /**
     * Navigate to element if it is already in visibleRange or skip navigation.
     */
    navigateIfVisible: boolean;
}

/**
 * A result of a navigation request.
 *
 * @see LazyScrollAdapter.navigate
 * @internal
 */
export interface NavigationResult {
    /** 
     * Navigation result.
     */
    success: boolean
    /**
     * The original requested index.
     */
    // @SuppressWarnings("optional-interface-property")
    index?: long
    /**
     * The offset of the navigated item.
     */
    // @SuppressWarnings("optional-interface-property")
    offset?: number;
    /**
     * Global bounds of the navigated item if the request succeeded,
     * or otherwise undefined. The bounds is an x/y/width/height rectangle.
     */
    // @SuppressWarnings("optional-interface-property")
    bounds?: Rect | undefined
}

export class NavigationRequest {
    private readonly navigationData: NavigationData

    constructor(index: long = 0,
        position: NavigationPosition = NavigationPosition.First,
        offset: number = 0,
        navigateIfVisible: boolean = true,
    ) {
        this.navigationData = {
            index: index,
            position: position,
            offset: offset,
            navigateIfVisible: navigateIfVisible,
        }
        this._resolver = AsyncConditionResolver.create(
            () => this._result !== undefined,
            () => this._result!)
    }

    get index(): long {
        return this.navigationData.index
    }

    get position(): NavigationPosition {
        return this.navigationData.position
    }

    get navigateIfVisible(): boolean {
        return this.navigationData.navigateIfVisible
    }

    get offset(): number {
        return this.navigationData.offset
    }

    set index(index: long) {
        this.navigationData.index = index
    }

    set position(position: NavigationPosition) {
        this.navigationData.position = position
    }

    set offset(offset: number) {
        this.navigationData.offset = offset
    }

    private _resolver: AsyncConditionResolver<NavigationResult>
    private _result?: NavigationResult

    result(): Promise<NavigationResult> {
        return this._resolver.result()
    }

    resolve(result: NavigationResult): void {
        this._result = {
            success: result.success,
            index: result.index ?? this.index,
            bounds: result.bounds,
            offset: result.offset ?? this.offset
        }
        this._resolver.resolve()
    }

    toString(): string {
        return `[index=${this.index}, position=${NavigationPosition[this.position]}, offset=${this.offset}]`
    }
}