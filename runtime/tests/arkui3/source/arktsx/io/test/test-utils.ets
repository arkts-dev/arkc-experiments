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

// File open flags (from fcntl.h)
export namespace OpenFlags {
    // Access modes (choose one)
    export const O_RDONLY: int = 0
    export const O_WRONLY: int = 1
    export const O_RDWR: int = 2

    // Creation and status flags (can be OR'd)
    export const O_CREAT: int = 64
    export const O_TRUNC: int = 512
}

// File mode/permission bits (from stat.h)
export namespace FileMode {
    export const S_IRUSR: int = 256    // 0400 - user read permission
    export const S_IWUSR: int = 128    // 0200 - user write permission
}