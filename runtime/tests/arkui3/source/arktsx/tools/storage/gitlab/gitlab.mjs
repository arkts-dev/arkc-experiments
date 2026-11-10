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

import path from "path"
import process from "process"
import { execCmd } from "../../utils/system.mjs"
import { Http } from "../../utils/http.mjs"

// Set both GITLAB_USERNAME/GITLAB_TOKEN in your ENV to use Gitlab storage
const GITLAB_USERNAME = process.env.GITLAB_USERNAME
const GITLAB_TOKEN = process.env.GITLAB_TOKEN
const DEPLOY_TOKEN = "EMPTY_DEPLOY_TOKEN"
const KOALA_DEPLOY = "EMPTY_KOALA_DEPLOY"

export class GitLab {
    hasAuth() {
        return GITLAB_USERNAME && GITLAB_TOKEN
    }

    getAuth() {
        if (GITLAB_USERNAME === undefined) {
            throw new Error(`Environment variable GITLAB_USERNAME is not specified`)
        }
        if (GITLAB_TOKEN === undefined) {
            throw new Error(`Environment variable GITLAB_TOKEN is not specified`)
        }
        return { user: GITLAB_USERNAME, token: GITLAB_TOKEN } 
    }

    getHeaders() {
        const {user, token} = this.getAuth()
        const authStr = `${user}:${token}`
        const auth = `Basic ${btoa(authStr)}`
        return {
            'Authorization': auth
        }
    }

    host() {
        return 'https://rnd-gitlab-msc.huawei.com/api/v4/'
    }

    rawPackageUrl(name, version, file) {
        const host = this.host()
        const path = 'projects/3921/packages/generic/'
        return host + path + name + '/' + version + '/' + file
    }

    async downloadRawFile(packageName, packageVersion, fileName, outDir, outFile) {
        await Http.downloadFile(
            this.rawPackageUrl(packageName, packageVersion, fileName),
            outDir,
            outFile,
            this.getHeaders()
        )
    }
    
    async downloadRawArchive(packageName, packageVersion, fileName, outDir, stripPrefix=null, copy=false) {
        await Http.downloadArchive(
            this.rawPackageUrl(packageName, packageVersion, fileName),
            outDir,
            stripPrefix,
            this.getHeaders(),
            copy
        )
    }

    async downloadRawArchiveFromUrl(url, outDir, stripPrefix=null) {
        await Http.downloadArchive(
            url,
            outDir,
            stripPrefix,
            this.getHeaders()
        )
    }
    
    async uploadRawPackage(packageName, packageVersion, filePath) {

        // Improve: use nodejs api

        const fileName = path.basename(filePath)
        return execCmd("curl", [
            "--insecure",
            "--header", `\"DEPLOY_TOKEN: ${DEPLOY_TOKEN}\"`,
            "--user", `\"koala-deploy:${KOALA_DEPLOY}\"`,
            "--upload-file", filePath,
            `https://rnd-gitlab-msc.huawei.com/api/v4/projects/3921/packages/generic/${packageName}/${packageVersion}/${fileName}`
        ])
    }
}
