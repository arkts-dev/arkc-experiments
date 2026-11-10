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
 * Platform facade exports.
 *
 * Re-exports the platform-declared types.  In the `common` compile unit the
 * types come from the declaration file (client.d.ets).  In a concrete
 * platform compile unit (linux, ohos, …) the build system
 * maps `arktsx.http-client/platform` to the real platform source folder, so
 * code in those folders is the actual implementation — these files are never
 * compiled in that context.
 */

export * from "./client"
export * from "./websocket"
