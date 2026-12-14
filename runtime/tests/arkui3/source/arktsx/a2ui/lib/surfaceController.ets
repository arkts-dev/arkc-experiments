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

import { SurfaceManager, SurfaceServerActionCallback } from "./surfaceManager"
import { SurfaceErrorCode } from "./errors"
import { validateMessageEnvelope } from "./schema/schemaValidator"
import { A2UIParser } from "./a2uiParser"
import { ColorMode } from "./state"
import { ServerAction } from "./types"

export class SurfaceController {
    protected parser: A2UIParser = new A2UIParser()
    protected manager: SurfaceManager | undefined = undefined
    protected actionReceiver: ((action: string) => void) | undefined = undefined

    /** Register a callback for user action events. */
    registerActionReceiver(cb: (action: string) => void): void {
        this.actionReceiver = cb
    }

    handleMessage(dsl: string): void {
        const json = JSON.parseJsonElement(dsl)
        const valError = validateMessageEnvelope(json)
        if (valError.length > 0) {
            console.warn("[A2UI] Message validation: " + valError)
        }
        if (this.parser.processJsonElement(json)) {
            const commands = this.parser.flushCommands()
            const mgr = this.manager
            if (mgr !== undefined) {
                mgr.updateWithCommands(commands)
            }
        }
    }

    /** Update the color mode for all surfaces. */
    updateThemeMode(mode: ColorMode): void {
        const mgr = this.manager
        if (mgr !== undefined) {
            mgr.updateThemeMode(mode)
        }
    }

    destroy(): void {
        const mgr = this.manager
        if (mgr !== undefined) {
            mgr.dispose()
            this.manager = undefined
        }
    }
}

export class MultiSurfaceController extends SurfaceController {
    private surfaceStack: string[] = []
    private readonly maxSurfaces: int = 15

    canPop(): boolean {
        return this.surfaceStack.length > 1
    }

    pop(): SurfaceErrorCode {
        if (this.surfaceStack.length === 0) return SurfaceErrorCode.MULTI_SURFACE_EMPTY_STACK
        if (this.surfaceStack.length === 1) return SurfaceErrorCode.MULTI_SURFACE_ONLY_ONE_SURFACE
        const topId = this.surfaceStack.pop()
        if (topId !== undefined) {
            this.handleMessage('{"version":"v0.9","deleteSurface":{"surfaceId":"' + topId + '"}}')
        }
        return SurfaceErrorCode.NO_ERROR
    }

    getSurfaceList(): string[] {
        const result: string[] = []
        for (let i = 0; i < this.surfaceStack.length; i++) {
            result.push(this.surfaceStack[i])
        }
        return result
    }

    getLatestSurfaceId(): string {
        if (this.surfaceStack.length === 0) return ""
        return this.surfaceStack[this.surfaceStack.length - 1]
    }

    push(dsl: string): void {
        const json = JSON.parseJsonElement(dsl)
        const createSurfaceElem = json.tryGetElement("createSurface")
        if (createSurfaceElem !== undefined && createSurfaceElem.jsonType === jsonx.JsonType.JsonObject) {
            const idElem = createSurfaceElem.tryGetElement("surfaceId")
            if (idElem !== undefined && idElem.jsonType === jsonx.JsonType.JsonString) {
                const surfaceId = idElem.asString()
                if (this.surfaceStack.length >= this.maxSurfaces) {
                    return
                }
                this.surfaceStack.push(surfaceId)
            }
        }
        this.handleMessage(dsl)
    }
}

export { SurfaceErrorCode } from "./errors"
