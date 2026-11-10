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

import { Point2D, Rect2D } from 'arktsx.cv'

// Which eye closed. LEFT/RIGHT are always from the *user's* point of view, not
// the camera's — the tracker un-mirrors the frame-space eye before reporting, so
// WinkSide.RIGHT means the user winked their right eye regardless of whether the
// preview is mirrored. BLINK means both eyes closed together.
export enum WinkSide {
    LEFT,
    RIGHT,
    BLINK
}

// A single blink/wink gesture, emitted once on the reopening edge (when both
// eyes are open again) so that a blink whose eyelids close a frame apart is not
// misread as two winks. The consumer reads and clears it.
export class WinkEvent {
    side: WinkSide

    constructor(side: WinkSide) {
        this.side = side
    }
}

// Which head gesture fired. NOD is a pitch excursion down (chin down / "yes"),
// NOD_UP the mirror (chin up). A shake is a yaw excursion that reverses direction,
// reported by which way it started: SHAKE_RIGHT begins toward the user's right
// (then comes back left), SHAKE_LEFT begins toward the left (then back right).
export enum HeadGesture {
    NOD,
    NOD_UP,
    SHAKE_RIGHT,
    SHAKE_LEFT
}

// A single head-movement gesture, emitted once when the head returns to rest.
// The consumer reads and clears it.
export class HeadEvent {
    gesture: HeadGesture

    constructor(gesture: HeadGesture) {
        this.gesture = gesture
    }
}

// A completed smile episode: mouth-corner spread rose above the user's
// resting baseline for at least the minimum duration and has relaxed again.
// Emitted once per smile (read-and-clear), like WinkEvent/HeadEvent.
// `intensity` is the peak continuous smile value [0,1] of the episode.
export class SmileEvent {
    intensity: float

    constructor(intensity: float) {
        this.intensity = intensity
    }
}

export enum GazeMode {
    GEOMETRIC,
    NEURAL,
    IRIS
}

// A gaze position event delivered to OnGaze/OnWink handlers, in normalized
// window coordinates [0,1]. `radius` is the "spot of gaze": the radius of the
// disc the user is probably looking at, also normalized. It grows when the
// estimate is uncertain or moving and shrinks when the gaze is settled, so a
// consumer can target by overlap instead of trusting a single noisy point.
export class GazeEvent {
    x: float
    y: float
    radius: float

    constructor(x: float, y: float, radius: float = 0.0f) {
        this.x = x
        this.y = y
        this.radius = radius
    }
}

// Delivered to OnWink/OnBlink: where the user was looking when the gesture
// completed, plus which eye closed. Carrying the side here means a handler never
// has to reach back into GazeController state to find out what just happened.
export class WinkGazeEvent extends GazeEvent {
    side: WinkSide

    constructor(x: float, y: float, side: WinkSide, radius: float = 0.0f) {
        super(x, y, radius)
        this.side = side
    }
}

// Delivered to OnSmile handlers: where the user was looking when the smile
// completed, plus the episode's peak smile intensity.
export class SmileGazeEvent extends GazeEvent {
    intensity: float

    constructor(x: float, y: float, intensity: float, radius: float = 0.0f) {
        super(x, y, radius)
        this.intensity = intensity
    }
}

// A snapshot of all continuous tracking signals for one processed camera
// frame, delivered to OnGazeFrame handlers on the UI thread after the
// controller's states are updated. Unlike the discrete events above, this
// fires every frame — the "mirror tick" for consumers that continuously
// mirror the user (head pose, eye openness, mouth smile, gaze point, face
// position). faceBox === undefined means no face was detected in this frame.
export class GazeFrame {
    gazePoint: Point2D | undefined
    faceBox: Rect2D | undefined
    headYaw: float
    headPitch: float
    eyeOpenness: float
    eyeOpennessLeft: float
    eyeOpennessRight: float
    mouthSmile: float
    imageWidth: float
    imageHeight: float

    constructor(
        gazePoint: Point2D | undefined,
        faceBox: Rect2D | undefined,
        headYaw: float,
        headPitch: float,
        eyeOpenness: float,
        eyeOpennessLeft: float,
        eyeOpennessRight: float,
        mouthSmile: float,
        imageWidth: float,
        imageHeight: float
    ) {
        this.gazePoint = gazePoint
        this.faceBox = faceBox
        this.headYaw = headYaw
        this.headPitch = headPitch
        this.eyeOpenness = eyeOpenness
        this.eyeOpennessLeft = eyeOpennessLeft
        this.eyeOpennessRight = eyeOpennessRight
        this.mouthSmile = mouthSmile
        this.imageWidth = imageWidth
        this.imageHeight = imageHeight
    }
}

// Configuration for a gaze session.
export class GazeOptions {
    cameraPath: string   // device path (see @arktsx/camera), or empty for default
    mode: GazeMode       // detector mode
    width: int           // capture width
    height: int          // capture height
    modelDir: string     // directory holding the SCRFD/iris/L2CS model files
    debug: boolean       // enable diagnostic logging from the tracker
    frameStride: int     // process one frame in every frameStride (apps feeding their own camera use this to bound GPU load; the busy-flag self-throttle only caps the rate from above)

    constructor(cameraPath: string, mode: GazeMode, width: int, height: int, modelDir: string = "../cv/models", debug: boolean = false, frameStride: int = 4) {
        this.cameraPath = cameraPath
        this.mode = mode
        this.width = width
        this.height = height
        this.modelDir = modelDir
        this.debug = debug
        this.frameStride = frameStride
    }
}
