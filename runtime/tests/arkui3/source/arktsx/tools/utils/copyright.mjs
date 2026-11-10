/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import fs from "fs"
import path from "path"
import chalk from "chalk"
import process from "process"
import { posixPath } from "./filesystem/files.mjs"
import { Command } from "commander"

let root = "."
let dryRun = false
let exclude = "\/node_modules\/|\/build.*\/|\/lib\/|\/libs\/|\/dist\/|\/golden\/|\/test\/|\/interface_sdk-js\/"
const extList = "mjs,js,ts,ets,c,cpp,cc,h,json5"
let ext = extList.split(',')

const year = new Date().getFullYear()
const copyright = `/*
 * Copyright (c) ${year} Huawei Device Co., Ltd.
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
 */`

const app = new Command("copyright")
app.description("Adds copyright to files")
    .option("-r, --root <root>", "the root dir containing the files to copyright", root)
    .option("-x, --ext-list <list>", "the comma-separated list of the file extensions to copyright", extList)
    .option("-e, --exclude <regex>", "exclude paths matching regex", exclude)
    .option("-d, --dry-run", "only print the files selected", dryRun)
    .action(async (options) => {
        root = posixPath(options.root)
        if (!root.startsWith("/")) {
            root = path.join(process.cwd(), root)
        }

        if (!fs.existsSync(root)) {
            console.log(chalk.red("error: root directory not found: " + root))
            process.exit(1)
        }

        ext = options.extList.split(',')

        exclude = options.exclude
        dryRun = options.dryRun
    })

function match(file) {
    return ext.filter(e => file.endsWith(`.${e}`)).length > 0 && !file.match(exclude)
}

function applyCopyright(file) {
    const content = fs.readFileSync(file, "utf8")
    if (content.match(/.*\*.*copyright \(c\).*/i)) {
        return
    }

    if (dryRun) {
        console.log(chalk.green("would copyright: " + file))
        return
    }
    console.log(chalk.green("copyright: " + file))
    const lines = content.split(/\r?\n/)
    let insertNum = 0
    let skipNum = 0
    for (const line of lines) {
        const shebang = line.startsWith("#!/")
        if (line.length !== 0 && !shebang) {
            break
        }
        skipNum++
        if (shebang) {
            insertNum = skipNum
            break
        }
    }
    if (insertNum > 0) {
        fs.writeFileSync(file, "")
        lines.splice(insertNum, 0, copyright)
        let nl = ""
        for (const line of lines) {
            fs.appendFileSync(file, nl + line);
            nl = "\n"
        }
        return
    }
    fs.writeFileSync(file, copyright + "\n\n" + content)
}

function traverse(root){
    fs.readdirSync(root, { withFileTypes: true }).forEach(entry => {
        const fullPath = path.join(root, entry.name)
        if (entry.isDirectory()) {
            traverse(fullPath)
        }
        else if (match(fullPath)) {
            applyCopyright(fullPath)
        }
    })
}

app.parse()
traverse(root)