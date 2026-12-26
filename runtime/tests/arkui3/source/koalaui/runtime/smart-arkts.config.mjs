// @ts-check

/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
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

/**
 * Configuration for @koalaui/runtime package using mjs frontend
 */

import { fileURLToPath } from 'url';
import { dirname, join, parse, relative } from 'path';
import { readdirSync } from 'fs'

const __dirname = dirname(fileURLToPath(import.meta.url));

const packageName = 'arkui.incremental.runtime'
const exports = (() => {
    const sourceFiles = readdirSync(join(__dirname, 'src'), {
        recursive: true,
        withFileTypes: true,
    }).filter(it => it.isFile()).map(it => join(it.path ?? it.parentPath, it.name))
    const exports = Object.fromEntries(sourceFiles.map(file => {
        const parsed = parse(relative(join(__dirname, 'src'), file))
        const dirKey = parsed.dir.length ? parsed.dir.replaceAll('/', '.') + '.' : ''
        const key = `${packageName}.${dirKey}${parsed.name}`
        return [key, file]
    }))
    exports['arkui.incremental.runtime'] = join(__dirname, 'src')
    exports['@koalaui/runtime/state'] = join(__dirname, 'src', 'state')
    exports['@koalaui/runtime/annotations'] = join(__dirname, 'src', 'annotations')
    return exports
})()
const arktsconfigTemplate = {
    compilerOptions: {
        package: packageName,
        baseUrl: join(__dirname, 'src'),
        outDir: join(__dirname, 'build'),
        // convert exports values to arrays
        paths: Object.fromEntries(Object.entries(exports).map(it => [it[0], [it[1]]])),
    },
    include: [ join(__dirname, 'src/**/*.ets') ],
    plugins: {
        memo: "@koalaui/memo-plugin-ng"
    },
    memoPluginOptions: {
        contextImport: "@koalaui/runtime/state",
        skipDiagnostics: true
    }
}

// no defineConfig invocation. The reason is that we can not import from @koalaui/smart-arkts, because in arkui3 smart-arkts is bundled in @idlizer/ui2abc and not available globally.
export default {
    targets: {
        // target that builds nothing but provides exports
        main: {
            kind: 'manual',
            exports,
            dependencies: [
                { internal: 'bin' }
            ]
        },
        // provides physical .abc files
        bin: {
            kind: 'manual',
            bin: 'build/runtime.abc',
            arktsconfigTemplate,
        },
        // target for `arkts`
        lib: {
            kind: 'single',
            baseUrl: 'src',
            package: 'arkui.incremental.runtime',
            plugins: {
                'memo': '@koalaui/memo-plugin-ng'
            },
            exports: {
                'arkui.incremental.runtime.annotations': './src/annotations',
                'arkui.incremental.runtime.state': './src/state',
            }
        },
        test: {
            package: '@koalaui/runtime-tests',
            baseUrl: '.',
            exports: {
                '@koalaui/runtime/state': 'src/state',
            },
            include: [
                'src/**/*.ets',
                'test/**/*.ets'
            ],
            exclude: [
                'test/states/state_basics.test.ets'
            ],
            dependencies: [
                { external: '@koalaui/harness' }
            ],
            plugins: {
                'memo': '@koalaui/memo-plugin-ng'
            },
            arktsconfigTemplate: {
                memoPluginOptions: {
                    contextImport: '@koalaui/runtime/state'
                }
            }
        }
    }
};
