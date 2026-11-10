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

import { DirectBuffer } from "arktsx.io"

export enum CameraPosition {
    UNSPECIFIED = 0,
    FRONT = 1,
    BACK = 2,
    EXTERNAL = 3
}

export enum CameraStatus {
    AVAILABLE = 0,
    UNAVAILABLE = 1
}

export class CameraInfo {
    id: string
    name: string
    position: CameraPosition
    status: CameraStatus

    constructor(id: string, name: string, position: CameraPosition, status: CameraStatus) {
        this.id = id
        this.name = name
        this.position = position
        this.status = status
    }
}

// One camera frame in RGBA_8888. The buffer is owned by the Camera that
// produced it and reused (preview buffers rotate through a small pool, still
// frames reuse a single full-res buffer): consume or copy the pixels before
// the next frame/captureStill/close — do not close the buffer yourself.
export class FrameData {
    data: DirectBuffer
    width: int
    height: int
    timestamp: number

    constructor(data: DirectBuffer, width: int, height: int, timestamp: number) {
        this.data = data
        this.width = width
        this.height = height
        this.timestamp = timestamp
    }
}

export type FrameCallback = (frame: FrameData) => void
