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

import { memo } from 'arkui.incremental.runtime.annotations'
import { PointerEvent } from "arktsx.graphics"
import { contextLocal } from "arkui.incremental.runtime"
import { Color } from "../graphics/color"
import { InternalNamedStates } from "../utils/names"

/**
 * @internal
 */
export enum SelectionPosition {
    NotSelected,
    SingleItem,
    First,
    Inner,
    Last
}

/**
 * Selection options define elements of selection style:
 * selectionBackground - background color of selected text
 * scrollAreaSize - size of scrollable areas in device points where autoscroll starts.
 *                  Areas are sticked to top/bottom of the scrollable container.
 * onSelectionChanged - selection change handler. Argument is the new selection.
 * onSelectionFinished - selection finished at point defined in event argument.
 */
export interface SelectionOptions {
    // @SuppressWarnings("optional-interface-property")
    selectionBackground?: Color
    // @SuppressWarnings("optional-interface-property")
    scrollAreaSize?: number
    // @SuppressWarnings("optional-interface-property")
    onSelectionChanged?: (value: string) => void
    // @SuppressWarnings("optional-interface-property")
    onSelectionFinished?: (event: PointerEvent) => void
}

/**
 * Context received via AmbientSelection. Context is created with contextLocal(InternalNamedStates.SELECTION_CONTEXT)
 * with a concrete implementation.
 * selectable - determines whether this contexts is selectable. Default context and context defined by DisableSelection are not selectable. 
 * dropSelectionCache - forces dropping cache of selectable components in this contexts. Used internally. Default is no-op.
 * copy - copies selected items to system clipboard. Default is no-op.
 * resetSelection - resets current selection. Default is no-op.
 */
export interface SelectionContext {
    get selectable(): boolean
    get style(): SelectionOptions
    get scrollClaimed(): boolean
    claimScroll(): void
    resetClaim(): void
    dropSelectionCache(): void
    copy(): void
    resetSelection(): void
}

export class EmptySelection implements SelectionContext {
    get selectable(): boolean { return false }
    get style(): SelectionOptions { return {} }
    get scrollClaimed(): boolean { return false }
    claimScroll(): void {}
    resetClaim(): void {}
    dropSelectionCache(): void {}
    copy(): void {}
    resetSelection(): void {}
}

/**
 * Instance of default SelectionContext implementation which defines disabled selection.
 */
export const SELECTION_DISABLED: EmptySelection = new EmptySelection()

/**
 * Gets context-local SelectionContext which may modify nodes in its scope. See TextCoreNode for example.
 */
@memo
export function AmbientSelection(): SelectionContext {
    return contextLocal<SelectionContext>(InternalNamedStates.SELECTION_CONTEXT)?.value ?? SELECTION_DISABLED
}
