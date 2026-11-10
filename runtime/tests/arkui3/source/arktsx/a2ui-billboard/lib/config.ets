/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { Process } from "arktsx.io"

/** Billboard smarty endpoint — the URL path is what identifies the client as a billboard to the server. */
export const DEFAULT_BILLBOARD_URL: string = "ws://localhost:4000/smarty/ws/billboard"

/** SMARTY_URL env overrides the endpoint (ws://host:port/smarty/ws/billboard). */
export function billboardServerUrl(): string {
    const fromEnv = Process.current().getEnv("SMARTY_URL")
    if (fromEnv !== undefined && fromEnv.length > 0) return fromEnv
    return DEFAULT_BILLBOARD_URL
}
