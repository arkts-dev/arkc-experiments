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

import path from 'path'
import fs from 'fs'
import { ohConf } from './ohconf.mjs'
import { sdkInfo, OH_SDK_COMPONENT } from './download.mjs'
import { Message } from '../../utils/log/message.mjs'

export async function info(options) {
    const conf = ohConf(options.conf)

    if (options.sdkComponentPath) {
        const key = options.sdkComponentPath
        if (key === "hdc") {
            const h = conf.hdcPath(false)
            if (h) console.log(h)
        } else if (key === "sdk") {
            const p = conf.sdkPath(false)
            if (!p) {
                const dest = conf.value("sdk_path", false, false)
                const abs = dest ? path.resolve(path.dirname(conf.config), dest) : "not configured"
                Message.error(`SDK path not found: ${abs}`)
                return
            }
            const info = sdkInfo(p, OH_SDK_COMPONENT.ets)
            console.log(path.dirname(info.path))
        } else {
            const p = conf.sdkPath(false)
            if (!p) {
                const dest = conf.value("sdk_path", false, false)
                const abs = dest ? path.resolve(path.dirname(conf.config), dest) : "not configured"
                Message.error(`SDK path not found: ${abs}`)
                return
            }
            const info = sdkInfo(p, OH_SDK_COMPONENT[key])
            console.log(info.path)
        }
    } else if (options.name) {
        console.log(conf.name(options.name))
    } else if (options.version) {
        if (options.version === "sdk") {
            const v = conf.sdkVersion(false)
            if (v) console.log(v)
        } else if (options.version === "api") {
            const p = conf.sdkPath(false)
            if (!p) {
                Message.error("SDK path not found")
                return
            }
            const etsInfo = sdkInfo(p, OH_SDK_COMPONENT.ets)
            const uniPkgPath = path.join(etsInfo.path, "oh-uni-package.json")
            if (!fs.existsSync(uniPkgPath)) {
                Message.error(`File not found: ${uniPkgPath}`)
                return
            }
            const uniPkg = JSON.parse(fs.readFileSync(uniPkgPath, "utf8"))
            if (uniPkg.apiVersion) console.log(uniPkg.apiVersion)
        } else {
            const v = conf.toolsVersion(false)
            if (v) console.log(v)
        }
    }
}
