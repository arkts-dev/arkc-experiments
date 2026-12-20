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

export * from "./text"
export * from "./image"
export * from "./image-map"
export * from "./icon"
export * from "./video"
export * from "./audioplayer"
export * from "./layout"
export * from "./row"
export * from "./column"
export * from "./list"
export * from "./adaptiveGrid"
export * from "./card"
export * from "./cardkit/fixedCard"
export * from "./tabs"
export * from "./modal"
export * from "./swiper"
export * from "./divider"
export * from "./button"
export * from "./textfield"
export * from "./checkbox"
export * from "./choicepicker"
export * from "./slider"
export * from "./datetimeinput"
export * from "./calendar"
export * from "./types"
export * from "./renderer"
export * from "./surface"
export * from "./a2uiParser"
export * from "./surfaceManager"
export * from "./state"
export * from "./system-prompt"
export * from "./compact-system-prompt"
export * from "./streamProcessor"
export * from "./parser"
export * from "./surfaceFromReader"
export * from "./a2uiCommandReader"
export * from "./streamedApp"
export * from "./smartyInteractiveStream"
export * from "./map"
export * from "./stocks"
export * from "./weather"
export * from "./a2uiTheme"
export { A2UIImage } from "./image"
export { A2UIWeather } from "./weather"
export * from "./a2uiThemeMaker"
export * from "./catalog/catalog"
export * from "./catalog/catalogs"
// Extended-protocol parse helpers (parseStylesField, EventHandlerChain, …) —
// reused by downstream catalogs built on top of the extended protocol
// (e.g. arktsx.a2ui.billboard).
export * from "./extended/common"
export * from "./styles/styleParser"
export * from "./styles/styleApplier"
export * from "./errors"
export * from "./schema/schemaValidator"
export * from "./surfaceController"
// Case-file loading + headless-host plumbing (moved from a2ui-browser so any
// harness can drive the renderer — the browser keeps a thin theme wrapper).
export * from "./cases/caseLoader"
export * from "./cases/blockingReader"
export * from "./cases/harnessCommon"
export * from "./cases/streamHost"
// Aesthetics scoring moved to arktsx.aesthetics (a2ui stays a renderer plus the
// shared case-file/headless-host plumbing above); the walker handles generic
// framework trees and lives there too.

export * from "./paletteTheme"
