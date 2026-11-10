/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { RepeatByArray, toCallsiteID, rememberDisposable } from "arkui.incremental.runtime"
import { JsonAccumulatingReader } from "arktsx.io"
import { ApplicationContext, withTheme, SizePolicy, Column as ArkColumn, Theme } from "arktsx.ui"
import { Surface } from "../surface"
import { SurfaceManager, currentSurfaceManager } from "../surfaceManager"
import { SurfaceReaderScope } from "../surfaceFromReader"
import { A2UIThemeLight } from "../a2uiTheme"
import { BlockingChunkReader, NullWriter } from "./blockingReader"

/**
 * Holds a BlockingChunkReader and the SurfaceManager reference discovered
 * inside the @memo render tree. Created by the caller (which owns lifecycle),
 * passed into A2uiStreamHost (which sets `manager`), and read by the caller
 * from event handlers for cleanup between file selections.
 */
export class StreamSource {
    readonly reader: BlockingChunkReader
    manager: SurfaceManager | undefined = undefined

    constructor(reader: BlockingChunkReader) {
        this.reader = reader
    }
}

/**
 * Renders A2UI surfaces from a StreamSource under the given theme
 * (undefined falls back to A2UIThemeLight).
 *
 * Sets `source.manager` when the SurfaceManager becomes available inside
 * the @memo render tree, so the caller can call `source.manager?.cleanup()`
 * from plain event handlers — no module-level globals needed.
 */
@memo
export function A2uiStreamHost(_app: ApplicationContext, source: StreamSource, theme: Theme | undefined): void {
    const reader = rememberDisposable<JsonAccumulatingReader>(
        () => new JsonAccumulatingReader(source.reader),
        (r?: JsonAccumulatingReader) => { r?.close() })
    const writer = rememberDisposable<NullWriter<jsonx.JsonElement>>(
        () => new NullWriter<jsonx.JsonElement>(),
        (w?: NullWriter<jsonx.JsonElement>) => { w?.close() })

    withTheme(theme ?? A2UIThemeLight) {
        SurfaceReaderScope(reader, writer, false) {
            const manager = currentSurfaceManager()
            source.manager = manager
            ArkColumn({ sizePolicy: SizePolicy.Stretched }) {
                RepeatByArray(manager.surfaceIds.value,
                    (id: string, index: int) => toCallsiteID(id),
                    (id: string, index: int) => { Surface(id) })
            }
        }
    }
}
