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

import { Key } from  "./key"
import {
    KeyboardModifiers,
    KeyboardEvent,
    KeyboardEventType,
    PointerEvent,
    PointerEventType,
    InputTextEventType,
    TextInputEvent,
    MultiPointerEvent,
    MouseEventButton,
} from  "./events"
import { getTimestamp, fromKeyCode } from  "./platform"

export function toButtonType(button: int): MouseEventButton {
    switch (button) {
    case 1:
        return MouseEventButton.ButtonLeft
    case 2:
        return MouseEventButton.ButtonRight
    case 4:
        return MouseEventButton.ButtonMiddle
    default:
        return MouseEventButton.Unknown
    }
}

export function toPointerEvent(
    x: int,
    y: int,
    isPointerPressed: boolean,
    button: int = 0
): PointerEvent {
    let type = isPointerPressed
        ? PointerEventType.Drag
        : PointerEventType.Move
    return new PointerEvent(
        x,
        y,
        0, 0,
        0, 0,
        type,
        toButtonType(button),
        getTimestamp()
    )
}

// here no target so it's default
export function toMultiPointerEvent(
    xValues: int[],
    yValues: int[]
): MultiPointerEvent {
    return new MultiPointerEvent(
        xValues,
        yValues,
        0,
        0,
        new Array<int>(xValues.length),
        new Array<int>(yValues.length),
        0,
        PointerEventType.Move,
        getTimestamp()
    )
}

export function toScrollEvent(
    x: int,
    y: int,
    deltaX: int,
    deltaY: int,
    button: int = 0
): PointerEvent {
    return new PointerEvent(
        x,
        y,
        0, 0,
        deltaX,
        deltaY,
        PointerEventType.Scroll,
        toButtonType(button),
        getTimestamp()
    )
}

export function toTextInputEvent(
    type: InputTextEventType,
    position: int,
    characters: string
): TextInputEvent {
    return new TextInputEvent(
        type,
        position,
        characters,
        getTimestamp()
    )
}

// Tracks the set of currently-pressed keyboard modifiers so that a KeyDown/KeyUp
// can be translated into a combined KeyboardModifiers bitmask. State lives on the
// instance (owned by the caller) instead of a module-level mutable array.
export class ModifierTracker {
    private pressedModifiers: int[] = []

    toKeyboardEvent(code: int, action: int): KeyboardEvent {
        const key = fromKeyCode(code)
        this.updateModifiers(key, action > 0)
        let result: int = 0
        for (let mod of this.pressedModifiers) {
            result |= mod
        }
        return new KeyboardEvent(
            key,
            toModifiers(result),
            action != 0 ? KeyboardEventType.Down : KeyboardEventType.Up,
            getTimestamp()
        )
    }

    private updateModifiers(key: Key, isPress: boolean): boolean {
        // @SuppressWarnings("non-exhaustive-switch")
        switch (key) {
            case Key.LeftAlt:
            case Key.RightAlt:
                this.trackModifier(KeyboardModifiers.Alt.value.toInt(), isPress)
                return true
            case Key.LeftShift:
            case Key.RightShift:
                this.trackModifier(KeyboardModifiers.Shift.value.toInt(), isPress)
                return true
            case Key.LeftControl:
            case Key.RightControl:
                this.trackModifier(KeyboardModifiers.Control.value.toInt(), isPress)
                return true
            case Key.LeftMeta:
            case Key.RightMeta:
                this.trackModifier(KeyboardModifiers.Meta.value.toInt(), isPress)
                return true
        }
        return false
    }

    private trackModifier(modifier: int, isPress: boolean): void {
        if (isPress) {
            this.pressedModifiers.push(modifier)
        } else {
            const index = this.pressedModifiers.indexOf(modifier, 0)
            if (index >= 0) this.pressedModifiers.splice(index, 1)
        }
    }
}

function toModifiers(modifiers: int): KeyboardModifiers {
    return new KeyboardModifiers(modifiers)
}
