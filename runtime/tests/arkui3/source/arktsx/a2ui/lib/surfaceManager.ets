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
import { CatalogType, ColorMode, SurfaceState, Command, ServerActionCallback, CreateComponentCommand, AttachComponentCommand, UpdateDynamicStringValueCommand, UpdateDynamicNumberValueCommand, UpdateDynamicBooleanValueCommand, UpdateDynamicStringListValueCommand, DeleteDynamicValueCommand, resolveCatalogType } from "./state"
import { ServerAction, CustomComponentRegistry, Expression } from "./types"
import { ThemeJSON } from "./a2uiThemeDescription"
import { registerBuiltinComponents, registerExtendedComponents } from "./renderer"
import { SurfaceErrorCode, SurfaceEventType } from "./errors"
import { mapGetStringKey, mapHasStringKey, mapDeleteStringKey } from "./utils"
import {
    contextLocalScope,
    contextLocalValue,
    MutableState,
    globalMutableState
} from "arkui.incremental.runtime"

export type SurfaceServerActionCallback = (surface: string, event: ServerAction, surfaceManager: SurfaceManager) => void
export type SurfaceCreationCallback = (surfaceId: string) => void
export type SurfaceUpdateCallback = (surfaceId: string) => void

export class SurfaceManagerState {
    surfaceManager?: SurfaceManager
    onServerAction?: SurfaceServerActionCallback
    private get surfaceStates(): Map<string, MutableState<SurfaceState>> {
        return this.surfaceManager!._surfaceStatesMap
    }

    createSurface(surfaceId: string, theme?: ThemeJSON, catalogType?: CatalogType, sendDataModel?: boolean): void {
        const map = this.surfaceStates
        // If surface already exists, delete it first so new createSurface overwrites
        if (mapHasStringKey(this.surfaceStates, surfaceId)) {
            const msg = "Surface already exists: " + surfaceId
            const ec = this.surfaceManager?.errorCallback;
            if (ec !== undefined) {
                ec(SurfaceErrorCode.MULTI_SURFACE_ALREADY_EXISTS, msg)
            }

            return
        }
        let surfaceState = new SurfaceState()
        surfaceState.surfaceId = surfaceId
        if (catalogType !== undefined) {
            surfaceState.catalogType = catalogType
        }
        if (this.surfaceManager) {
            // Choose registry based on catalog type
            const ct = catalogType ?? CatalogType.Standard
            surfaceState.customComponents = ct === CatalogType.Extended
                ? this.surfaceManager!.extendedComponents
                : this.surfaceManager!.customComponents
        }
        if (this.onServerAction && this.surfaceManager) {
            let serverActionCallback = makeServerActionCallback(surfaceId, this.surfaceManager!, this.onServerAction!)
            surfaceState.setServerActionCallback(serverActionCallback)
        }
        if (theme !== undefined) {
            surfaceState.theme = theme
        }
        map.set(surfaceId, globalMutableState<SurfaceState>(surfaceState))
        // TEMPORARY: surface accumulation check — a client that mints a fresh id
        // per update retains a whole surface (its components and nodes) forever.
        console.log(`[SURFACES] create id=${surfaceId} live=${map.size}`)
        this.surfaceManager!.surfaceIds.value = Array.from(map.keys())
        this.surfaceManager?.onSurfaceCreated?.(surfaceId)
    }

    updateSurfaceTheme(surfaceId: string, theme?: ThemeJSON): void {
        const surfaceState = this.surfaceStates.get(surfaceId)
        // @SuppressWarnings("implicit-truthiness")
        if (!surfaceState) {
            console.warn(`[A2UI] SurfaceManager: Attempted to set theme on undefined surface '${surfaceId}'`)
            return
        }
        const newState = surfaceState.value.shallowClone()
        newState.theme = theme
        surfaceState.value = newState
        this.surfaceManager?.onSurfaceUpdated?.(surfaceId)
        this.surfaceManager?.notifyUpdateListeners(surfaceId)
        
    }

    updateSurface(surfaceId: string, commands: Command[]): void {
        const state = mapGetStringKey(this.surfaceStates, surfaceId)
        // @SuppressWarnings("implicit-truthiness")
        if (!state) {
            const map = this.surfaceStates
            let keys = Array.from(map.keys())
            const msg = `Unknown surface '${surfaceId}', known: [${keys.join(', ')}]`
            const _ec2 = this.surfaceManager?.errorCallback
        if (_ec2 !== undefined) { _ec2(SurfaceErrorCode.NO_SURFACE_MATCHED, msg) }
            console.error(`[A2UI] updateSurface: ${msg}`)
            return
        }

        const surfaceState = state

        // Create a shallow clone to work on
        const newState = surfaceState.value.shallowClone()

        // Execute all commands
        for (const cmd of commands) {
            cmd.execute(newState)
        }

        surfaceState.value = newState
        this.surfaceManager?.onSurfaceUpdated?.(surfaceId)
        this.surfaceManager?.notifyUpdateListeners(surfaceId)
        
    }

    getSurface(id: string): SurfaceState | undefined {
        const state = mapGetStringKey(this.surfaceStates, id)
        // @SuppressWarnings("implicit-truthiness")
        return state ? state.value : undefined
    }

    deleteSurface(id: string): void {
        const map = this.surfaceStates
        const state = mapGetStringKey(map, id)
        // @SuppressWarnings("implicit-truthiness")
        if (state) {
            state.value.dispose()
            state.dispose()
        }
        if (mapDeleteStringKey(map, id)) {
            console.log(`[SURFACES] delete id=${id} live=${map.size}`)
            this.surfaceManager!.surfaceIds.value = Array.from(map.keys())
            const sc2 = this.surfaceManager?.surfaceEventCallback; if (sc2 !== undefined) sc2(SurfaceEventType.SURFACE_DELETED, id)
            return
        }
        console.warn(`[A2UI] Attempted to delete undefined surface with id '${id}'`)
    }

    cleanup(): void {
        const map = this.surfaceStates
        map.forEach((state: MutableState<SurfaceState>, id: string) => {
            state.value.dispose()
            state.dispose()
        })
        map.clear()
    }

    executeCommands(commands: SurfaceCommand[]): void {
        for (const cmd of commands) {
            cmd.execute(this)
        }
    }

    dispose(): void {
        const map = this.surfaceStates
        map.forEach((state: MutableState<SurfaceState>, _id: string) => {
            state.value.dispose()
            state.dispose()
        })
        map.clear()
    }
}

/** Tracks the currently playing audio in a SurfaceManager scope */
export class ActiveAudio {
    /** Stop function for the active audio */
    stop: () => void
    /** Component ID of the active audio player */
    id: string

    constructor(id: string, stop: () => void) {
        this.id = id
        this.stop = stop
    }
}

/** Tracks the currently playing video in a SurfaceManager scope (one at a time, like ActiveAudio) */
export class ActiveVideo {
    /** Pause function for the active video */
    pause: () => void
    /** Component ID of the active video player */
    id: string

    constructor(id: string, pause: () => void) {
        this.id = id
        this.pause = pause
    }
}

export class SurfaceManager {
    /** Per-surface state — internal, access via getSurface()/getSurfaceMutableState() */
    _surfaceStatesMap: Map<string, MutableState<SurfaceState>> = new Map<string, MutableState<SurfaceState>>()

    /** Stable reactive list of surface IDs — only replaced on create/delete */
    surfaceIds: MutableState<string[]> = globalMutableState<string[]>([])

    /** Per-manager component registry (built-in + custom) for standard catalog */
    customComponents: CustomComponentRegistry = new CustomComponentRegistry()

    /** Extended component registry for HarmonyOS Extension Protocol catalog */
    extendedComponents: CustomComponentRegistry = new CustomComponentRegistry()

    /** Active audio — only one plays at a time per surface manager */
    activeAudio: ActiveAudio | undefined = undefined

    /** Active video — only one plays at a time per surface manager */
    activeVideo: ActiveVideo | undefined = undefined

    /** Error callback for reporting issues */
    errorCallback?: (code: SurfaceErrorCode, errorMsg: string) => void

    /** Surface lifecycle event callback */
    surfaceEventCallback?: (eventType: SurfaceEventType, surfaceId: string) => void

// TODO Provide delegate object in SurfaceRoot instead of multiple callbacks
    onSurfaceCreated?: SurfaceCreationCallback
    onSurfaceUpdated?: SurfaceUpdateCallback

    /** Per-surface update listeners, called on every updateSurface() */
    private surfaceUpdateListeners: Map<string, (() => void)[]> = new Map<string, (() => void)[]>()

    /** Global update listeners, called on every updateSurface() for any surface */
    private globalUpdateListeners: ((surfaceId: string) => void)[] = []

    private state: SurfaceManagerState = new SurfaceManagerState()

    addUpdateListener(surfaceId: string, callback: () => void): void {
        const listeners = this.surfaceUpdateListeners.get(surfaceId)
        if (listeners !== undefined) {
            listeners.push(callback)
        } else {
            this.surfaceUpdateListeners.set(surfaceId, [callback])
        }
        console.log(`[SurfaceManager] addUpdateListener: surfaceId=${surfaceId}, total=${this.surfaceUpdateListeners.get(surfaceId)?.length}`)
    }

    removeUpdateListener(surfaceId: string, callback: () => void): void {
        const listeners = this.surfaceUpdateListeners.get(surfaceId)
        if (listeners !== undefined) {
            const idx = listeners.indexOf(callback)
            if (idx >= 0) {
                listeners.splice(idx, 1)
            }
            if (listeners.length === 0) {
                this.surfaceUpdateListeners.delete(surfaceId)
            }
        }
        console.log(`[SurfaceManager] removeUpdateListener: surfaceId=${surfaceId}`)
    }

    addGlobalUpdateListener(callback: (surfaceId: string) => void): void {
        this.globalUpdateListeners.push(callback)
    }

    removeGlobalUpdateListener(callback: (surfaceId: string) => void): void {
        const idx = this.globalUpdateListeners.indexOf(callback)
        if (idx >= 0) {
            this.globalUpdateListeners.splice(idx, 1)
        }
    }

    notifyUpdateListeners(surfaceId: string): void {
        const listeners = this.surfaceUpdateListeners.get(surfaceId)
        if (listeners !== undefined) {
            console.log(`[SurfaceManager] notifyUpdateListeners: surfaceId=${surfaceId}, count=${listeners.length}`)
            for (const cb of listeners) {
                cb()
            }
        }
        if (this.globalUpdateListeners.length > 0) {
            for (const cb of this.globalUpdateListeners) {
                cb(surfaceId)
            }
        }
    }

    constructor(onServerAction: SurfaceServerActionCallback) {
        this.state.surfaceManager = this
        this.state.onServerAction = onServerAction
        // Register all built-in components for standard catalog
        registerBuiltinComponents(this.customComponents)
        // Register all extended components for HarmonyOS Extension Protocol catalog
        registerExtendedComponents(this.extendedComponents)
    }

    /** Register an error callback */
    registerErrorCallback(cb: (code: SurfaceErrorCode, errorMsg: string) => void): void {
        this.errorCallback = cb
    }

    /** Register a surface lifecycle event callback */
    registerSurfaceEventCallback(cb: (eventType: SurfaceEventType, surfaceId: string) => void): void {
        this.surfaceEventCallback = cb
    }



    getSurface(id: string): SurfaceState | undefined {
        return mapGetStringKey(this._surfaceStatesMap, id)?.value
    }

    getSurfaceMutableState(id: string): MutableState<SurfaceState> | undefined {
        return mapGetStringKey(this._surfaceStatesMap, id)
    }

    updateWithCommands(commands: SurfaceCommand[]): void {
        this.state.executeCommands(commands)
    }

    cleanup(): void {
        this.state.cleanup()
        this.surfaceIds.value = []
    }

    /** Number of surface states currently tracked (diagnostic). */
    surfaceStateCount(): int {
        return this._surfaceStatesMap.size
    }

    /** Update the color mode for all surfaces (light/dark theme) */
    updateThemeMode(mode: ColorMode): void {
        // forEach over pair-indexed entries: `entry[1]` triggers inserted casts.
        this._surfaceStatesMap.forEach((state: MutableState<SurfaceState>) => {
            const surfaceState = state.value
            surfaceState.colorMode = mode
            // Force re-render by replacing state value
            state.value = surfaceState.shallowClone()
        })
    }

    dispose(): void {
        this.state.dispose()
        this.surfaceIds.dispose()
    }
}

export interface SurfaceCommand {
    execute(manager: SurfaceManagerState): void
    toJson(): jsonx.JsonElement
}

export class CreateSurfaceCommand implements SurfaceCommand {
    surfaceId: string
    private catalogId: string
    private sendDataModel?: boolean
    private theme?: ThemeJSON

    constructor(surfaceId: string, catalogId: string, sendDataModel?: boolean, theme?: ThemeJSON) {
        this.surfaceId = surfaceId
        this.catalogId = catalogId
        this.sendDataModel = sendDataModel
        this.theme = theme
    }

    execute(manager: SurfaceManagerState): void {
        const catalogType = resolveCatalogType(this.catalogId)
        manager.createSurface(this.surfaceId, this.theme, catalogType, this.sendDataModel)
    }

    toString(): string {
        return `CreateSurfaceCommand(surfaceId="${this.surfaceId}", catalogId="${this.catalogId}", sendDataModel=${this.sendDataModel}, theme=${this.theme !== undefined ? "set" : "none"})`
    }

    toJson(): jsonx.JsonElement {
        // Create createSurface object
        const createSurfaceObj = new jsonx.JsonElement()
        createSurfaceObj.setElement("surfaceId", jsonx.JsonElement.createString(this.surfaceId))
        createSurfaceObj.setElement("catalogId", jsonx.JsonElement.createString(this.catalogId))
        if (this.sendDataModel !== undefined) {
            const sendDataModel = this.sendDataModel as boolean
            createSurfaceObj.setElement("sendDataModel", jsonx.JsonElement.createBoolean(sendDataModel))
        }
        if (this.theme !== undefined) {
            createSurfaceObj.setElement("theme", JSON.parseJsonElement(JSON.stringify(this.theme!)))
        }
        // Create root object with version and createSurface
        const rootObj = new jsonx.JsonElement()
        rootObj.setElement("version", jsonx.JsonElement.createString("v0.9"))
        rootObj.setElement("createSurface", createSurfaceObj)
        return rootObj
    }
}

export class UpdateSurfaceThemeCommand implements SurfaceCommand {
    surfaceId: string
    private theme?: ThemeJSON

    constructor(surfaceId: string, theme?: ThemeJSON) {
        this.surfaceId = surfaceId
        this.theme = theme
    }

    execute(manager: SurfaceManagerState): void {
        manager.updateSurfaceTheme(this.surfaceId, this.theme)
    }

    toString(): string {
        return `UpdateSurfaceThemeCommand(surfaceId="${this.surfaceId}", theme=${this.theme !== undefined ? "set" : "cleared"})`
    }

    toJson(): jsonx.JsonElement {
        const updateSurfaceThemeObj = new jsonx.JsonElement()
        updateSurfaceThemeObj.setElement("surfaceId", jsonx.JsonElement.createString(this.surfaceId))
        if (this.theme !== undefined) {
            updateSurfaceThemeObj.setElement("theme", JSON.parseJsonElement(JSON.stringify(this.theme!)))
        }
        const rootObj = new jsonx.JsonElement()
        rootObj.setElement("version", jsonx.JsonElement.createString("v0.9"))
        rootObj.setElement("updateSurfaceTheme", updateSurfaceThemeObj)
        return rootObj
    }
}

export class DeleteSurfaceCommand implements SurfaceCommand {
    surfaceId: string

    constructor(surfaceId: string) {
        this.surfaceId = surfaceId
    }

    execute(manager: SurfaceManagerState): void {
        manager.deleteSurface(this.surfaceId)
    }

    toString(): string {
        return `DeleteSurfaceCommand(surfaceId="${this.surfaceId}")`
    }

    toJson(): jsonx.JsonElement {
        // Create deleteSurface object
        const deleteSurfaceObj = new jsonx.JsonElement()
        deleteSurfaceObj.setElement("surfaceId", jsonx.JsonElement.createString(this.surfaceId))
        // Create root object with version and deleteSurface
        const rootObj = new jsonx.JsonElement()
        rootObj.setElement("version", jsonx.JsonElement.createString("v0.9"))
        rootObj.setElement("deleteSurface", deleteSurfaceObj)
        return rootObj
    }
}

export class UpdateSurfaceCommand implements SurfaceCommand {
    surfaceId: string
    commands: Command[]

    constructor(surfaceId: string, commands: Command[]) {
        this.surfaceId = surfaceId
        this.commands = commands
    }

    execute(manager: SurfaceManagerState): void {
        manager.updateSurface(this.surfaceId, this.commands)
    }

    toString(): string {
        const commandStrings = this.commands.map(cmd => cmd.toString()).join(', ')
        return `UpdateSurfaceCommand(surfaceId="${this.surfaceId}", commands=[${commandStrings}])`
    }

    toJson(): jsonx.JsonElement {
        // Determine command type category
        let allDynamic = true
        let allComponent = true
        for (const cmd of this.commands) {
            if (cmd instanceof UpdateDynamicStringValueCommand ||
                cmd instanceof UpdateDynamicNumberValueCommand ||
                cmd instanceof UpdateDynamicBooleanValueCommand ||
                cmd instanceof UpdateDynamicStringListValueCommand ||
                cmd instanceof DeleteDynamicValueCommand) {
                // It's a dynamic command
                allComponent = false
            } else if (cmd instanceof CreateComponentCommand || cmd instanceof AttachComponentCommand) {
                // It's a component command
                allDynamic = false
            } else {
                // Unknown command type
                allDynamic = false
                allComponent = false
                break
            }
        }

        // Create array of subcommand JsonElements
        const subcommandElements = this.commands.map(cmd => cmd.toJson())
        const subcommandsArray = jsonx.JsonElement.createArray(subcommandElements)

        // Create root object
        const rootObj = new jsonx.JsonElement()
        rootObj.setElement("surfaceId", jsonx.JsonElement.createString(this.surfaceId))

        // Add metadata based on category
        if (allDynamic && this.commands.length > 0) {
            rootObj.setElement("commandType", jsonx.JsonElement.createString("dynamic"))
        } else if (allComponent && this.commands.length > 0) {
            rootObj.setElement("commandType", jsonx.JsonElement.createString("component"))
        } else {
            rootObj.setElement("commandType", jsonx.JsonElement.createString("mixed"))
            rootObj.setElement("commandCount", jsonx.JsonElement.createInteger(this.commands.length))
        }

        rootObj.setElement("subcommands", subcommandsArray)
        return rootObj
    }
}

const CURRENT_SURFACE_MANAGER_NAME: string = "arktsx.ui.a2ui.currentSurfaceManager"

@memo
export function provideSurfaceManager(manager: SurfaceManager, @memo content: () => void): void {
    contextLocalScope(CURRENT_SURFACE_MANAGER_NAME, manager, content)
}

@memo
export function currentSurfaceManager(): SurfaceManager {
    return contextLocalValue<SurfaceManager>(CURRENT_SURFACE_MANAGER_NAME)
}

function makeServerActionCallback(surfaceId: string, manager: SurfaceManager, cb: SurfaceServerActionCallback): ServerActionCallback {
    return (event: ServerAction) => {
        event.setContextValue("surfaceId", surfaceId)
        cb(surfaceId, event, manager)
    };
}
