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

import { PointerEvent, PointerComplexity, Consumable } from "arktsx.graphics"

export enum GestureType {
    Rotate,
    Translate,
    Swipe,
    Pinch,
}

/**
 *  Common interface for gestures, containing accumulated
 *  information about it (such as angle for rotation and etc)
 */
export interface Gesture {
    /** Type of gesture, pass values as (.*)Gesture */
    readonly type: GestureType
}

/**
 *  Filter to avoid recognizing gestures if user is not
 *  interested in specific cases (such as angle in rotation
 *  less then 180 degrees)
 */
export interface GestureFilter<G extends Gesture> {
    /** Return true if gesture fits the condition */
    check(gestureEvent: G): boolean
}

/**
 *  Common interface for all kind of recognizers, where
 *
 *  `Inspected` - type of elements which are going through
 *  inspect to recognize something,
 *
 *  `Result` - type for results which can be provided
 *  if recognition was successful
 */
export interface Recognizer<Inspected, Result> {
    /** Returns true if result of recognition is positive */
    recognize(value: Inspected): boolean
    /** Converts given value to recognized result */
    toResult(value: Inspected): Result
}

export interface GestureRecognizer<G extends Gesture> extends Recognizer<PointerEvent, G> {
    /** Returns recognize gesture as continuos event or not */
    isContinuos(): boolean
    /** Return true if this gesture consume such type of events */
    isConsuming(eventComplexity: PointerComplexity): boolean
}

export class PointerEventWithGesture<G extends Gesture> extends Consumable {
    pointerEvent: PointerEvent
    gesture: G

    constructor(pointerEvent: PointerEvent, gesture: G) {
        super()
        this.pointerEvent = pointerEvent
        this.gesture = gesture
    }
}