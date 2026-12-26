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

export class RuntimeProfiler {
    /** @experimental */
    static startTrace: (s: string) => void = (s: string): void => { }

    /** @experimental */
    static endTrace: () => void = (): void => { }

    /** @experimental */
    static initTrace(start: (s: string) => void, end: () => void): void {
        RuntimeProfiler.startTrace = start
        RuntimeProfiler.endTrace = end
    }

    /** @experimental */
    static nativeLog: (s: string) => void = (s: string): void => { }

    /** @experimental */
    static initNativeLog(cb: (s: string) => void): void {
        RuntimeProfiler.nativeLog = cb
    }

    public static instance: RuntimeProfiler | undefined = undefined

    private invalidations = 0
    private computes = 0
    private builds = 0
    private nodes = 0
    private realDraws = 0
    private cachedDraws = 0
    private measures = 0
    private layouts = 0
    private frames = 0
    private lastTime = 0.0
    private lastFPS = 0
    private updateEnterTime = 0.0
    private updateExitTime = 0.0
    private updateTime = 0.0
    private buildEnterTime = 0.0
    private buildExitTime = 0.0
    private buildTime = 0.0
    private layoutEnterTime = 0.0
    private layoutExitTime = 0.0
    private layoutTime = 0.0
    private drawEnterTime = 0.0
    private drawExitTime = 0.0
    private drawTime = 0.0
    private updatableStates = 0
    private mutableStates = 0
    private computableValues = 0
    private stateManagers = 0
    private globalStates = 0
    private localStates = 0
    private parameters = 0
    private rootScopes = 0
    private scopes = 0

    static enable(): void {
        RuntimeProfiler.instance = new RuntimeProfiler()
    }

    static disable(): void {
        RuntimeProfiler.instance = undefined
    }

    static enabled(): boolean {
        return RuntimeProfiler.instance !== undefined
    }

    reset(): void {
        this.invalidations = 0
        this.computes = 0
        this.builds = 0
        this.nodes = 0
        this.realDraws = 0
        this.cachedDraws = 0
        this.layouts = 0
        this.measures = 0
        this.updateEnterTime = 0
        this.updateExitTime = 0
        this.updatableStates = 0
        this.mutableStates = 0
        this.computableValues = 0
    }

    report(): void {
        console.log(this.getReport())
    }

    getReport(): string {
        const updateTime = Math.round(1000 * (this.updateExitTime - this.updateEnterTime))
        const buildTime = Math.round(1000 * (this.buildExitTime - this.buildEnterTime))
        const layoutTime = Math.round(1000 * (this.layoutExitTime - this.layoutEnterTime))
        const drawTime = Math.round(1000 * (this.drawExitTime - this.drawEnterTime))
        if (this.updateTime < updateTime) { this.updateTime = updateTime }
        if (this.buildTime < buildTime) { this.buildTime = buildTime }
        if (this.layoutTime < layoutTime) { this.layoutTime = layoutTime }
        if (this.drawTime < drawTime) { this.drawTime = drawTime }

        // Improve: OHOS does not properly handle \n in template literals
        const array = Array.of<string>(
            `${this.stateManagers}; scopes: ${this.rootScopes}/${this.scopes}; states: ${this.globalStates}/${this.localStates}/${this.parameters}`,
            `invalidations: ${this.invalidations}`,
            `modified states: ${this.mutableStates}/${this.updatableStates} + ${this.computableValues}`,
            `update states (mks): ${this.updateTime} / ${updateTime}`,
            `build root node (mks): ${this.buildTime} / ${buildTime}`,
            `layout view (mks): ${this.layoutTime} / ${layoutTime}`,
            `draw view (mks): ${this.drawTime} / ${drawTime}`,
            `computes: ${this.computes}`,
            `builds: ${this.builds}`,
            `nodes: ${this.nodes}`,
            `realDraws: ${this.realDraws}`,
            `cachedDraws: ${this.cachedDraws}`,
            `measures: ${this.measures}`,
            `layouts: ${this.layouts}`,
            `FPS: ${this.lastFPS}`,
        )
        return array.join('\n')
    }

    invalidation(): void { this.invalidations++ }
    compute(): void { this.computes++ }
    build(): void { this.builds++ }
    node(): void { this.nodes++ }
    realDraw(): void { this.realDraws++ }
    cachedDraw(): void { this.cachedDraws++ }
    layout(): void { this.layouts++ }
    measure(): void { this.measures++ }
    frame(ms: number): void {
        if (ms - this.lastTime <= 1000) {
            this.frames++
        } else {
            this.lastFPS = Double.toInt(Math.round(this.frames * 1000 / (ms - this.lastTime)))
            this.frames = 1
            this.lastTime = ms
        }
    }
    buildRootEnter(): void {
        this.buildEnterTime = Date.now().toDouble()
    }
    buildRootExit(): void {
        this.buildExitTime = Date.now().toDouble()
    }
    layoutEnter(): void {
        this.layoutEnterTime = Date.now().toDouble()
    }
    layoutExit(): void {
        this.layoutExitTime = Date.now().toDouble()
    }
    drawEnter(): void {
        this.drawEnterTime = Date.now().toDouble()
    }
    drawExit(): void {
        this.drawExitTime = Date.now().toDouble()
    }
    updateSnapshotEnter(): void {
        this.updateEnterTime = Date.now().toDouble()
    }
    updateSnapshotExit(): void {
        this.updateExitTime = Date.now().toDouble()
    }
    updateSnapshot(modified: int, all?: int): void {
        if (all === undefined) {
            this.computableValues = modified - this.mutableStates

        } else {
            this.mutableStates = modified
            this.updatableStates = all
        }
    }
    stateManagerCreated(): void {
        this.stateManagers++
    }
    stateManagerDisposed(): void {
        this.stateManagers--
    }
    stateCreated(global: boolean): void {
        if (global) {
            this.globalStates++
        } else {
            this.localStates++
        }
    }
    stateDisposed(global: boolean): void {
        if (global) {
            this.globalStates--
        } else {
            this.localStates--
        }
    }
    parameterCreated(): void {
        this.parameters++
    }
    parameterDisposed(): void {
        this.parameters--
    }
    rootScopeCreated(): void {
        this.rootScopes++
    }
    rootScopeDisposed(): void {
        this.rootScopes--
    }
    scopeCreated(): void {
        this.scopes++
    }
    scopeDisposed(): void {
        this.scopes--
    }
}
