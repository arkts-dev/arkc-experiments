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

import { MultiPointerEvent, PointerEvent, PointerEventType, PointerComplexity } from "arktsx.graphics"
import { length, relativeVector } from "./GeometryUtils"
import { Gesture, GestureFilter, GestureType, GestureRecognizer } from "./Gestures"

/** @internal */
export class PinchGesture implements Gesture {
    readonly type: GestureType = GestureType.Pinch
    zoomValue: number

    constructor(zoomValue: number) {
        this.zoomValue = zoomValue
    }

    toString(): string {
        return `PinchGesture(zoomValue=${this.zoomValue})`
    }
}

/**
 *  Information about pinch user gives to filter
 *  not suitable gestures by settings boundries
 *  of maximum and minimum zoom levels
 */
export interface PinchInfo {
    // @SuppressWarnings("optional-interface-property")
    minZoomValue?: number
    // @SuppressWarnings("optional-interface-property")
    maxZoomValue?: number
}

/** @internal */
export class PinchGestureFilter implements GestureFilter<PinchGesture> {
    pinchInfo: PinchInfo

    constructor(pinchInfo: PinchInfo) {
        this.pinchInfo = pinchInfo
    }

    check(gesture: PinchGesture): boolean {
        let maxZoom = this.pinchInfo.maxZoomValue
        if (maxZoom !== undefined && gesture.zoomValue > maxZoom) {
            return false
        }
        let minZoom = this.pinchInfo.minZoomValue
        if (minZoom !== undefined && gesture.zoomValue < minZoom) {
            return false
        }
        return true
    }

}

/** @internal */
export class PinchGestureRecognizer implements GestureRecognizer<PinchGesture> {
    static zoomChangeThreshold: number = 0.05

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

            let prevGesture = this.toResult(prevEvent)
            let currGesture = this.toResult(multiEvent)

            if (Math.abs(currGesture.zoomValue - prevGesture.zoomValue)
                >= PinchGestureRecognizer.zoomChangeThreshold) {
                console.log(`[PinchGestureRecognizer] zoom change detected: ${prevGesture.zoomValue} -> ${currGesture.zoomValue} (delta=${Math.abs(currGesture.zoomValue - prevGesture.zoomValue)})`)
                result = true
            } else {
                console.log(`[PinchGestureRecognizer] zoom change too small: ${prevGesture.zoomValue} -> ${currGesture.zoomValue} (delta=${Math.abs(currGesture.zoomValue - prevGesture.zoomValue)}, threshold=${PinchGestureRecognizer.zoomChangeThreshold})`)
            }

            this.pointerMoveSaveSlot = multiEvent
        }

        return result
    }

    toResult(event: PointerEvent): PinchGesture {
        if (!(event instanceof MultiPointerEvent) || !this.pointerDownSaveSlot) {
            return new PinchGesture(1.0)
        }
        let multiEvent = event
        let originalRelativeVector = relativeVector(this.pointerDownSaveSlot!)
        let currentRelativeVector = relativeVector(multiEvent)
        let currX = currentRelativeVector[0]
        let currY = currentRelativeVector[1]
        let origX = originalRelativeVector[0]
        let origY = originalRelativeVector[1]
        let zoom = length(currX, currY) / length(origX, origY)
        console.log(`[PinchGestureRecognizer] toResult: original vector=(${origX},${origY}) current vector=(${currX},${currY}) zoom=${zoom}`)

        return new PinchGesture(zoom)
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