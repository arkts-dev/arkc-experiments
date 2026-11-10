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

import { DataBuffer } from "arktsx.io"
import { WebSocketStreamInterface } from "../"
import { HttpClient } from "./client"

export declare class WebSocketStream implements WebSocketStreamInterface {
    constructor(client: HttpClient)
    connect(url: string, protocols?: string[], headers?: string[]): Promise<void>
    read(buffer: DataBuffer, offset: int): Promise<int>
    write(buffer: DataBuffer, offset: int, count: int): Promise<int>
    writeText(buffer: DataBuffer, offset: int, count: int): Promise<int>
    close(): Promise<void>
    static generateWebSocketKey(): string
}
