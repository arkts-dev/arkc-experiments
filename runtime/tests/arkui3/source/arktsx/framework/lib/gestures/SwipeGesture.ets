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

import { PointerEvent as CommonPointerEvent, PointerComplexity, PointerEventType } from "arktsx.graphics"
import { pointersDifference } from "./GeometryUtils"
import { Gesture, GestureFilter, GestureType, GestureRecognizer } from "./Gestures"

export enum SwipeDirection {
    LEFT,
    RIGHT,
    UP,
    DOWN,
    UNKNOWN
}

/** @internal */
export class SwipeGesture implements Gesture {
    readonly type: GestureType = GestureType.Swipe
    readonly direction: SwipeDirection
    readonly swipeStatus: SwipeRecognitionStatus
    shiftX?: number
    shiftY?: number

    constructor(direction: SwipeDirection, swipeStatus: SwipeRecognitionStatus) {
        this.direction = direction
        this.swipeStatus = swipeStatus
    }

    toString(): string {
        return `SwipeGesture(direction=${SwipeDirection[this.direction]}, status=${SwipeRecognitionStatus[this.swipeStatus]})`
    }
}

/** Information about swipe user gives to filter
 *  not suitable gestures by settings direction
 *  of swipe */
export interface SwipeInfo {
    // @SuppressWarnings("optional-interface-property")
    direction?: SwipeDirection
}

/** @internal */
export class SwipeGestureFilter implements GestureFilter<SwipeGesture> {
    swipeInfo: SwipeInfo

    constructor(swipeInfo: SwipeInfo) {
        this.swipeInfo = swipeInfo
    }

    check(gesture: SwipeGesture): boolean {
        let direction = this.swipeInfo.direction
        return (direction == undefined) || (direction == gesture.direction)
    }
}

export enum SwipeRecognitionStatus {
    NotRecognizing,
    InProcess,
    Recognized,
    RecognitionFailed
}

/** @internal */
export class SwipeGestureRecognizer implements GestureRecognizer<SwipeGesture> {
    static thresholdRation: int = 2

    pointerDownSaveSlot?: CommonPointerEvent = undefined
    pointerMoveSaveSlot?: CommonPointerEvent = undefined
    recognitionStatus: SwipeRecognitionStatus = SwipeRecognitionStatus.NotRecognizing

    isContinuos(): boolean {
        return this.recognitionStatus == SwipeRecognitionStatus.InProcess
    }

    recognize(event: CommonPointerEvent): boolean {
        if (event.type === PointerEventType.Down) {
            this.pointerDownSaveSlot = event
            this.recognitionStatus = SwipeRecognitionStatus.InProcess
            return true
        }

        if (event.type === PointerEventType.Move) {
            if (!this.pointerDownSaveSlot) {
                this.recognitionStatus = SwipeRecognitionStatus.RecognitionFailed
                return false
            }
            this.pointerMoveSaveSlot = event
            this.recognitionStatus = SwipeRecognitionStatus.InProcess
            return true
        }

        if (event.type === PointerEventType.Up) {
            this.recognitionStatus = SwipeRecognitionStatus.RecognitionFailed
            if (this.pointerMoveSaveSlot != undefined
                && this.pointerDownSaveSlot != undefined) {
                let downSlot = this.pointerDownSaveSlot!
                let diff = pointersDifference(event, downSlot)
                let diff0 = diff[0]
                let dx = diff0[0]
                let dy = diff0[1]
                if (dx != 0 && dy != 0) {
                    let ratio = Math.abs(dx) / Math.abs(dy)
                    if (ratio >= SwipeGestureRecognizer.thresholdRation ||
                        1 / ratio >= SwipeGestureRecognizer.thresholdRation) {
                        this.recognitionStatus = SwipeRecognitionStatus.Recognized
                    }
                } else {
                    if (dx != 0 || dy != 0) {
                        this.recognitionStatus = SwipeRecognitionStatus.Recognized
                    }
                }
                this.pointerMoveSaveSlot = undefined
            }
            return true
        }

        this.recognitionStatus = SwipeRecognitionStatus.NotRecognizing
        return false
    }

    toResult(event: CommonPointerEvent): SwipeGesture {
        if (this.recognitionStatus == SwipeRecognitionStatus.InProcess ||
            this.recognitionStatus == SwipeRecognitionStatus.Recognized ||
            this.recognitionStatus == SwipeRecognitionStatus.RecognitionFailed) {
            if (this.pointerDownSaveSlot) {
                let downSlot = this.pointerDownSaveSlot!
                let diff = pointersDifference(event, downSlot)
                let diff0 = diff[0]
                let dx = diff0[0]
                let dy = diff0[1]
                let dir = SwipeDirection.UNKNOWN
                if (this.recognitionStatus == SwipeRecognitionStatus.Recognized) {
                    if (Math.abs(dx) > Math.abs(dy)) {
                        dir = dx > 0 ? SwipeDirection.RIGHT : SwipeDirection.LEFT
                    } else {
                        dir = dy > 0 ? SwipeDirection.DOWN : SwipeDirection.UP
                    }
                }
                if (this.recognitionStatus == SwipeRecognitionStatus.RecognitionFailed ||
                    this.recognitionStatus == SwipeRecognitionStatus.Recognized) {
                    this.pointerDownSaveSlot = undefined
                }
                let gesture = new SwipeGesture(dir, this.recognitionStatus)
                gesture.shiftX = dx
                gesture.shiftY = dy
                return gesture
            } else {
                return new SwipeGesture(SwipeDirection.UNKNOWN, SwipeRecognitionStatus.NotRecognizing)
            }
        } else {
            return new SwipeGesture(SwipeDirection.UNKNOWN, this.recognitionStatus)
        }
    }

    isConsuming(eventComplexity: PointerComplexity): boolean {
        return eventComplexity == PointerComplexity.SinglePointer
    }
}