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

import { CameraInfo } from "./types"
import { Camera, isValidDevicePath, getCameraMaxWidth, getCameraMaxHeight } from "./camera"

export { CameraInfo, CameraPosition, CameraStatus, FrameData, FrameCallback } from "./types"
export { Camera, isValidDevicePath, getCameraMaxWidth, getCameraMaxHeight }

export function getCameraDevices(): CameraInfo[] {
    return Camera.enumerateDevices()
}

export function openCamera(id: string, width: int, height: int): Camera | undefined {
    const cam = new Camera(id)
    if (cam.open(width, height) !== 0) return undefined
    return cam
}
