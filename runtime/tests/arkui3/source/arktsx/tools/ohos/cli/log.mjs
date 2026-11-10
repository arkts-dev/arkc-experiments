/*
 * Copyright (c) 2022-2024 Huawei Device Co., Ltd.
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

import { spawn } from "child_process"
import { ohProjectConf } from "./ohconf.mjs"
import { execCmd } from "../../utils/system.mjs"
import { init, runHdc } from "./run.mjs"
import { lazy } from "../../utils/filesystem/files.mjs"

const LZ_OHCONF = lazy(({ ohConfPath, projectRoot }) => ohProjectConf(ohConfPath, projectRoot))
const LZ_HDC = lazy(() => LZ_OHCONF().hdcPath())

const POLL_INTERVAL_MS = 2000

export async function getPID(bundleName = LZ_OHCONF().bundleName()) {
    const out = runHdc(`shell "pgrep -f ${bundleName}"`)
    // pgrep may return multiple PIDs (one per line); use the first one
    return out.split(/\s+/)[0]
}

export async function logByPID(pid, tag) {
    const tagFilter = tag ? ` -T ${tag}` : ''
    await execCmd(`${LZ_HDC()} shell hilog -P ${pid}${tagFilter}`, [], { shell: true, instantLogging: true })
}

async function logByBundleName(bundleName, tag) {
    const tagFilter = tag ? ` -T ${tag}` : ''
    let currentPID = null
    let currentProc = null

    const startHilog = (pid) => {
        if (currentProc) {
            currentProc.kill('SIGTERM')
            currentProc = null
        }
        currentPID = pid
        const cmd = `${LZ_HDC()} shell hilog -P ${pid}${tagFilter}`
        currentProc = spawn(cmd, [], { shell: true, stdio: 'inherit' })
        currentProc.on('exit', () => { currentProc = null })
    }

    const pid = await getPID(bundleName)
    if (!pid) {
        console.error(`No process found for bundle: ${bundleName}`)
        return
    }
    startHilog(pid)

    while (true) {
        // pause 2s between pgrep polls without blocking the event loop
        await new Promise(r => setTimeout(r, POLL_INTERVAL_MS))
        try {
            const newPID = await getPID(bundleName)
            if (newPID && newPID !== currentPID) {
                startHilog(newPID)
            }
        } catch (_) {
            // pgrep fails if process isn't running; keep waiting
        }
    }
}

export async function allLog(tag) {
    const tagFilter = tag ? ` -T ${tag}` : ''
    await execCmd(`${LZ_HDC()} shell hilog${tagFilter}`, [], { shell: true, instantLogging: true })
}

export async function clearLog() {
    runHdc('shell hilog -r')
}

export async function log(options) {
    init(options)
    LZ_OHCONF({ ohConfPath: options.conf, projectRoot: options.projectRoot })
    const { all, bundleName, clear, tag } = options
    if (clear) {
        await clearLog()
        return
    }
    if (all) {
        await allLog(tag)
    } else {
        const resolvedBundleName = bundleName ?? LZ_OHCONF().bundleName()
        await logByBundleName(resolvedBundleName, tag)
    }
}
