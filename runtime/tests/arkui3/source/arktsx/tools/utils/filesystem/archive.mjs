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

import chalk from "chalk"
import decompress from "decompress"
import fs from "fs"
import * as pkg from 'glob'
import path from "path"
import * as tar from "tar"
import { Message } from "../log/message.mjs"
import { spawn, spawnSync } from "child_process"
import { Progress } from "../ui/progress.mjs"

const { globSync } = pkg

export class Archive {

    constructor(path) {
        this.path = path
        // Improve: validate ext
    }

    basename() {
        return path.basename(this.path)
    }

    setPath(path) {
        this.path = path
    }

    getPath() {
        return this.path
    }

    async extract(out, stripPrefix) {
        Message.info(`Extracting ${chalk.yellowBright(this.path)} to ${chalk.yellowBright(out)}...`)

        const ext = path.parse(this.path).ext
        switch(ext) {
            case ".zip":
                await this.extractZip(out, stripPrefix)
                return
            case ".tar":
                await this.extractTar(out, stripPrefix)
                return
            case ".tgz":
                await this.extractTgz(out, stripPrefix)
                return
            case ".gz":
                await this.extractTar(out, stripPrefix)
                return
            default:
                Message.error(`Archive with ext: ${ext} does not supported`)
        }
    }

    extractZip = async (out, stripPrefix) => {
        const options = {}
        if (stripPrefix) {
            if (!stripPrefix.endsWith("/")) {
                stripPrefix += "/"
            }
            options.map = file => {
                if (file.path.startsWith(stripPrefix)) {
                    file.path = file.path.slice(stripPrefix.length)
                }
                return file
            }
        }

        try {
            // Count entries for progress tracking
            const countRes = spawnSync("unzip", ["-Z1", this.path])
            const countOutput = countRes.stdout?.toString().trim()
            const totalEntries = countOutput ? countOutput.split("\n").length : 0

            await this.extractUnzipWithProgress(out, totalEntries)
            return
        } catch {
            console.error(chalk.yellow("Decompressing with system utility failed, attempting to use fallback library..."))
        }

        await decompress(this.path, out, options)
    }

    extractUnzipWithProgress(out, totalEntries) {
        return new Promise((resolve, reject) => {
            const progress = totalEntries > 0
                ? new Progress({ message: "Extracting", barWidth: 50 })
                : null

            let extracted = 0
            const proc = spawn("unzip", ["-o", this.path, "-d", out])

            const onLine = (line) => {
                if (line.startsWith("inflating:") || line.startsWith("extracting:")) {
                    extracted++
                    if (progress && extracted <= totalEntries) {
                        progress.onProgress(extracted, totalEntries)
                    }
                }
            }

            let stdoutBuf = ""
            proc.stdout.on("data", (data) => {
                stdoutBuf += data.toString()
                const lines = stdoutBuf.split("\n")
                stdoutBuf = lines.pop() // keep incomplete trailing line
                for (const line of lines) {
                    onLine(line.trimStart())
                }
            })

            let stderrBuf = ""
            proc.stderr.on("data", (data) => {
                stderrBuf += data.toString()
                const lines = stderrBuf.split("\n")
                stderrBuf = lines.pop()
                for (const line of lines) {
                    onLine(line.trimStart())
                }
            })

            proc.on("close", (code) => {
                // Flush remaining buffered lines
                if (stdoutBuf.trim()) onLine(stdoutBuf.trimStart())
                if (stderrBuf.trim()) onLine(stderrBuf.trimStart())
                if (progress) {
                    progress.onProgress(100, 100)
                    progress.onFinished(() => {})
                }
                if (code === 0) {
                    resolve()
                } else {
                    reject(new Error("fail"))
                }
            })

            proc.on("error", (err) => {
                if (progress) progress.onFinished(() => {})
                reject(err)
            })
        })
    }

    extractTar = async (out, stripPrefix) => {
        let strip = 0
        if (stripPrefix) {
            if (!stripPrefix.endsWith("/")) {
                stripPrefix += "/"
            }
            strip = stripPrefix.split("/").length - 1
        }
        return tar.x({
            file: this.path,
            strip: strip,
            C: out
        })
        // Improve: errors case
    }

    extractTgz = async (out, stripPrefix) => {
        // Handle .tgz (tar.gz) archives using tar with gzip support.
        let strip = 0
        if (stripPrefix) {
            if (!stripPrefix.endsWith("/")) {
                stripPrefix += "/"
            }
            strip = stripPrefix.split("/").length - 1
        }
        return tar.x({
            file: this.path,
            gzip: true,   // key difference for .tgz
            strip: strip,
            C: out
        })
        // Improve: error handling can be aligned with extractTar if needed
    }
}

export async function createTarGzArchive(outputPath, rootDir, include, exclude) {
    return new Promise((resolve, reject) => {
        const output = fs.createWriteStream(outputPath)
        output.on('finish', resolve)
        output.on('error', reject)

        const allFiles = globSync(include, { ignore: exclude, cwd: rootDir, nodir: true }).sort()

        const tarStream = tar.create({ gzip: true, cwd: rootDir }, allFiles)
        tarStream.pipe(output)
    });
}
