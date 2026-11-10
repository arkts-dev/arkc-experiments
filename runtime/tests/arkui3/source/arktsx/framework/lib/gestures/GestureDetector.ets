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

import { PointerEvent, PointerEventType, MouseEventButton } from "arktsx.graphics"
import { pointersDifference } from "./GeometryUtils"
import { Gesture, GestureRecognizer } from "./Gestures"

/**
 *  Detector of existing gestures
 */
export class GestureDetector {
    static lengthThreshold: number = 10

    private gestureThrottleMs = 80
    private lastTimestamp: long = 0

    knownGestureRecognizers: Array<GestureRecognizer<Gesture>>
    lastGestureRecognizers: Array<boolean>

    constructor(knownGestureRecognizers: Array<GestureRecognizer<Gesture>>) {
        this.knownGestureRecognizers = knownGestureRecognizers
        this.lastGestureRecognizers = new Array<boolean>(knownGestureRecognizers.length, () => false)
        this.pointerMoveSaveSlot = this.defaultMove()
    }

    pointerMoveSaveSlot: PointerEvent

    /** Try to detect any of known gestures and return event with gesture on success */
    public detect(event: PointerEvent): Array<Gesture> {
        let isItTimeToUpdate = (event.timestamp - this.lastTimestamp) > this.gestureThrottleMs
        let isItShort = event.type == PointerEventType.Move && this.isMoveShort(this.pointerMoveSaveSlot, event)

        let results: Array<Gesture> = []

        if (event.type != PointerEventType.Move || (isItTimeToUpdate && !isItShort)) {
            this.lastTimestamp = event.timestamp
            results = this.checkEachRecognizer(event)
        } else if (
            (isItTimeToUpdate && isItShort)
            || (event.type == PointerEventType.Move && !isItTimeToUpdate)) {
            results = this.repeatPreviousResult(event)
        }

        if (isItTimeToUpdate) {
            this.lastTimestamp = event.timestamp
            this.pointerMoveSaveSlot = event.copy()
        }

        return results
    }

    private checkEachRecognizer(event: PointerEvent): Array<Gesture> {
        let results: Array<Gesture> = new Array<Gesture>()
        for (let i = 0; i < this.knownGestureRecognizers.length; i++) {
            let recognizer = this.knownGestureRecognizers[i]
            this.lastGestureRecognizers[i] = false
            if (recognizer.isConsuming(event.complexity) && recognizer.recognize(event)) {
                this.lastGestureRecognizers[i] = true
                results.push(recognizer.toResult(event))
            }
        }

        return results
    }

    private repeatPreviousResult(event: PointerEvent): Array<Gesture> {
        let results: Array<Gesture> = new Array<Gesture>()
        for (let i = 0; i < this.lastGestureRecognizers.length; i++) {
            if (this.lastGestureRecognizers[i]) {
                let recognizer = this.knownGestureRecognizers[i]
                if (recognizer.isContinuos()) {
                    results.push(recognizer.toResult(event))
                }
            }
        }
        return results
    }

    private isMoveShort(from: PointerEvent, to: PointerEvent): boolean {
        let diffs = pointersDifference(from, to)
        let length2s = new Array<number>(diffs.length).fill(0)

        for (let i = 0; i < diffs.length; i++) {
            let x = diffs[i][0]
            let y = diffs[i][1]
            length2s[i] = x * x + y * y
        }

        let threshold2 = GestureDetector.lengthThreshold * GestureDetector.lengthThreshold

        return length2s.every(l2 => l2 <= threshold2)
    }

    private defaultMove(): PointerEvent {
        return new PointerEvent(
            0,
            0,
            0,
            0,
            0,
            0,
            PointerEventType.Move,
            MouseEventButton.Unknown,
            0
        )
    }
}