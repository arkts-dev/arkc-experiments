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

import { WakeupHub } from 'arktsx.io';
import {
    HttpClientInterface,
    RequestOptions,
    HttpResponse,
    BinaryHttpResponse,
    UploadSource,
} from "../"
import { WebSocketStream } from "./websocket"

export declare class HttpClient implements HttpClientInterface {
    constructor(hub?: WakeupHub)
    shutdown(): void
    Get(url: string, options?: RequestOptions): Promise<HttpResponse>
    Post(url: string, body: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    Put(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    Patch(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    Delete(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    GetBinary(url: string, options?: RequestOptions): Promise<BinaryHttpResponse>
    PostBinary(url: string, body: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    PutBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    PatchBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    DeleteBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    request(url: string, method?: string, options?: RequestOptions): Promise<HttpResponse>
    binaryRequest(url: string, method?: string, options?: RequestOptions): Promise<BinaryHttpResponse>
    WebSocket(url: string, protocols?: string[], headers?: string[]): Promise<WebSocketStream>
}
