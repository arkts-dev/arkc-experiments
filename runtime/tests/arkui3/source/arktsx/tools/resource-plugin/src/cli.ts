/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { ResourceGenerator, ResourceConfig } from './generator'

interface CliOptions {
    input?: string
    output?: string
    package?: string
    locale?: string
    locales?: string[]
    force?: boolean
    manifest?: string
    assets?: string[]
}

async function main(options: CliOptions): Promise<void> {
    const config: ResourceConfig = {
        inputDir: options.input || 'assets',
        outputDir: options.output || 'lib/res',
        packageName: options.package || 'app.resources',
        defaultLocale: options.locale || 'default',
        supportedLocales: options.locales || ['default', 'en-US'],
        force: options.force || false
    }

    const generator = new ResourceGenerator(config)
    await generator.generate()

    if (options.manifest) {
        generator.generateManifest(options.assets, options.manifest)
    }
}

// CLI interface
if (require.main === module) {
    const args = process.argv.slice(2)
    const options: CliOptions = {}

    for (let i = 0; i < args.length; i++) {
        const arg = args[i]
        switch (arg) {
            case '--input':
            case '-i':
                options.input = args[++i]
                break
            case '--output':
            case '-o':
                options.output = args[++i]
                break
            case '--package':
            case '-p':
                options.package = args[++i]
                break
            case '--locale':
            case '-l':
                options.locale = args[++i]
                break
            case '--locales':
                options.locales = args[++i].split(',')
                break
            case '--force':
            case '-f':
                options.force = true
                break
            case '--manifest':
                options.manifest = args[++i]
                break
            case '--assets':
                options.assets = args[++i].split(',')
                break
            case '--help':
            case '-h':
                console.log(`
Resource Plugin - Generate ArkTS resource access code

Usage: resource-plugin [options]

Options:
  -i, --input <dir>      Input resources directory (default: "resources")
  -o, --output <dir>     Output directory (default: "lib/res")
  -p, --package <name>   Package name (default: "app.resources")
  -l, --locale <name>    Default locale (default: "default")
  --locales <list>       Supported locales (default: "default,en-US")
  -f, --force            Force regeneration even if resources unchanged
  --manifest <path>      Additionally write resources-manifest.txt
  --assets <list>        Comma-separated asset paths (folders and/or files) to list
  -h, --help             Show this help

Example:
  resource-plugin -i resources -o lib/res -l default --locales default,en-US,zh-CN
                `)
                process.exit(0)
            default:
                console.error(`Unknown option: ${arg}`)
                process.exit(1)
        }
    }

    main(options).catch(console.error)
}

export { ResourceGenerator, ResourceConfig }