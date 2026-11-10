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

import { Assert, Async } from "@koalaui/harness"
import {
    MultiPointerEvent,
    PointerEvent,
    PointerEventType,
    MouseEventButton,
    PointerComplexity
} from "arktsx.graphics"
import { GestureType } from "../../../lib/gestures/Gestures"
import {
    PinchGestureRecognizer,
    PinchGestureFilter,
    PinchInfo,
    PinchGesture
} from "../../../lib/gestures/PinchGesture"
import {
    RotateGestureRecognizer,
    RotateGestureFilter,
    RotateInfo,
    RotateGesture
} from "../../../lib/gestures/RotateGesture"
import {
    TranslateGestureRecognizer,
    TranslateGestureFilter,
    ShiftInfo,
    TranslateGesture
} from "../../../lib/gestures/TranslateGesture"
import {
    SwipeGestureRecognizer,
    SwipeGestureFilter,
    SwipeInfo,
    SwipeGesture,
    SwipeDirection,
    SwipeRecognitionStatus
} from "../../../lib/gestures/SwipeGesture"

// Helper function to create a MultiPointerEvent with two points
function createTwoPointEvent(
    type: PointerEventType,
    x0: int, y0: int,
    x1: int, y1: int,
    globalX: int = 0,
    globalY: int = 0,
    deltaX0: int = 0, deltaY0: int = 0,
    deltaX1: int = 0, deltaY1: int = 0,
    targetPointer: int = 0,
    timestamp: long = 0
): MultiPointerEvent {
    return new MultiPointerEvent(
        [x0, x1],
        [y0, y1],
        globalX,
        globalY,
        [deltaX0, deltaX1],
        [deltaY0, deltaY1],
        targetPointer,
        type,
        timestamp
    )
}

// Helper function to create a single pointer event
function createSinglePointerEvent(
    type: PointerEventType,
    x: int, y: int,
    globalX: int = 0,
    globalY: int = 0,
    deltaX: int = 0,
    deltaY: int = 0,
    timestamp: long = 0
): PointerEvent {
    return new PointerEvent(
        x, y,
        globalX, globalY,
        deltaX, deltaY,
        type,
        MouseEventButton.Unknown,
        timestamp
    )
}

export async function testGestureRecognizers(): Promise<void> {
    await Async.suite("Gesture Recognizers", async () => {
        await Async.test("PinchGestureRecognizer - basic recognition", async () => {
            const recognizer = new PinchGestureRecognizer()

            // Down event with two fingers
            const downEvent = createTwoPointEvent(PointerEventType.Down, 100, 100, 200, 200)
            Assert.isFalse(recognizer.recognize(downEvent), "Down event should not trigger recognition")

            // Move event with pinch (fingers moving apart)
            const moveEvent1 = createTwoPointEvent(PointerEventType.Move, 90, 90, 210, 210)
            Assert.isTrue(recognizer.recognize(moveEvent1), "First move with pinch should be recognized")

            const gesture1 = recognizer.toResult(moveEvent1)
            Assert.equal(gesture1.type, GestureType.Pinch, "Gesture type should be Pinch")
            // zoomValue should not be 1.0 after movement
            Assert.notEqual(gesture1.zoomValue, 1.0, "zoomValue should change")

            // Another move with more pinch
            const moveEvent2 = createTwoPointEvent(PointerEventType.Move, 80, 80, 220, 220)
            Assert.isTrue(recognizer.recognize(moveEvent2), "Second move with pinch should be recognized")

            // Up event
            const upEvent = createTwoPointEvent(PointerEventType.Up, 80, 80, 220, 220)
            Assert.isFalse(recognizer.recognize(upEvent), "Up event should not trigger recognition")
        })

        await Async.test("PinchGestureFilter - filters by min/max zoom", async () => {
            // Filter with minZoomValue 0.8, maxZoomValue 1.2
            const filter = new PinchGestureFilter({ minZoomValue: 0.8, maxZoomValue: 1.2 })

            const gesture1 = new PinchGesture(0.9) // within range
            Assert.isTrue(filter.check(gesture1), "Gesture with zoom 0.9 should pass")

            const gesture2 = new PinchGesture(1.3) // above max
            Assert.isFalse(filter.check(gesture2), "Gesture with zoom 1.3 should fail")

            const gesture3 = new PinchGesture(0.7) // below min
            Assert.isFalse(filter.check(gesture3), "Gesture with zoom 0.7 should fail")

            // Partial filter (no bounds)
            const partialFilter = new PinchGestureFilter({})
            Assert.isTrue(partialFilter.check(gesture1), "Partial filter should accept any zoom")
            Assert.isTrue(partialFilter.check(gesture2), "Partial filter should accept any zoom")
        })

        await Async.test("RotateGestureRecognizer - basic recognition", async () => {
            const recognizer = new RotateGestureRecognizer()

            // Down event with two fingers
            const downEvent = createTwoPointEvent(PointerEventType.Down, 100, 100, 200, 100) // horizontal line
            Assert.isFalse(recognizer.recognize(downEvent), "Down event should not trigger recognition")

            // Move event with rotation (rotate 45 degrees)
            // Start: (100,100)-(200,100) horizontal
            // End: (100,100)-(150,150) diagonal down-right
            const moveEvent = createTwoPointEvent(PointerEventType.Move, 100, 100, 150, 150)
            Assert.isTrue(recognizer.recognize(moveEvent), "Move with rotation should be recognized")

            const gesture = recognizer.toResult(moveEvent)
            Assert.equal(gesture.type, GestureType.Rotate, "Gesture type should be Rotate")
            // Angle should be approximately 45 degrees
            Assert.notEqual(gesture.angle, 0.0, "Angle should change")

            // Up event
            const upEvent = createTwoPointEvent(PointerEventType.Up, 100, 100, 150, 150)
            Assert.isFalse(recognizer.recognize(upEvent), "Up event should not trigger recognition")
        })

        await Async.test("RotateGestureFilter - filters by min/max angle", async () => {
            // Filter with minAngle 10, maxAngle 90
            const filter = new RotateGestureFilter({ minAngle: 10.0, maxAngle: 90.0 })

            const gesture1 = new RotateGesture(45.0) // within range
            Assert.isTrue(filter.check(gesture1), "Gesture with angle 45 should pass")

            const gesture2 = new RotateGesture(5.0) // below min
            Assert.isFalse(filter.check(gesture2), "Gesture with angle 5 should fail")

            const gesture3 = new RotateGesture(100.0) // above max
            Assert.isFalse(filter.check(gesture3), "Gesture with angle 100 should fail")

            // Partial filter (no bounds)
            const partialFilter = new RotateGestureFilter({})
            Assert.isTrue(partialFilter.check(gesture1), "Partial filter should accept any angle")
        })

        await Async.test("TranslateGestureRecognizer - basic recognition", async () => {
            const recognizer = new TranslateGestureRecognizer()

            // Down event with two fingers
            const downEvent = createTwoPointEvent(PointerEventType.Down, 100, 100, 200, 200)
            Assert.isFalse(recognizer.recognize(downEvent), "Down event should not trigger recognition")

            // Move event with translation (both fingers move same direction)
            const moveEvent = createTwoPointEvent(PointerEventType.Move, 110, 110, 210, 210) // shift by (10,10)
            Assert.isTrue(recognizer.recognize(moveEvent), "Move with translation should be recognized")

            const gesture = recognizer.toResult(moveEvent)
            Assert.equal(gesture.type, GestureType.Translate, "Gesture type should be Translate")
            // Shift should be approximately (10,10)
            // Recognizer calculates average shift of both fingers
            Assert.equal(gesture.xShift, 10, "X shift should be 10")
            Assert.equal(gesture.yShift, 10, "Y shift should be 10")

            // Another move with more translation
            const moveEvent2 = createTwoPointEvent(PointerEventType.Move, 120, 120, 220, 220)
            Assert.isTrue(recognizer.recognize(moveEvent2), "Second move with translation should be recognized")

            // Up event
            const upEvent = createTwoPointEvent(PointerEventType.Up, 120, 120, 220, 220)
            Assert.isFalse(recognizer.recognize(upEvent), "Up event should not trigger recognition")
        })

        await Async.test("TranslateGestureFilter - filters by step length", async () => {
            // Filter with stepLength 20
            const filter = new TranslateGestureFilter({ stepLength: 20.0 })

            // First gesture always passes (no previous)
            const gesture1 = new TranslateGesture(5, 5) // length ~7.07
            Assert.isTrue(filter.check(gesture1), "First gesture should pass regardless of step length")

            // Second gesture with small movement
            const gesture2 = new TranslateGesture(6, 6) // length ~8.49, delta from gesture1 ~2.83
            Assert.isFalse(filter.check(gesture2), "Small movement (delta < stepLength) should fail")

            // Third gesture with larger movement
            const gesture3 = new TranslateGesture(30, 30) // length ~42.43, delta from gesture2 ~33.94
            Assert.isTrue(filter.check(gesture3), "Large movement (delta >= stepLength) should pass")

            // Partial filter (no stepLength)
            const partialFilter = new TranslateGestureFilter({})
            Assert.isTrue(partialFilter.check(gesture1), "Partial filter should accept any gesture")
        })

        await Async.test("SwipeGestureRecognizer - basic recognition", async () => {
            const recognizer = new SwipeGestureRecognizer()

            // Down event
            const downEvent = createSinglePointerEvent(PointerEventType.Down, 100, 100)
            Assert.isTrue(recognizer.recognize(downEvent), "Down event should start recognition")

            // Move event (small movement)
            const moveEvent = createSinglePointerEvent(PointerEventType.Move, 120, 100) // right 20px
            Assert.isTrue(recognizer.recognize(moveEvent), "Move event should continue recognition")

            // Up event with significant horizontal movement (swipe right)
            const upEvent = createSinglePointerEvent(PointerEventType.Up, 180, 100) // right 80px total
            Assert.isTrue(recognizer.recognize(upEvent), "Up event with swipe should complete recognition")

            const gesture = recognizer.toResult(upEvent)
            Assert.equal(gesture.type, GestureType.Swipe, "Gesture type should be Swipe")
            Assert.equal(gesture.swipeStatus, SwipeRecognitionStatus.Recognized, "Swipe should be recognized")
            Assert.equal(gesture.direction, SwipeDirection.RIGHT, "Direction should be RIGHT")
            Assert.equal(gesture.shiftX, 80, "ShiftX should be 80")
            Assert.equal(gesture.shiftY, 0, "ShiftY should be 0")

            // Reset for vertical swipe
            const recognizer2 = new SwipeGestureRecognizer()
            const down2 = createSinglePointerEvent(PointerEventType.Down, 100, 100)
            recognizer2.recognize(down2)
            // Need at least one Move event for swipe recognition
            const move2 = createSinglePointerEvent(PointerEventType.Move, 100, 100)
            recognizer2.recognize(move2)
            const up2 = createSinglePointerEvent(PointerEventType.Up, 100, 50) // up 50px
            recognizer2.recognize(up2)
            const gesture2 = recognizer2.toResult(up2)
            Assert.equal(gesture2.direction, SwipeDirection.UP, "Vertical upward swipe should be UP")
        })

        await Async.test("SwipeGestureFilter - filters by direction", async () => {
            // Filter for right swipes only
            const filter = new SwipeGestureFilter({ direction: SwipeDirection.RIGHT })

            const rightSwipe = new SwipeGesture(SwipeDirection.RIGHT, SwipeRecognitionStatus.Recognized)
            Assert.isTrue(filter.check(rightSwipe), "Right swipe should pass")

            const leftSwipe = new SwipeGesture(SwipeDirection.LEFT, SwipeRecognitionStatus.Recognized)
            Assert.isFalse(filter.check(leftSwipe), "Left swipe should fail")

            // Partial filter (no direction)
            const partialFilter = new SwipeGestureFilter({})
            Assert.isTrue(partialFilter.check(rightSwipe), "Partial filter should accept any direction")
            Assert.isTrue(partialFilter.check(leftSwipe), "Partial filter should accept any direction")
        })

        await Async.test("Gesture recognizer consumption flags", async () => {
            const pinchRecognizer = new PinchGestureRecognizer()
            const rotateRecognizer = new RotateGestureRecognizer()
            const translateRecognizer = new TranslateGestureRecognizer()
            const swipeRecognizer = new SwipeGestureRecognizer()

            // Multi-pointer gestures should consume multi-pointer events
            Assert.isTrue(pinchRecognizer.isConsuming(PointerComplexity.MultiPointers),
                "Pinch should consume multi-pointer events")
            Assert.isTrue(rotateRecognizer.isConsuming(PointerComplexity.MultiPointers),
                "Rotate should consume multi-pointer events")
            Assert.isTrue(translateRecognizer.isConsuming(PointerComplexity.MultiPointers),
                "Translate should consume multi-pointer events")
            Assert.isFalse(pinchRecognizer.isConsuming(PointerComplexity.SinglePointer),
                "Pinch should not consume single-pointer events")

            // Swipe should consume single-pointer events
            Assert.isTrue(swipeRecognizer.isConsuming(PointerComplexity.SinglePointer),
                "Swipe should consume single-pointer events")
            Assert.isFalse(swipeRecognizer.isConsuming(PointerComplexity.MultiPointers),
                "Swipe should not consume multi-pointer events")
        })

        await Async.test("Gesture recognizer continuous flags", async () => {
            const pinchRecognizer = new PinchGestureRecognizer()
            const rotateRecognizer = new RotateGestureRecognizer()
            const translateRecognizer = new TranslateGestureRecognizer()
            const swipeRecognizer = new SwipeGestureRecognizer()

            // Pinch, rotate, translate are continuous
            Assert.isTrue(pinchRecognizer.isContinuos(), "Pinch should be continuous")
            Assert.isTrue(rotateRecognizer.isContinuos(), "Rotate should be continuous")
            Assert.isTrue(translateRecognizer.isContinuos(), "Translate should be continuous")

            // Swipe is continuous only during recognition process
            Assert.isFalse(swipeRecognizer.isContinuos(), "Swipe should not be continuous initially")

            // After down event, swipe becomes continuous
            const swipeRecognizer2 = new SwipeGestureRecognizer()
            const downEvent = createSinglePointerEvent(PointerEventType.Down, 100, 100)
            swipeRecognizer2.recognize(downEvent)
            Assert.isTrue(swipeRecognizer2.isContinuos(), "Swipe should be continuous during recognition")
        })
    })
}
