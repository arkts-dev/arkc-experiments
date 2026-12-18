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
 * Common (platform-agnostic) HTTP client types and interfaces
 *
 * This module exports:
 * - Interfaces: HttpClientInterface, HttpStreamInterface
 * - Types: RequestOptions, HttpResponse, BinaryHttpResponse
 * - Upload sources: UploadSource, StringUploadSource, BufferUploadSource
 * - Utilities: BinaryReader, encodeStringToDataBuffer
 *
 * Platform-specific implementations (HttpClient, WebSocketStream) are
 * provided by platform modules and selected at compile time via arktsconfig.
 */

export * from "./types"
export * from "./binary-reader"
export * from "./upload"
export * from "./log-sink"

export * from "arktsx.http-client/platform"
