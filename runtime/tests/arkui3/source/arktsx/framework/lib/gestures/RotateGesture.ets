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
import { angleBetween, lineIntersection, relativeVector } from "./GeometryUtils"
import { Gesture, GestureFilter, GestureType, GestureRecognizer } from "./Gestures"

/** @internal */
export class RotateGesture implements Gesture {
    readonly type: GestureType = GestureType.Rotate
    angle: number

    constructor(angle: number) {
        this.angle = angle
    }

    toString(): string {
        return `RotateGesture(angle=${this.angle})`
    }
}

/** Information about rotation user gives to filter
 *  not suitable gestures by settings boundries
 *  of maximum and minimum angles in degrees */
export interface RotateInfo {
    // @SuppressWarnings("optional-interface-property")
    minAngle?: number
    // @SuppressWarnings("optional-interface-property")
    maxAngle?: number
}

/** @internal */
export class RotateGestureFilter implements GestureFilter<RotateGesture> {
    rotateInfo: RotateInfo

    constructor(rotateInfo: RotateInfo) {
        this.rotateInfo = rotateInfo
    }

    check(gesture: RotateGesture): boolean {
        let maxAngle = this.rotateInfo.maxAngle
        let minAngle = this.rotateInfo.minAngle
        if (maxAngle !== undefined && gesture.angle > maxAngle) {
            return false
        }
        if (minAngle !== undefined && gesture.angle < minAngle) {
            return false
        }
        return true
    }
}

/** @internal */
export class RotateGestureRecognizer implements GestureRecognizer<RotateGesture> {
    static angleThreshold: number = 5.73 // degrees (previously 0.1 radians)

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

            let prevX0 = prevEvent.xValue(0)
            let prevY0 = prevEvent.yValue(0)
            let prevX1 = prevEvent.xValue(1)
            let prevY1 = prevEvent.yValue(1)
            let currX0 = multiEvent.xValue(0)
            let currY0 = multiEvent.yValue(0)
            let currX1 = multiEvent.xValue(1)
            let currY1 = multiEvent.yValue(1)

            let diameterPoint = new Float32Array(2)
            diameterPoint[0] = prevX0.toFloat()
            diameterPoint[1] = prevY0.toFloat()

            let diameterVector = new Float32Array(2)
            diameterVector[0] = (prevX1 - prevX0).toFloat()
            diameterVector[1] = (prevY1 - prevY0).toFloat()

            let newDiameterPoint = new Float32Array(2)
            newDiameterPoint[0] = currX0.toFloat()
            newDiameterPoint[1] = currY0.toFloat()

            let newDiameterVector = new Float32Array(2)
            newDiameterVector[0] = (currX1 - currX0).toFloat()
            newDiameterVector[1] = (currY1 - currY0).toFloat()

            let intersection = lineIntersection(
                diameterPoint,
                diameterVector,
                newDiameterPoint,
                newDiameterVector
            )

            if (intersection) {
                let dp0 = diameterPoint[0]
                let dp1 = diameterPoint[1]
                let dv0 = diameterVector[0]
                let dv1 = diameterVector[1]
                let ix = intersection[0]
                let iy = intersection[1]
                let minX = Math.min(dp0, dp0 + dv0)
                let maxX = Math.max(dp0, dp0 + dv0)

                let minY = Math.min(dp1, dp1 + dv1)
                let maxY = Math.max(dp1, dp1 + dv1)
                if (minX <= ix
                    && ix <= maxX
                    && minY <= iy
                    && iy <= maxY) {
                    // Compute angle change from original position
                    let originalRelativeVector = relativeVector(this.pointerDownSaveSlot!)
                    let currentRelativeVector = relativeVector(multiEvent)
                    let angle = angleBetween(originalRelativeVector, currentRelativeVector) ?? 0
                    if (Math.abs(angle) >= RotateGestureRecognizer.angleThreshold) {
                        console.log(`[RotateGestureRecognizer] angle change detected: ${angle} degrees (threshold=${RotateGestureRecognizer.angleThreshold})`)
                        result = true
                    } else {
                        console.log(`[RotateGestureRecognizer] angle change too small: ${angle} degrees (threshold=${RotateGestureRecognizer.angleThreshold})`)
                        result = false
                    }
                }
            }

            this.pointerMoveSaveSlot = multiEvent
        }

        return result
    }

    toResult(event: PointerEvent): RotateGesture {
        if (!(event instanceof MultiPointerEvent)) {
            return new RotateGesture(0)
        }
        if (!this.pointerDownSaveSlot) {
            return new RotateGesture(0)
        }
        let multiEvent = event
        let originalRelativeVector = relativeVector(this.pointerDownSaveSlot!)
        let currentRelativeVector = relativeVector(multiEvent)
        let angle = angleBetween(originalRelativeVector, currentRelativeVector) ?? 0
        console.log(`[RotateGestureRecognizer] toResult: original vector=(${originalRelativeVector[0]},${originalRelativeVector[1]}) current vector=(${currentRelativeVector[0]},${currentRelativeVector[1]}) angle=${angle} degrees`)

        return new RotateGesture(angle)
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