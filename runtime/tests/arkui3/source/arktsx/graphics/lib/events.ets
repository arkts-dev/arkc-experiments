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

//import { Gesture } from "./gestures/Gestures"
//import { DropData } from "./DropData"
import { Key } from "./key"


export class Consumable {
    private _consumed: boolean = false
    get consumed(): boolean {
        return this._consumed
    }
    consume(): void {
        this._consumed = true
    }
}

// Explicit overrides avoid late Partial-class synthesis in the pinned frontend.
export interface PointerEventOverrides {
    // @SuppressWarnings("optional-interface-property")
    x?: int
    // @SuppressWarnings("optional-interface-property")
    y?: int
    // @SuppressWarnings("optional-interface-property")
    componentGlobalX?: int
    // @SuppressWarnings("optional-interface-property")
    componentGlobalY?: int
    // @SuppressWarnings("optional-interface-property")
    deltaX?: int
    // @SuppressWarnings("optional-interface-property")
    deltaY?: int
    // @SuppressWarnings("optional-interface-property")
    type?: PointerEventType
    // @SuppressWarnings("optional-interface-property")
    button?: MouseEventButton
    // @SuppressWarnings("optional-interface-property")
    timestamp?: long
    // @SuppressWarnings("optional-interface-property")
    modifiers?: KeyboardModifiers
}

export interface MultiPointerEventOverrides extends PointerEventOverrides {
    // @SuppressWarnings("optional-interface-property")
    xValues?: int[]
    // @SuppressWarnings("optional-interface-property")
    yValues?: int[]
    // @SuppressWarnings("optional-interface-property")
    deltaXValues?: int[]
    // @SuppressWarnings("optional-interface-property")
    deltaYValues?: int[]
    // @SuppressWarnings("optional-interface-property")
    targetPointer?: int
}

export class PointerEvent extends Consumable {
    x: int = 0
    y: int = 0
    componentGlobalX: int = 0
    componentGlobalY: int = 0
    deltaX: int = 0
    deltaY: int = 0
    type: PointerEventType = PointerEventType.Unknown
    button: MouseEventButton = MouseEventButton.Unknown
    timestamp: long = 0
    complexity: PointerComplexity
    modifiers: KeyboardModifiers = KeyboardModifiers.Empty

    constructor(
        x: int,
        y: int,
        globalX: int,
        globalY: int,
        deltaX: int,
        deltaY: int,
        type: PointerEventType,
        button: MouseEventButton,
        timestamp: long,
        modifiers: KeyboardModifiers = KeyboardModifiers.Empty
    ) {
        super()
        this.x = x
        this.y = y
        this.componentGlobalX = globalX
        this.componentGlobalY = globalY
        this.deltaX = deltaX
        this.deltaY = deltaY
        this.type = type
        this.button = button
        this.timestamp = timestamp
        this.complexity = PointerComplexity.SinglePointer
        this.modifiers = modifiers
    }

    toString(): string {
        return `event: [${this.x}, ${this.y}, ${this.deltaX}, ${this.deltaY}, ${
            PointerEventType[this.type]
        }, ${this.timestamp}]`
    }

    copy(event: PointerEventOverrides = {}): PointerEvent {
        let copy = new PointerEvent(
            event.x ?? this.x,
            event.y ?? this.y,
            event.componentGlobalX ?? this.componentGlobalX,
            event.componentGlobalY ?? this.componentGlobalY,
            event.deltaX ?? this.deltaX,
            event.deltaY ?? this.deltaY,
            event.type ?? this.type,
            event.button ?? this.button,
            event.timestamp ?? this.timestamp,
            event.modifiers ?? this.modifiers
        )

        return copy
    }
}

/**
 * Mouse buttons enumeration.
 */
export enum MouseEventButton {
    ButtonLeft = 1,
    ButtonRight = 2,
    ButtonMiddle = 3,
    Unknown = 4,
}

export class MultiPointerEvent extends PointerEvent {
    xValues: int[] = []
    yValues: int[] = []
    deltaXValues: int[] = []
    deltaYValues: int[] = []
    targetPointer: int = 0

    constructor(
        xValues: int[],
        yValues:int[],
        globalX: int,
        globalY: int,
        deltaXValues: int[],
        deltaYValues: int[],
        targetPointer: int,
        type: PointerEventType,
        timestamp: long
    ) {
        super(
            xValues[0],
            yValues[0],
            globalX,
            globalY,
            deltaXValues[0],
            deltaYValues[0],
            type,
            MouseEventButton.Unknown,
            timestamp
        )
        this.xValues = xValues
        this.yValues = yValues
        this.deltaXValues = deltaXValues
        this.deltaYValues = deltaYValues
        this.targetPointer = targetPointer
        this.complexity = PointerComplexity.MultiPointers
    }

    toString(): string {
        return `multi-event: [${this.xValues}, ${this.yValues}, ${this.deltaXValues}, ${this.deltaXValues}, ${
            this.targetPointer}, ${PointerEventType[this.type]}, ${this.timestamp}]`
    }

    copy(event: MultiPointerEventOverrides = {}): MultiPointerEvent {
        let copy = new MultiPointerEvent(
            this.xValues,
            this.yValues,
            this.componentGlobalX,
            this.componentGlobalY,
            this.deltaXValues,
            this.deltaYValues,
            this.targetPointer,
            this.type,
            this.timestamp
        )

        copy.x = event.x ?? this.x
        copy.y = event.y ?? this.y
        copy.xValues = [...(event.xValues ?? this.xValues)]
        copy.yValues = [...(event.yValues ?? this.yValues)]
        copy.deltaX = event.deltaX ?? this.deltaX
        copy.deltaY = event.deltaY ?? this.deltaY
        copy.deltaXValues = [...(event.deltaXValues ?? this.deltaXValues)]
        copy.deltaYValues = [...(event.deltaYValues ?? this.deltaYValues)]
        copy.type = event.type ?? this.type
        copy.timestamp = event.timestamp ?? this.timestamp

        return copy
    }

    count(): int {
        return this.xValues.length
    }

    xValue(index: int): int {
        return this.xValues[index]
    }

    yValue(index: int): int {
        return this.yValues[index]
    }
}

export enum PointerEventType {
    Up = 1,
    Down = 2,
    Click = 3,
    DoubleClick = 4,
    LongPress = 5,
    Move = 6,
    Drag = 7,
    Enter = 8,
    Leave = 9,
    Scroll = 10,
    Drop = 11,
    Unknown = 16,
}


// Enum to avoid instance of to recognize type
// of event in hierarchy PointerEvent - MultiPointerEvent - GestureEvent
export enum PointerComplexity {
    SinglePointer = 1,
    MultiPointers = 2
}

export class KeyboardEvent extends Consumable {
    key: Key = Key.Unknown
    modifiers: KeyboardModifiers = KeyboardModifiers.Empty
    type: KeyboardEventType = KeyboardEventType.Unknown
    timestamp: long = 0
    constructor(
        key: Key,
        modifiers: KeyboardModifiers,
        type: KeyboardEventType,
        timestamp: long
    ) {
        super()
        this.key = key
        this.modifiers = modifiers
        this.type = type
        this.timestamp = timestamp
    }
}

export class KeyboardModifiers {
    value: number
    constructor(value: number) {
        this.value = value
    }

    has(modifiers: KeyboardModifiers): boolean {
        if ((modifiers.value.toLong() & this.value.toLong()) != 0) {
            return true
        }
        return false
    }

    equals(modifiers: KeyboardModifiers): boolean {
        return this.value == modifiers.value
    }

    toSimpleString(separator: string = ","): string {
        let result: string[] = []
        if (this.has(KeyboardModifiers.Meta)) {
            result.push("Meta")
        }
        if (this.has(KeyboardModifiers.Control)) {
            result.push("Control")
        }
        if (this.has(KeyboardModifiers.Alt)) {
            result.push("Alt")
        }
        if (this.has(KeyboardModifiers.Shift)) {
            result.push("Shift")
        }
        return `${result.join(separator)}`
    }

    toString(): string {
        const str = this.toSimpleString()
        return str.length > 0
            ? `modifiers: { ${str} }`
            : "modifiers: { Empty }"
    }

    static Empty: KeyboardModifiers = new KeyboardModifiers(0)
    static Shift: KeyboardModifiers = new KeyboardModifiers(1)
    static Control: KeyboardModifiers = new KeyboardModifiers(2)
    static Alt: KeyboardModifiers = new KeyboardModifiers(4)
    static Meta: KeyboardModifiers = new KeyboardModifiers(8)
}

/**
 * Combines a list of modifiers to a single {@link KeyboardModifiers} value.
 */
export function keyboardModifiers(...modifiers: KeyboardModifiers[]): KeyboardModifiers {
    let value = KeyboardModifiers.Empty.value.toLong()
    for (let m of modifiers) {
        value |= m.value.toLong()
    }
    return new KeyboardModifiers(value.toDouble())
}

export enum KeyboardEventType {
    Down, Up, Unknown
}

export class TextInputEvent extends Consumable {
    type: InputTextEventType = InputTextEventType.Unknown
    cursorPosition: int = 0
    characters: string = ""
    timestamp: long = 0
    constructor(
        type: InputTextEventType,
        cursorPosition: int,
        characters: string,
        timestamp: long
    ) {
        super()
        this.type = type
        this.cursorPosition = cursorPosition
        this.characters = characters
        this.timestamp = timestamp
    }
}

export enum InputTextEventType {
    Compose, Commit, Unknown
}

export const CursorPositionIgnoredFlag: int = -1
export const CursorPositionForwardFlag: int = 1

export class HierarchyEvent extends Consumable {
    timestamp: long = 0
    constructor(timestamp: long = 0) {
        super()
        this.timestamp = timestamp
    }
}

export class PointerEventWithGesture<G> extends Consumable {
    pointerEvent: PointerEvent
    gesture: G

    constructor(pointerEvent: PointerEvent, gesture: G) {
        super()
        this.pointerEvent = pointerEvent
        this.gesture = gesture
    }
}
