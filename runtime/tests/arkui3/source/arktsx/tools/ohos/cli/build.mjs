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

import path from "path"
import fs from "fs"
import { ohProjectConf, ohConfDefault, propagateOhosSdkEnv } from "./ohconf.mjs"
import { execCmd, ensureEnvVarSet, assertExists } from "../../utils/system.mjs"
import { lazy, platformPath } from "../../utils/filesystem/files.mjs"
import { Message } from "../../utils/log/message.mjs"

// hvigorw/ohpm require these env vars to locate DevEco tools and the SDK.
// Defaults are resolved from '.ohconf.json' (toolsPath/sdkPath) so the SDK
// location is not hardcoded here.
function ensureBuildEnv(verbose = false) {
    propagateOhosSdkEnv()
    const conf = ohConfDefault(false)
    ensureEnvVarSet("DEVECO_TOOLS_HOME", conf.toolsPath(), verbose)
    ensureEnvVarSet("DEVECO_SDK_HOME", conf.sdkPath(), verbose)
    ensureEnvVarSet("OHOS_BASE_SDK_HOME", conf.sdkPath(), verbose)
    assertExists(process.env.DEVECO_TOOLS_HOME)
    assertExists(process.env.DEVECO_SDK_HOME)
    assertExists(process.env.OHOS_BASE_SDK_HOME)
}

const LZ_OHCONF = lazy(({ ohConfPath, projectRoot }) => ohProjectConf(ohConfPath, projectRoot))

const LZ_TOOLS = lazy(() => {
    const tools = platformPath(process.env["DEVECO_TOOLS_HOME"])
    if (!fs.existsSync(tools)) {
        Message.error("DEVECO_TOOLS_HOME env variable is not set (find it here: <DEVECO>/tools)")
        process.exit(1)
    }
    return tools
})

export async function sync(options) {
    ensureBuildEnv(options.verbose)
    process.env["DEVECO_SDK_HOME"] = platformPath(process.env["DEVECO_SDK_HOME"])

    LZ_OHCONF({ ohConfPath: options.conf, projectRoot: options.projectRoot })

    const extraOptions = options.extraOptions ? options.extraOptions.split(",") : []

    Message.info("Synchronizing...")
    await execCmd("node",
        [`"${path.join(LZ_TOOLS(), "hvigor/bin/hvigorw.js")}"`,
            "--sync",
            "-p", "product=default",
            "--analyze=normal",
            "--no-parallel", "--no-incremental", "--no-daemon",
            ...extraOptions],
        { instantLogging: true, logCmdArgs: options.verbose, workdir: LZ_OHCONF().root }
    )
}

export async function build(options) {
    ensureBuildEnv(options.verbose)
    process.env["DEVECO_SDK_HOME"] = platformPath(process.env["DEVECO_SDK_HOME"])

    LZ_OHCONF({ ohConfPath: options.conf, projectRoot: options.projectRoot })

    const extraOptions = options.extraOptions ? options.extraOptions.split(",") : []

    if (options.ohpmInstall) {
        Message.info("Installing ohpm deps...")
        await execCmd("bash",
            [`"${path.join(LZ_TOOLS(), "ohpm/bin/ohpm")}"`,
            "install",
            "--all",
            "--strict_ssl",
            "false",
            ...extraOptions],
            { instantLogging: true, logCmdArgs: options.verbose, workdir: LZ_OHCONF().root }
        )
    }

    Message.info(`Building ${options.target}...`)

    if (options.target === "app") {
        await execCmd("node",
            [`"${path.join(LZ_TOOLS(), "hvigor/bin/hvigorw.js")}"`,
                "--mode", "project",
                "-p", "product=default",
                "--no-parallel", "--no-incremental", "--no-daemon",
                "assembleApp",
                ...extraOptions],
            { instantLogging: true, logCmdArgs: options.verbose, workdir: LZ_OHCONF().root }
        )
        return
    }
    
    await execCmd("node",
        [`"${path.join(LZ_TOOLS(), "hvigor/bin/hvigorw.js")}"`,
            "--mode", "module",
            "-p", `module=${LZ_OHCONF().moduleName()}@${options.mod === "app" ? "default" : "ohosTest"}`,
            "-p", "product=default",
            "-p", "requiredDeviceType=default",
            "--no-parallel", "--no-incremental", "--no-daemon",
            options.target === "hap" ? "assembleHap" : "assembleHar",
            ...extraOptions],
        { instantLogging: true, logCmdArgs: options.verbose, workdir: LZ_OHCONF().root }
    )
}
