/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { Data } from './generated'
import { DirectBuffer } from 'arktsx.io'

/**
 * Convert Data to DirectBuffer without transferring ownership.
 * The caller must ensure the Data remains alive while DirectBuffer is used.
 */
export function dataToDirectBufferNoTransfer(data: Data): DirectBuffer {
    // Use writableData() to get pointer to data
    const ptr = data.writableData()
    const size = data.size
    return new DirectBuffer(ptr, size)
}

/**
 * Convert Data to DirectBuffer, direct buffer becomes owner of this data.
 */
export function dataToDirectBuffer(data: Data): DirectBuffer {
    const ptr = data.writableData()
    const size = data.size
    return new DirectBuffer(ptr, size, data)
}
