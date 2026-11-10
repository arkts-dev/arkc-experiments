/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

import { spawn, spawnSync } from "child_process"
import fs from "fs"

export function sleep(ms) {
    return new Promise((resolve) => { setTimeout(resolve, ms) })
}

export function platformName() {
    switch (process.platform) {
        case "win32": return "windows"
        case "linux": return "linux"
        case "darwin": return "macos"
        default: throw Error("unsupported platform " + process.platform)
    }
}

export async function execCmd(cmd, cmdArgs, options) {
    options = {
        workdir: process.cwd(),
        instantLogging: false,
        shell: true,
        onExit: (stdout, stderr) => noop(stdout, stderr),
        onError: (err) => options.ignoreError ? noop() : new Error(`> '${cmd} ${cmdArgs.join(" ")}' failed: ${err}`),
        ignoreError: false,
        logCmdArgs: false,
        ...options
    }
    if (options.logCmdArgs) {
        console.log(`> [exec] ${cmd} ${cmdArgs?.join(" ")}`)
    }
    if (options.syncMode) {
        (() => {
            spawnSync(cmd, cmdArgs, {
                stdio: 'inherit',
                shell: options.shell,
                cwd: options.workdir
            })
        })()
        return Promise.resolve(undefined)
    }

    const promise = new Promise((resolve, reject) => {
        const proc = spawn(cmd, cmdArgs, {
            shell: options.shell,
            cwd: options.workdir
        })

        let stdout = ""
        let stderr = ""
        proc.stdout.on('data', data => {
            const dataStr = data.toString()
            stdout += dataStr
            if (options.instantLogging) {
                process.stdout.write(dataStr)
            }
        })
        proc.stderr.on('data', data => {
            const dataStr = data.toString()
            stderr += dataStr
            if (options.instantLogging) {
                process.stderr.write(dataStr)
            }
        })

        proc.on("exit", code => {
            options.onExit(stdout, stderr)
            if (code === 0 || options.ignoreError) {
                resolve(stdout.trim())
            }
            else if (code == null) {
                reject(options.onError("code: undefined"))
            }
            else {
                reject(options.onError(`code: ${code}; stderr: ${stderr}`))
            }
        })
        if (!options.ignoreError) {
            proc.on("error", err => reject(options.onError(err)))
        }
    })
    return options.ignoreError ? promise.catch(() => {}) : promise
}

export function noop() {}

export function execCmdSync(cmd, cmdArgs, options) {
    options = {
        workdir: process.cwd(),
        instantLogging: false,
        shell: true,
        ignoreError: false,
        logCmdArgs: false,
        ...options
    }
    if (options.logCmdArgs) {
        console.log(`> [exec] ${cmd} ${cmdArgs?.join(" ")}`)
    }
    const spawnOpts = {
        cwd: options.workdir,
        ...(options.input !== undefined ? { input: options.input } : {}),
        ...(options.timeout !== undefined ? { timeout: options.timeout } : {}),
        ...(options.stdio !== undefined ? { stdio: options.stdio, encoding: options.stdio === 'inherit' ? undefined : 'utf-8' } : { encoding: 'utf-8' }),
        ...(options.shell !== undefined ? { shell: options.shell } : {}),
    }
    const result = spawnSync(cmd, cmdArgs, spawnOpts)
    if (options.instantLogging && result.stdout) {
        process.stdout.write(result.stdout)
    }
    if (options.instantLogging && result.stderr) {
        process.stderr.write(result.stderr)
    }
    if (result.status !== 0 && !options.ignoreError) {
        throw new Error(`> '${cmd} ${cmdArgs.join(" ")}' failed: code: ${result.status}; stderr: ${result.stderr}`)
    }
    return (result.stdout || "").trim()
}

export function ensureEnvVarSet(envVarName, defaultValue, log = false) {
    if (!process.env[envVarName]) {
        process.env[envVarName] = defaultValue
    }
    if (log) {
        console.log(`> ${envVarName}=` + process.env[envVarName])
    }
}

export function assertExists(path, message) {
    if (!fs.existsSync(path)) {
        if (!message) {
            message = "path not found"
        }
        console.error(`> error: ${message}: ${path}`)
        process.exit(1)
    }
}