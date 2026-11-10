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

import path from "path"
import fs from "fs"
import { Openlab } from "./openlab.mjs"
import { Command } from "commander"
import { Http } from "../../utils/http.mjs"
import { moveDirSync } from "../../utils/filesystem/files.mjs"

const command = new Command("openlab")
const openlab = new Openlab()

// File-exchange drop: each authenticated user gets a folder under the koala-raw repository:
//   https://nexus.cn.bz-openlab.ru:10443/repository/koala-raw/file-exchange/<username>/<filename>
// A "handle" is "<username>/<filename>"; a bare "<filename>" means the caller's own folder.
const EXCHANGE_PACKAGE = "file-exchange"

command.command("upload")
    .description("Uploads package to openlab")
    .option("-p --package-name <name>", "package name")
    .option("-a --archive <path>", "path to the archive to upload")
    .option("-v --package-version <version>", "package version", "1.0.0")
    .action(async (options) => {
        await openlab.uploadRawPackage(options.packageName, options.packageVersion, options.archive)
    })

command.command("download")
    .description("Downloads package from openlab")
    .option("-p --package-name <name>", "package name")
    .option("-f --file-name <name>", "name (with extension) of the file to download")
    .option("-d --destination <path>", "path to the folder to download")
    .option("-v --package-version <version>", "package version", "1.0.0")
    .action(async (options) => {
        await download(options)
    })

command.command("search-asset-paths-by-name")
    .description("List assets from openlab by name filter")
    .option("--repository <string>", "Repository name", "koala-raw")
    .option("--name <path>", "path-like filter", "/ohos-sdk/6.*.zip")
    .action(async (options) => {
        const searchResul = await openlab.searchAssets({
            "repository": options.repository,
            "name": options.name
        })
        searchResul.items.forEach(assetInfo => {
            console.log(assetInfo.path)
        })
    })

command.command("download-asset-by-name")
    .description("Downloads package from openlab")
    .option("--repository <string>", "Repository name", "koala-raw")
    .option("--name <path>", "path-like name")
    .option("-d --destination <path>", "path to the folder to download")
    .action(async (options) => {
        await openlab.downloadRawArchiveFromUrl(
            `${openlab.webRepositoryBaseUrl()}/${options.repository}${options.name}`,
            options.destination,
        )
    })

command.command("chmod")
    .description("Sets mod bits")
    .requiredOption("-p --path <path>", "path to the file or folder")
    .requiredOption("-b --bits <bits>", "chmod bits")
    .action(async (options) => {
        await chmod(options)
    })

command.command("send")
    .description("Uploads a file to the caller's Nexus file-exchange folder (prints handle + URL)")
    .argument("<file>", "local file to upload")
    .option("--replace", "delete an existing asset at the target path before uploading", false)
    .action(async (file, options) => {
        await sendFile(file, options.replace)
    })

command.command("delete")
    .description("Deletes a file from a Nexus file-exchange folder by handle or URL")
    .argument("<handle>", "'<username>/<filename>' or a full Nexus URL")
    .action(async (handle) => {
        await deleteFile(handle)
    })

command.command("recv")
    .description("Downloads a file from a Nexus file-exchange folder by handle or URL")
    .argument("<handle>", "'<username>/<filename>' or a full Nexus URL")
    .option("-d --destination <dir>", "directory to save into", ".")
    .action(async (handle, options) => {
        await recvFile(handle, options.destination)
    })

command.parse()

async function download(options) {
    const fileName = options.fileName
    const basename = path.basename(fileName, path.extname(fileName))

    await openlab.downloadRawArchive(options.packageName, options.packageVersion, fileName, options.destination, null, true)
    moveDirSync(path.join(options.destination, basename), options.destination)
}

async function chmod(options) {
    if (fs.lstatSync(options.path).isDirectory()) {
        for (const entry of fs.readdirSync(options.path)) {
            await chmod({
                ...options,
                path: path.join(options.path, entry)
            })
        }
    }
    else {
        fs.chmodSync(options.path, options.bits)
    }
}

async function sendFile(file, replace = false) {
    if (!fs.existsSync(file)) {
        console.error(`File not found: ${file}`)
        process.exit(1)
    }
    const username = sanitizeSegment(openlab.username())
    const fileName = sanitizeSegment(path.basename(file))
    const url = exchangeUrl(username, fileName)
    const assetPath = `/${EXCHANGE_PACKAGE}/${username}/${fileName}`

    // A raw PUT overwrites, so an existing asset is not an obstacle — but it is
    // worth saying out loud, because "uploaded successfully" otherwise reads the
    // same whether the path was free or held a previous build.
    // Existence comes from HEAD, so a file uploaded seconds ago is seen. Size and
    // timestamp come from the search index, which lags — they are decoration on
    // the notice, so a miss just prints without them.
    if (await openlab.assetExistsAtPath("koala-raw", assetPath)) {
        const existing = await openlab.findAssetByPath("koala-raw", assetPath)
        const detail = existing !== undefined ? ` (${existing.fileSize} bytes, ${existing.lastModified})` : ""
        if (replace) {
            // For a repository that refuses an in-place overwrite, free the path
            // first. Costs the previous copy if the upload then fails.
            await openlab.deleteAssetByPath("koala-raw", assetPath)
            console.log(`deleted existing asset${detail}`)
        }
        else {
            console.log(`replacing existing asset${detail}`)
        }
    }

    await Http.uploadFile(url, file, openlab.getHeaders())
    console.log(`handle: ${username}/${fileName}`)
    console.log(`url:    ${url}`)
}

async function deleteFile(handle) {
    const { username, fileName } = parseHandle(handle)
    const assetPath = `/${EXCHANGE_PACKAGE}/${username}/${fileName}`

    let deleted
    try {
        deleted = await openlab.deleteAssetByPath("koala-raw", assetPath)
    }
    catch (error) {
        console.error(error.message)
        process.exit(1)
    }

    if (!deleted) {
        console.error(`Nothing at ${assetPath}`)
        process.exit(1)
    }
    console.log(`deleted: ${username}/${fileName}`)
}

/** Parses a handle ('user/file') or a file-exchange URL into its two segments. */
function parseHandle(handle) {
    if (handle.startsWith("http://") || handle.startsWith("https://")) {
        // URL like .../repository/koala-raw/file-exchange/<username>/<filename>
        const segments = new URL(handle).pathname.split("/").filter(Boolean).map(safeDecode)
        const idx = segments.indexOf(EXCHANGE_PACKAGE)
        if (idx === -1 || idx + 2 >= segments.length) {
            console.error(`Unrecognized file-exchange URL: ${handle}`)
            process.exit(1)
        }
        return {
            username: sanitizeSegment(segments[idx + 1]),
            fileName: sanitizeSegment(segments[idx + 2]),
        }
    }

    const slash = handle.indexOf("/")
    if (slash === -1) {
        return { username: sanitizeSegment(openlab.username()), fileName: sanitizeSegment(handle) }
    }
    return {
        username: sanitizeSegment(handle.slice(0, slash)),
        fileName: sanitizeSegment(handle.slice(slash + 1)),
    }
}

async function recvFile(handle, destination) {
    const { username, fileName } = parseHandle(handle)

    fs.mkdirSync(destination, { recursive: true })
    await Http.downloadFile(exchangeUrl(username, fileName), destination, fileName, openlab.getHeaders())
    console.log(`Saved to ${path.join(destination, fileName)}`)
}

function exchangeUrl(username, fileName) {
    return `${openlab.host()}${EXCHANGE_PACKAGE}/${encodeURIComponent(username)}/${encodeURIComponent(fileName)}`
}

// Reject path separators and traversal so a handle/URL can never escape the
// file-exchange namespace (server side) or the local destination directory.
function sanitizeSegment(segment) {
    if (!segment || segment === "." || segment === ".." || segment.includes("/") || segment.includes("\\")) {
        console.error(`Invalid file-exchange name: ${segment}`)
        process.exit(1)
    }
    return segment
}

function safeDecode(segment) {
    try {
        return decodeURIComponent(segment)
    } catch {
        return segment
    }
}