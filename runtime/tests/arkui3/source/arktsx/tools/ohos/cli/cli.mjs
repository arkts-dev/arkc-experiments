#!/usr/bin/env node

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

import { Command, Option } from "commander"
import path from "path"
import fs from "fs"
import { ohConf, DEFAULT_SDK_PATH, DEFAULT_TOOLS_PATH } from "./ohconf.mjs"
import { downloadSdk, downloadTools, listArtifactVersions } from "./download.mjs"
import { Message } from "../../utils/log/message.mjs"

const pkg = JSON.parse(fs.readFileSync(new URL("../package.json", import.meta.url), "utf8"))

const app = new Command("oh-tool")
    .description("Build, sign, and run ArkUI applications on OpenHarmony")
    .version(pkg.version, "-v, --version", "output the oh-tool version")
    .helpOption("-h, --help", "display help")
    .enablePositionalOptions()

app.command("info")
    .description("Query OpenHarmony SDK or command-line tools paths, versions, .ohconf.json values")
    .option("-c, --conf <path>", "path to .ohconf.json")
    .addOption(new Option("-p, --sdk-component-path <component>", "print SDK component path").choices(["hdc", "sdk", "native", "toolchains", "ets"]))
    .addOption(new Option("-v, --version <component>", "print SDK/API/tools version").choices(["sdk", "api", "tools"]))
    .option("-n, --name <key>", "print .ohconf.json value")
    .action(async (options) => {
        const { info } = await import("./info.mjs")
        await info(options)
    })

app.command("build")
    .description("Build the OpenHarmony project")
    .option("-c, --conf <path>", "path to .ohconf.json")
    .option("-p, --project-root <path>", "project root directory")
    .option("-m, --mod <mod>", "project mode: app, test", "app")
    .option("-O, --no-ohpm-install", "skip installing ohpm dependencies")
    .option("-y, --sync", "synchronize the project config")
    .option("-t, --target <target>", "build target: hap, har, app", "hap")
    .option("-S, --no-sign", "skip signing the project artifact")
    .option("-e, --extra-options <opts>", "comma-separated extra options to hvigor (e.g. --extra-options=--no-parallel,--no-daemon)")
    .option("-V, --verbose", "log commands")
    .action(async (options) => {
        if (options.sync) {
            const { sync } = await import("./build.mjs")
            sync(options)
            return
        }
        // signAppPack unpacks the unsigned .app produced here, so always build first.
        const { build } = await import("./build.mjs")
        await build(options)
        if (!options.noSign) {
            const { sign } = await import("./sign.mjs")
            await sign(options)
        }
    })

app.command("sign")
    .description("Sign the OpenHarmony project build artifact (e.g. .hap, .har, .app)")
    .option("-c, --conf <path>", "path to .ohconf.json")
    .option("-p, --project-root <path>", "project root directory")
    .option("-m, --mod <mod>", "project mode: app, test", "app")
    .option("-t, --target <target>", "build target: hap, app", "hap")
    .option("-s, --system-core", "sign as system-core application", false)
    .option("-V, --verbose", "log commands")
    .action(async (options) => {
        const { sign } = await import("./sign.mjs")
        await sign(options)
    })

app.command("run")
    .description("Run the OpenHarmony project application (and manage its lifecycle on device)")
    .option("-c, --conf <path>", "path to .ohconf.json")
    .option("-p, --project-root <path>", "project root directory")
    .option("-b, --build", "build before running")
    .option("-i, --install", "install the project hap file on a device (on by default)")
    .option("-u, --uninstall", "uninstall the project hap file from a device")
    .option("-r, --run", "run the project app on a device (on by default)")
    .option("-s, --stop", "stop the project app on a device")
    .option("-t, --run-timeout <timeout>", "run the project app on a device with timeout in ms")
    .option("-m, --mod <mod>", "project mode: app, test", "app")
    .option("-l, --list-devices", "list connected devices")
    .option("-o, --hdc-extra-opts <opts>", "extra options to pass to the HDC tool")
//    .option("-g, --recv-images <dst-path>", "receive images from the app's home")
//    .option("-L, --recv-logs", "receive logs from the device")
    .option("-V, --verbose", "log commands")
    .action(async (options) => {
        if (options.build) {
            const { build } = await import("./build.mjs")
            await build(options)
        }
        const { checkDevice, install, uninstall, run, stop, recvImages, recvLogs } = await import("./run.mjs")

        // Default to install + run when no lifecycle flags are specified
        const hasLifecycleFlag = options.install || options.uninstall || options.run || options.runTimeout || options.stop || options.listDevices
        const doInstall = options.install || !hasLifecycleFlag
        const doRun = options.run || options.runTimeout || !hasLifecycleFlag

        await checkDevice(options)
        if (doInstall)
            await install(options)
        if (options.uninstall)
            await uninstall(options)
        if (doRun)
            await run(options)
        if (options.stop)
            await stop(options)
        if (options.recvImages)
            await recvImages(options)
        if (options.recvLogs)
            await recvLogs(options)
    })

app.command("log")
    .description("Log the OpenHarmony project application")
    .option("-c, --conf <path>", "path to .ohconf.json")
    .option("-p, --project-root <path>", "project root directory")
    .option("-a, --all", "show all log")
    .option("-b, --bundle-name <name>", "show log by application bundle name")
    .option("-t, --tag <tag>", "filter by hilog tag (comma-separated for multiple)")
    .option("-r, --clear", "clear hilog buffer and exit")
    .option("-V, --verbose", "log commands")
    .action(async (options) => {
        const { log } = await import("./log.mjs")
        await log(options)
    })

app.command("download")
    .description("Download OpenHarmony SDK, command-line tools")
    .option("-c, --conf <path>", "path to .ohconf.json")
    .addOption(new Option("-a, --artifact <name>", "artifact to download (all artifacts by default)").choices(["sdk", "tools"]))
    .option("-d, --destination <path>", "destination path (~/OpenHarmony/<artifact> by default)")
    .option("-v, --version <version>", "SDK/tools version")
    .option("-b, --branch-name <name>", "SDK branch name (master by default; ignored for tools)")
    .option("-l, --list", "list artifact versions available for download and installed locally")
    .option("--insecure", "skip TLS certificate verification")
    .option("--cacert <path>", "verify TLS against this CA bundle instead of the system store")
    .action(async (options) => {
        if (options.insecure) process.env.OH_TOOL_INSECURE = "1"
        if (options.cacert) process.env.OH_TOOL_CACERT = options.cacert

        if (options.list) {
            const ignored = [
                options.version && "-v/--version",
                options.branchName && "-b/--branch-name",
                options.destination && "-d/--destination",
            ].filter(Boolean)
            if (ignored.length > 0) {
                Message.warning(`-l/--list ignores ${ignored.join(", ")}`)
            }
            await listArtifactVersions(options.artifact)
            return
        }

        const conf = ohConf(options.conf)
        const artifact = options.artifact

        if (options.destination && !artifact) {
            Message.error("-d/--destination requires -a/--artifact (one destination per artifact)")
            process.exit(1)
        }

        const doDownloadSdk = async () => {
            const dstPath = options.destination
                ?? conf.value("sdk_path", true, false)
                ?? DEFAULT_SDK_PATH
            fs.mkdirSync(path.dirname(dstPath), { recursive: true })
            await downloadSdk({
                dstPath,
                sdkVersion: options.version ?? conf.sdkVersion(),
                branchName: options.branchName
                    ?? conf.value("sdk_branch_name", false, false)
                    ?? "master",
                throwIfExists: false,
                logIfExists: true
            })
        }

        const doDownloadTools = async () => {
            const dstPath = options.destination
                ?? conf.value("tools_path", true, false)
                ?? DEFAULT_TOOLS_PATH
            fs.mkdirSync(path.dirname(dstPath), { recursive: true })
            await downloadTools({
                destination: dstPath,
                version: options.version ?? conf.toolsVersion(),
            })
        }

        if (artifact === "sdk") {
            await doDownloadSdk()
        } else if (artifact === "tools") {
            await doDownloadTools()
        } else {
            await doDownloadSdk()
            await doDownloadTools()
        }
    })

app.command("create")
    .description("Create a new ArkUI \"Hello World\" project from template")
    .option("-p, --path <path>", "output directory (default: ./helloworld)")
    .option("-a, --app-name <name>", "application display name (default: basename of the output directory)")
    .option("-v, --api-version <version>", "API version e.g. 26.0.0 (default: derived from sdk_version in .ohconf.json)")
    .action(async (options) => {
        const { create } = await import("./create.mjs")
        await create(options)
    })

app.parse()