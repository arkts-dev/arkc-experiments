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

import { TextInputEvent, KeyboardEvent, KeyboardEventType, Key } from "arktsx.graphics";
import { ComponentNode } from "../../components/component";
import { LayersDataStorage } from "./layerData";
import { WindowContext } from "../window";

export type KeyboardEventRootHandler = (event: KeyboardEvent) => void

export class KeyboardEventHandler {
    private keyboardEventRootHandlers: KeyboardEventRootHandler[] = []
    private readonly context: WindowContext
    private readonly data: LayersDataStorage

    constructor(
        context: WindowContext,
        data: LayersDataStorage,
    ) {
        this.context = context
        this.data = data
    }

    /**
     * Adds keyboard event root handler.
     *
     * @experimental
     */
    addOnKeyboardEvent(handler: KeyboardEventRootHandler): void {
        this.keyboardEventRootHandlers.push(handler)
    }

    onKeyboardEvent(event: KeyboardEvent): void {
        const data = this.data
        for (let i = 0; i < this.keyboardEventRootHandlers.length; i++) {
            this.keyboardEventRootHandlers[i](event)
            if (event.consumed) return
        }
        this.handleKeyboardEvent(data.focusedComponent, event)
        if (event.consumed || data.focusedComponent?.style.consumeEvents === true) {
            return
        }
        const components = data.underFocusedItems
        for (let i = 0; i < components.length; i++) {
            const item = components[i]
            if (event.consumed || data.focusedComponent?.style.consumeEvents === true) {
                break
            }
            this.handleKeyboardEvent(item, event)
        }
    }

    onTextInputEvent(event: TextInputEvent): void {
        const data = this.data
        this.handleTextInputEvent(data.focusedComponent, event)
        if (event.consumed || data.focusedComponent?.style.consumeEvents === true) {
            return
        }
        const components = data.underFocusedItems
        for (let i = 0; i < components.length; i++) {
            const item = components[i]
            if (event.consumed || data.focusedComponent?.style.consumeEvents === true) {
                break
            }
            this.handleTextInputEvent(item, event)
        }
    }

    private handleTextInputEvent(node: ComponentNode | undefined, event: TextInputEvent): void {
        node?.style?.onTextInput?.(event)
    }
    
    private handleKeyboardEvent(node: ComponentNode | undefined, event: KeyboardEvent): void {
        if (node === undefined) return
        // @SuppressWarnings("non-exhaustive-switch")
        switch (event.type) {
            case KeyboardEventType.Down:
                node.style.onKeyDown?.(event)
                if (event.key == Key.Tab) {
                    const curFocused = this.context.getFocusedFocusable()
                    const res = curFocused?.focusNext()
                    if (res === true) {
                        event.consume()
                    }
                }
                if (event.key == Key.Up) {
                    const curFocused = this.context.getFocusedFocusable()
                    const res = curFocused?.focusPrevious()
                    if (res === true) {
                        event.consume()
                    }
                }
                break
            case KeyboardEventType.Up:
                node.style.onKeyUp?.(event)
                break
        }
    }
}