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

import { MultiPointerEvent, PointerEvent, PointerComplexity, PointerEventType } from "arktsx.graphics"
import { Gesture, GestureFilter, GestureType, GestureRecognizer } from "./Gestures"

/** @internal */
export class TranslateGesture implements Gesture {
    readonly type: GestureType = GestureType.Translate
    xShift: number
    yShift: number

    constructor(xShift: number, yShift: number) {
        this.xShift = xShift
        this.yShift = yShift
    }

    toString(): string {
        return `TranslateGesture(xShift=${this.xShift}, yShift=${this.yShift})`
    }
}

/** Information about rotation user gives to filter
 *  not suitable gestures by settings boundries
 *  of maximum and minimum angles in degrees */
export interface ShiftInfo {
    // @SuppressWarnings("optional-interface-property")
    stepLength?: number
}

/** @internal */
export class TranslateGestureFilter implements GestureFilter<TranslateGesture> {
    translateInfo: ShiftInfo
    private previousAcceptedGesture?: TranslateGesture

    constructor(translateInfo: ShiftInfo) {
        this.translateInfo = translateInfo
    }

    check(gesture: TranslateGesture): boolean {
        // First gesture always passes (no previous to compare against)
        if (!this.previousAcceptedGesture) {
            this.previousAcceptedGesture = gesture
            return true
        }

        let dx = gesture.xShift - this.previousAcceptedGesture!.xShift
        let dy = gesture.yShift - this.previousAcceptedGesture!.yShift
        let shiftLen2 = dx * dx + dy * dy

        let stepLength = this.translateInfo.stepLength
        if (stepLength === undefined) {
            this.previousAcceptedGesture = gesture
            return true
        }
        if (shiftLen2 >= stepLength * stepLength) {
            this.previousAcceptedGesture = gesture
            return true
        }

        return false
    }
}

/** @internal */
export class TranslateGestureRecognizer implements GestureRecognizer<TranslateGesture> {
    static shiftThreshold: int = 5

    pointerDownSaveSlot?: MultiPointerEvent = undefined
    pointerMoveSaveSlot?: MultiPointerEvent = undefined

    isContinuos(): boolean {
        return true
    }

    recognize(event: PointerEvent): boolean {
        if (!(event instanceof MultiPointerEvent)) {
            return false
        }
        let multiEvent = event

        if (multiEvent.type === PointerEventType.Down) {
            this.onDown(multiEvent)
            return false
        }

        if (multiEvent.type === PointerEventType.Up) {
            this.onUp(multiEvent)
            return false
        }

        let result = false

        // @SuppressWarnings("implicit-truthiness")
        if (multiEvent.count() == 2
        && multiEvent.type === PointerEventType.Move
        && this.pointerMoveSaveSlot
        && this.pointerDownSaveSlot
        && this.pointerMoveSaveSlot!.count() == 2
        && this.pointerDownSaveSlot!.count() == 2) {
            let prevEvent = this.pointerMoveSaveSlot!

            let shift = new Float32Array(2)
            let x1 = multiEvent.xValue(1)
            let x0_prev = prevEvent.xValue(0)
            let x0 = multiEvent.xValue(0)
            let x1_prev = prevEvent.xValue(1)
            shift[0] = ((x1 - x0_prev + x0 - x1_prev) / 2).toFloat()
            let y1 = multiEvent.yValue(1)
            let y0_prev = prevEvent.yValue(0)
            let y0 = multiEvent.yValue(0)
            let y1_prev = prevEvent.yValue(1)
            shift[1] = ((y1 - y0_prev + y0 - y1_prev) / 2).toFloat()

            let delta = TranslateGestureRecognizer.shiftThreshold
            let shift0 = shift[0]
            let shift1 = shift[1]

            if (shift0 * shift0 + shift1 * shift1 > delta * delta) {
                result = true
                this.pointerMoveSaveSlot = multiEvent
            }
        }

        return result
    }

    toResult(event: PointerEvent): TranslateGesture {
        if (!(event instanceof MultiPointerEvent) || !this.pointerDownSaveSlot) {
            return new TranslateGesture(0, 0)
        }
        let multiEvent = event
        let prevEvent = this.pointerDownSaveSlot!

        let x1 = multiEvent.xValue(1)
        let x0_prev = prevEvent.xValue(0)
        let x0 = multiEvent.xValue(0)
        let x1_prev = prevEvent.xValue(1)
        let dx = (x1 - x0_prev + x0 - x1_prev) / 2
        let y1 = multiEvent.yValue(1)
        let y0_prev = prevEvent.yValue(0)
        let y0 = multiEvent.yValue(0)
        let y1_prev = prevEvent.yValue(1)
        let dy = (y1 - y0_prev + y0 - y1_prev) / 2

        return new TranslateGesture(dx, dy)
    }

    isConsuming(eventComplexity: PointerComplexity): boolean {
        return eventComplexity == PointerComplexity.MultiPointers
    }

    private onDown(event: MultiPointerEvent) {
        this.pointerDownSaveSlot = event.copy()
        this.pointerMoveSaveSlot = event.copy()
    }

    private onUp(event: MultiPointerEvent) {
        this.pointerDownSaveSlot = event.copy()
    }
}