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

/**
 * Audio player state.
 */
export enum AudioState {
    /** No audio loaded or playing */
    IDLE = 0,
    /** Audio is actively playing */
    PLAYING = 1,
    /** Audio playback is paused */
    PAUSED = 2,
    /** Audio playback was stopped */
    STOPPED = 3,
    /** An error occurred */
    ERROR = 4,
}

/**
 * Audio client error codes.
 */
export enum AudioClientErrorCode {
    /** Unknown error */
    UNKNOWN = 0,
    /** Error during audio decoding */
    DECODE_ERROR = 1,
    /** Error during audio playback (device/layer) */
    PLAYBACK_ERROR = 2,
    /** I/O error reading source */
    IO_ERROR = 3,
    /** Play called while already playing */
    ALREADY_PLAYING = 4,
    /** Control called while not playing */
    NOT_PLAYING = 5,
    /** Playback was cancelled by stop() */
    CANCELLED = 6,
    /** Error during seek operation */
    SEEK_ERROR = 7,
}

/**
 * Audio client error class.
 */
export class AudioClientError extends Error {
    readonly errorCode: AudioClientErrorCode

    constructor(message: string, errorCode: AudioClientErrorCode) {
        super(message)
        this.errorCode = errorCode
    }
}
