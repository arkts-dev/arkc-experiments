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
import process from "process"
import querystring from "querystring"
import { Http } from "../../utils/http.mjs"
import { Message } from "../../utils/log/message.mjs";
import { sleep } from "../../utils/system.mjs"
import { compareVersions } from "../../utils/versions.mjs"

const KOALA_REPO = process.env.KOALA_REPO
const DEFAUL_KOALA_REPO_NAME = "koala-raw"
const MAX_SEARCH_PAGES = 100
const VERSION_DIR_PATTERN = /^\d+(\.\d+)+$/

// Set NEXUS_NPM_PASS or both OPENLAB_USERNAME/OPENLAB_PASSWORD in your ENV to use Openlab storage
const NEXUS_NPM_PASS = process.env.NEXUS_NPM_PASS
const OPENLAB_USERNAME = process.env.OPENLAB_USERNAME
const OPENLAB_PASSWORD = process.env.OPENLAB_PASSWORD

export class Openlab {

    hasAuth() {
        return NEXUS_NPM_PASS || (OPENLAB_USERNAME && OPENLAB_PASSWORD)
    }

    getAuth() {
        if (NEXUS_NPM_PASS) {
            return `Basic ${NEXUS_NPM_PASS}`
        }

        if (OPENLAB_USERNAME !== undefined && OPENLAB_PASSWORD !== undefined) {
            const authStr = `${OPENLAB_USERNAME}:${OPENLAB_PASSWORD}`
            return `Basic ${btoa(authStr)}`
        }
        // Credentials not provided — skip auth
        return undefined
    }

    getHeaders() {
        const auth = this.getAuth();
        if (auth) {
            return {
                'Authorization': auth,
            }
        }
        return {}
    }

    username() {
        if (OPENLAB_USERNAME) {
            return OPENLAB_USERNAME
        }
        if (NEXUS_NPM_PASS) {
            // NEXUS_NPM_PASS is a pre-computed Basic token: base64("user:pass")
            const decoded = Buffer.from(NEXUS_NPM_PASS, "base64").toString("utf8")
            const colon = decoded.indexOf(":")
            return colon === -1 ? decoded : decoded.slice(0, colon)
        }
        return "anonymous"
    }

    host() {
        if (KOALA_REPO) {
            return KOALA_REPO
        }
        return `${this.webRepositoryBaseUrl()}/${DEFAUL_KOALA_REPO_NAME}/`
    }

    restBaseUrl() {
        return `${this.rootUrl()}/service/rest/v1`
    }

    webRepositoryBaseUrl() {
        return `${this.rootUrl()}/repository`
    }

    rootUrl() {
        const rootUrl = 'https://nexus.cn.bz-openlab.ru:10443'
        if (KOALA_REPO) {
            Message.warning(`Ignore(unsupported currently) env.var. KOALA_REPO('${KOALA_REPO}'). Using '${rootUrl}'...`)
        }
        return rootUrl
    }

    rawPackageUrl(name, version, file) {
        const host = this.host();
        return host + name + '/' + version + '/' + file
    }

    // https://help.sonatype.com/en/assets-api.html
    async searchAssets(params) {
        const resultJsonString = await Http.httpGet(
            `${this.restBaseUrl()}/search/assets?${querystring.stringify(params)}`,
            this.getHeaders()
        )
        return JSON.parse(resultJsonString)
    }

    async downloadRawFile(packageName, packageVersion, fileName, outDir, outFile) {
        await Http.downloadFile(
            this.rawPackageUrl(packageName, packageVersion, fileName),
            outDir,
            outFile,
            this.getHeaders()
        )
    }

    /**
     * Lists unique version directories of a raw package on nexus,
     * e.g. "ohos-sdk" → ["5.0.0.24", "6.0.0.43", "26.0.0.28", ...].
     * The search API has no "list versions" query for raw repos (a raw
     * asset's group is its full directory path), so keyword-search the
     * package name and collect the first path segment after the package.
     * Only dotted-numeric segments count as versions: branch directories
     * (e.g. "v136") are not addressable by {@link rawPackageUrl} and are
     * skipped.
     */
    async listRawPackageVersions(packageName) {
        const versions = new Set()
        const prefix = `/${packageName}/`
        let continuationToken
        let pageCount = 0
        do {
            const params = { repository: DEFAUL_KOALA_REPO_NAME, q: packageName }
            if (continuationToken) params.continuationToken = continuationToken
            const result = await this.searchAssets(params)
            continuationToken = result.continuationToken
            for (const item of result.items ?? []) {
                if (!item.path || !item.path.startsWith(prefix)) continue
                const version = item.path.slice(prefix.length).split("/")[0]
                if (version && VERSION_DIR_PATTERN.test(version)) versions.add(version)
            }
            if (continuationToken && ++pageCount >= MAX_SEARCH_PAGES) {
                throw new Error(`search for '${packageName}' exceeded ${MAX_SEARCH_PAGES} pages without completing`)
            }
        } while (continuationToken)
        return [...versions].sort(compareVersions)
    }

    async downloadRawArchive(packageName, packageVersion, fileName, outDir, stripPrefix = null, copy = false) {
        await Http.downloadArchive(
            this.rawPackageUrl(packageName, packageVersion, fileName),
            outDir,
            stripPrefix,
            this.getHeaders(),
            copy
        )
    }

    async downloadRawArchiveFromUrl(url, outDir, stripPrefix = null, copy = false) {
        await Http.downloadArchive(
            url,
            outDir,
            stripPrefix,
            this.getHeaders(),
            copy
        )
    }

    /** The web URL of one asset in a repository — authoritative, not index-backed. */
    repositoryAssetUrl(repository, assetPath) {
        const suffix = assetPath.startsWith('/') ? assetPath : `/${assetPath}`
        return `${this.webRepositoryBaseUrl()}/${repository}${suffix}`
    }

    /**
     * True when an asset sits at `assetPath`, straight from the blob store.
     *
     * Uses HEAD, deliberately: `search/assets` is served from an index that lags
     * a few seconds behind an upload or a delete, so a search-based check reports
     * a just-uploaded file as absent and a just-deleted one as present.
     */
    async assetExistsAtPath(repository, assetPath) {
        const status = await Http.httpHead(this.repositoryAssetUrl(repository, assetPath), this.getHeaders())
        if (status === 200) {
            return true
        }
        if (status === 404) {
            return false
        }
        throw new Error(`Cannot tell whether '${assetPath}' exists (http ${status})`)
    }

    /**
     * Finds one asset by its exact path in a repository, or undefined.
     *
     * The `name` filter does not match raw-repo paths, so this searches by
     * keyword (`q`) and compares the full `path` itself. Keyword search can span
     * pages, hence the continuationToken walk — it stops at the first exact hit,
     * which for a caller's own file is on the first page.
     *
     * `waitMs` rides out the search index's lag after a recent upload: the asset
     * is already readable over HTTP while the index still has no record of it,
     * and the index is the only place its id can be read. Polls every 500 ms and
     * gives up after `waitMs`.
     *
     * Returns the asset record, whose `id` is what [deleteAsset] needs.
     */
    async findAssetByPath(repository, assetPath, waitMs = 0) {
        const wanted = assetPath.startsWith('/') ? assetPath : `/${assetPath}`
        const keyword = wanted.split('/').filter(Boolean).pop() ?? wanted
        const deadline = Date.now() + waitMs

        for (;;) {
            let continuationToken = undefined

            do {
                const params = { "repository": repository, "q": keyword }
                if (continuationToken !== undefined) {
                    params.continuationToken = continuationToken
                }
                const page = await this.searchAssets(params)
                const hit = (page.items ?? []).find(asset => asset.path === wanted)
                if (hit !== undefined) {
                    return hit
                }
                continuationToken = page.continuationToken
            } while (continuationToken)

            if (Date.now() >= deadline) {
                return undefined
            }
            await sleep(500)
        }
    }

    /**
     * Deletes one asset by its id. Nexus answers 204 on success, 404 when the id
     * is unknown, and 403 when the account lacks delete rights.
     *
     * This is permanent: a hosted raw repository has no trash, so a deleted
     * asset cannot be restored through the API or the web UI.
     */
    async deleteAsset(assetId) {
        return await Http.httpDelete(`${this.restBaseUrl()}/assets/${assetId}`, this.getHeaders())
    }

    /**
     * Deletes the asset at `assetPath` if it exists. Returns true when something
     * was deleted, false when there was nothing there — so a caller can use it
     * as a "make this path free" step without caring whether it was occupied.
     *
     * Existence comes from the blob store (HEAD) and the id from the search
     * index, so `waitMs` is spent only when the two disagree — i.e. the asset is
     * really there but the index has not caught up yet.
     */
    async deleteAssetByPath(repository, assetPath, waitMs = 10000) {
        if (!await this.assetExistsAtPath(repository, assetPath)) {
            return false
        }
        const asset = await this.findAssetByPath(repository, assetPath, waitMs)
        if (asset === undefined) {
            throw new Error(`'${assetPath}' is present but the Nexus search index has no id for it yet; retry in a moment`)
        }
        const status = await this.deleteAsset(asset.id)
        if (status !== 204) {
            throw new Error(`Failed to delete '${assetPath}' (${status}); the asset is still there`)
        }
        return true
    }

    async uploadRawPackage(packageName, packageVersion, filePath) {
        const fileName = path.basename(filePath)
        await Http.uploadFile(
            this.rawPackageUrl(packageName, packageVersion, fileName),
            filePath,
            this.getHeaders(),
        )
    }
}
