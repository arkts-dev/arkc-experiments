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

export enum SurfaceErrorCode {
    NO_ERROR = 0,
    NO_SURFACE_MATCHED = 1001,
    NATIVE_PROCESS_FAILED = 1002,
    UNSUPPORTED_PROTOCOL_VERSION = 1003,
    FALLBACK_WARNING = 1101,
    SCHEMA_WARNING = 2001,
    ACTION_NOT_REGISTER = 3001,
    LOCAL_FUNCTION = 3101,
    MULTI_SURFACE_DISABLED = 11001,
    MULTI_SURFACE_ONLY_ONE_SURFACE = 11002,
    MULTI_SURFACE_EMPTY_STACK = 11003,
    MULTI_SURFACE_MAX_SURFACE_LIMIT_REACHED = 11004,
    MULTI_SURFACE_ALREADY_EXISTS = 11005,
}

export enum SurfaceEventType {
    SURFACE_CREATED = 0,
    SURFACE_COMPONENTS_UPDATED = 1,
    SURFACE_DATA_MODEL_UPDATED = 2,
    SURFACE_DELETED = 3,
}

export class SurfaceResult {
    code: SurfaceErrorCode = SurfaceErrorCode.NO_ERROR
    message: string = ""
}
