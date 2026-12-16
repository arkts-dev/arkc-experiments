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

import { memo } from 'arkui.incremental.runtime.annotations'
import { RepeatByArray, remember, toCallsiteID } from 'arkui.incremental.runtime'
import {
    rememberReader,
    rememberPushReader,
    SizePolicy,
    Column as ArkColumn,
    OnAppear
} from "arktsx.ui"
import { Reader, Writer, PushReader, MonitoringJsonReader, MonitoringWriter, JsonAccumulatingReader } from "arktsx.io"
import {
    SurfaceManager,
    SurfaceServerActionCallback,
    currentSurfaceManager,
    SurfaceCommand
} from "./surfaceManager"
import { SurfaceCommandReader } from "./a2uiCommandReader"
import { ServerAction } from "./types"
import { Surface, SurfaceRoot } from "./surface"


/**
 * SurfaceFromReader component that consumes a Reader<jsonx.JsonElement> and processes
 * A2UI commands from it, updating the corresponding surfaces.
 * Server actions are written to the provided Writer<jsonx.JsonElement> (as JSON).
 * Automatically renders surfaces created by the command stream.
 * @deprecated
 */
@memo // REMOVE THIS FUNCTION, LET THE CLIENT DESIDE HOW SURFACES MUST BE RENDERED
export function SurfacesFromReader(reader: Reader<jsonx.JsonElement>, writer: Writer<jsonx.JsonElement>, dumpStreams: boolean = false): void {
    SurfaceReaderScope(reader, writer, dumpStreams) {
        const manager = currentSurfaceManager()
        // surfaceIds is a reactive MutableState<string[]> — stable reference, replaced only on create/delete
        ArkColumn({sizePolicy: SizePolicy.Wrapped}) {
            RepeatByArray(manager.surfaceIds.value,
            (id: string, index: int) => toCallsiteID(id),
            (id: string, index: int) => { Surface(id) })
        }
    }
}

// Constructs specialized SurfaceRoot to read surface commands from reader, and send server actions to the given writer.
// Returns the SurfaceManager so callers that need to clean up surfaces from outside the scope can hold a reference.
@memo
export function SurfaceReaderScope(reader: Reader<jsonx.JsonElement>, writer: Writer<jsonx.JsonElement>, dumpStreams: boolean, @memo content: () => void): SurfaceManager {
    OnAppear(() => {
    })

    const onServerAction: SurfaceServerActionCallback = remember(() => {
        return createSurfaceActionCallbackFromWriter(writer, dumpStreams)
    })

    let manager: SurfaceManager | undefined = undefined
    SurfaceRoot(onServerAction) {
        connectReaderToSurfaceManager(reader, dumpStreams)
        manager = currentSurfaceManager()
        content()
    }
    // SurfaceRoot composes synchronously, but say so with an explicit error
    // rather than a non-null assertion the reader may disagree with.
    if (manager === undefined) {
        throw new Error("SurfaceReaderScope: SurfaceRoot produced no manager")
    }
    return manager!
}

export function createSurfaceActionCallbackFromWriter(writer: Writer<jsonx.JsonElement>, dumpStreams: boolean = false): SurfaceServerActionCallback {
    const wrappedWriter = dumpStreams ? new MonitoringWriter<jsonx.JsonElement>(writer, (element: jsonx.JsonElement) => {
        console.log("[SurfaceReaderScope] WRITE element:", JSON.stringifyJsonElement(element))
    }) : writer

    // Create SurfaceManager with callback that writes server actions to writer
    const onServerAction: SurfaceServerActionCallback = (surface: string, event: ServerAction, manager: SurfaceManager) => {
        wrappedWriter.write(event.toJson())
    }

    return onServerAction

}

@memo
export function connectReaderToSurfaceManager(reader: Reader<jsonx.JsonElement>, dumpStreams: boolean = false): void {
    const manager = currentSurfaceManager()

    const onCommand = (command: SurfaceCommand | undefined) => {
        if (command === undefined) return
        manager.updateWithCommands([command])
    }

    // Use push path when reader is a JsonAccumulatingReader (supports PushReader)
    if (reader instanceof JsonAccumulatingReader) {
        // instanceof does not narrow for codegen here; the cast is load-bearing.
        // @SuppressWarnings("unchecked-cast")
        const pushSource: PushReader<jsonx.JsonElement> = reader as PushReader<jsonx.JsonElement>
        const commandReader = new SurfaceCommandReader(reader, pushSource, manager.customComponents)
        commandReader.setExtendedComponents(manager.extendedComponents)
        rememberPushReader(() => commandReader, onCommand)
    } else {
        // Fallback to pull-based path
        const wrappedReader = dumpStreams ? new MonitoringJsonReader(reader, (element: jsonx.JsonElement | undefined) => {
            if (element === undefined) {
                console.log("[SurfaceReaderScope] READ EOF")
            } else {
                console.log("[SurfaceReaderScope] READ element:", JSON.stringifyJsonElement(element))
            }
        }) : reader

        rememberReader(() => {
            const cr = new SurfaceCommandReader(wrappedReader, undefined, manager.customComponents)
            cr.setExtendedComponents(manager.extendedComponents)
            return cr
        }, onCommand)
    }
}