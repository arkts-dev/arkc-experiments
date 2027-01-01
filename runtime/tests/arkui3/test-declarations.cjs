'use strict'

const assert = require('node:assert/strict')
const { execFileSync } = require('node:child_process')
const { mkdtempSync, writeFileSync, statSync, rmSync, mkdirSync, readFileSync } = require('node:fs')
const { tmpdir } = require('node:os')
const { dirname, join, resolve } = require('node:path')
const register = require('./declaration-build.cjs')
const { configureDependencies } = require('./compiler-driver.js')
const sdk = resolve(process.argv[2], 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui')
const { createNinja, escapeNinjaPath } = require(join(sdk, 'smart-arkts/lib/src/build/ninja.js'))
const { resolveDependencies } = require(join(sdk, 'smart-arkts/lib/src/build/dependency_collector.js'))
const root = mkdtempSync(join(tmpdir(), "declarations ' $-"))

async function generate(buffered, platform = false) {
    const ninja = createNinja()
    const targets = []
    const rootConfig = { projectRoot: root, config: { targets } }
    const image = (name, id = 'common') => join(root, name, id, id + '.abc')
    async function unit(name, input, dependency, id = 'common') {
        const common = id === 'common'
        const packageName = common ? name : name + '/platform'
        const dependencies = dependency ? [{ internal: { targetId: dependency } }] : []
        const target = { targetId: packageName, targetKind: 'single-target', dependencies }
        targets.push(target)
        const deps = await resolveDependencies({ rootConfig, target, platformId: id })
        const output = image(name, id)
        const dir = common ? join(root, name) : dirname(output)
        mkdirSync(dirname(output), { recursive: true })
        const configPath = join(dirname(output), 'ui2abcconfig.json')
        const paths = { numbers: [join(root, 'numbers')], api: [join(root, 'api')] }
        const compilerOptions = { package: packageName, baseUrl: dir, paths }
        const exclude = platform && packageName === 'numbers' ? [join(dir, 'platform/**/*')] : undefined
        const content = JSON.stringify({ compilerOptions, exclude })
        if (buffered) ninja.fs.writeFileSync(configPath, content)
        else writeFileSync(configPath, content)
        const driver = { kind: 'libarkts', command: process.execPath, args: [join(__dirname, 'compiler-driver.js')] }
        const sourceFiles = [join(dir, input)]
        if (exclude) sourceFiles.push(join(dir, 'types.ets'))
        register(assert.fail, escapeNinjaPath, ninja, join(dir, 'build.ninja'), {
            compilerDriver: driver, configPath, sourceFiles, simultaneous: true,
            outputAbcPath: output, extraArgs: '', dependencyStampPaths: deps.map(dep => image(dep.name) + '.stamp'),
        })
        return output
    }
    const lib = await unit('numbers', 'index.ets')
    const api = await unit('api', 'index.ets', 'numbers')
    const app = await unit('app', 'client.ets', 'api')
    const implementation = platform && await unit('numbers', 'detail.ets', undefined, 'linux')
    ninja.root(join(root, 'build.ninja'))
    ninja.dump()
    return { lib, api, app, implementation, rule: readFileSync(join(root, 'app/build.ninja'), 'utf8') }
}

async function test() {
    const { lib, api, app, rule } = await generate(true)
    assert.match(rule, /linux_host_tools\/bin\/es2panda/)
    assert.doesNotMatch(rule, /--dependencies/)
    const config = JSON.parse(readFileSync(app + '.config.json', 'utf8'))
    assert.deepEqual(config.compilerOptions.dependencies.numbers, { path: lib + '.etsd' })
    const build = (target = app) => execFileSync('ninja', [target], { cwd: root, encoding: 'utf8' })
    const write = (value, { type = 'int', field = 'int' } = {}) => writeFileSync(join(root, 'numbers/index.ets'),
        `export function answer(): ${type} { return ${value} }
         export class Box { value?: ${field} }`)
    writeFileSync(join(root, 'api/index.ets'), 'export {answer, Box} from "numbers"')
    writeFileSync(join(root, 'app/client.ets'), `import {answer, Box} from "api"
        function main(): void { console.log(answer()); console.log(new Box().value) }`)
    write('42')
    build()
    const mtime = path => statSync(path, { bigint: true }).mtimeNs
    const original = [mtime(lib), mtime(app), mtime(lib + '.etsd')]
    const apiTime = mtime(api)
    const apiDeclaration = mtime(api + '.etsd')
    const initialApi = readFileSync(api + '.etsd')
    const initialApp = readFileSync(app)
    write('21')
    build()
    assert.notEqual(mtime(lib), original[0])
    assert.equal(mtime(app), original[1])
    assert.equal(mtime(lib + '.etsd'), original[2])
    assert.equal(mtime(api), apiTime)
    assert.equal(mtime(api + '.etsd'), apiDeclaration)

    // The facade publishes the identity of Box. Its field type belongs to
    // numbers, so the app must track that producer even if api.etsd is unchanged.
    write('21', { field: 'string' })
    build()
    assert.notEqual(mtime(app), original[1])
    assert.notEqual(mtime(lib + '.etsd'), original[2])
    assert.notEqual(mtime(api), apiTime)
    assert.equal(mtime(api + '.etsd'), apiDeclaration)
    assert.deepEqual(readFileSync(api + '.etsd'), initialApi)
    assert.notDeepEqual(readFileSync(app), initialApp)
    assert.match(build(), /no work to do/)

    // A re-exported function also publishes its overload signatures.
    const fieldChange = mtime(app)
    write('"hello"', { type: 'string', field: 'string' })
    build()
    assert.notEqual(mtime(app), fieldChange)
    assert.notEqual(mtime(api + '.etsd'), apiDeclaration)
    assert.notDeepEqual(readFileSync(api + '.etsd'), initialApi)
    assert.match(build(), /no work to do/)

    const valid = mtime(lib + '.etsd')
    const image = readFileSync(app)
    write('missing')
    assert.throws(build)
    assert.equal(mtime(lib + '.etsd'), valid)
    write('"hello"', { type: 'string', field: 'string' })
    assert.match((await generate(false)).rule, /--dependencies/)
    build()
    assert.deepEqual(readFileSync(app), image)
    assert.equal(mtime(lib + '.etsd'), valid)
    assert.match(build(), /no work to do/)
    const previous = mtime(app)
    write('42', { field: 'string' })
    build()
    assert.notEqual(mtime(app), previous)
    assert.deepEqual(readFileSync(api + '.etsd'), initialApi)
    const restored = mtime(api + '.etsd')
    write('42')
    build()
    assert.equal(mtime(api + '.etsd'), restored)
    assert.deepEqual(readFileSync(app), initialApp)
    assert.match(build(), /no work to do/)

    const read = path => readFileSync(path, 'utf8')
    assert.throws(() => configureDependencies(config, [lib], read), /Duplicate declaration producer/)
    const overlay = { compilerOptions: { paths: { numbers: [] } } }
    configureDependencies(overlay, [lib], () => JSON.stringify({ exclude: ['excluded.ets'] }))
    assert.deepEqual(overlay.compilerOptions.dependencies, {})

    // Platform headers belong in the common interface, but their executable
    // implementation is provided separately. The client must depend on ETSD.
    const dir = join(root, 'numbers/platform')
    mkdirSync(dir)
    const index = join(dir, 'index.ets')
    writeFileSync(index, 'export { read } from "./detail"')
    const header = join(dir, 'detail.d.ets')
    const spare = join(dir, 'extra.d.ets')
    const declare = type => writeFileSync(header, `import { Box } from "../"
        export function read(x: Box): ${type}`)
    writeFileSync(join(root, 'api/index.ets'), 'export { read, Box } from "numbers"')
    writeFileSync(join(root, 'app/client.ets'), `import { read, Box } from "api"
        function main(): void { console.log(read(new Box())) }`)
    writeFileSync(join(root, 'numbers/types.ets'), 'export class Box { value: int = 42 }')
    for (const buffered of [true, false]) {
        // The SDK test package imports a header directly, without a platform index.
        if (!buffered) rmSync(index)
        const path = buffered ? 'numbers/platform' : './platform/detail'
        writeFileSync(join(root, 'numbers/index.ets'), `export { Box } from "./types"
            export * from "${path}"`)
        declare('int')
        writeFileSync(spare, 'export class Extra { value: int }')
        const { implementation } = await generate(buffered, true)
        writeFileSync(join(root, 'numbers/linux/detail.ets'), `import { Box } from "numbers/types"
            export function read(x: Box): int { return x.value }`)
        // The SDK supplies no dependency stamp for the target's own common unit.
        rmSync(lib + '.etsd')
        build(implementation)
        const linux = JSON.parse(read(implementation + '.config.json'))
        assert.deepEqual(linux.compilerOptions.dependencies.numbers, { path: lib + '.etsd' })
        assert.match(build(implementation), /no work to do/)
        build()
        const cfg = JSON.parse(read(app + '.config.json'))
        assert.deepEqual(cfg.compilerOptions.dependencies.numbers, { path: lib + '.etsd' })
        const originalContract = readFileSync(lib + '.etsd')
        const originalClient = readFileSync(app)
        assert.ok(originalContract.includes('numbers.platform.detail'))
        assert.match(build(), /no work to do/)
        declare('string')
        build()
        assert.notDeepEqual(readFileSync(lib + '.etsd'), originalContract)
        assert.notDeepEqual(readFileSync(app), originalClient)
        assert.match(build(), /no work to do/)

        // Even a header outside the executable's import graph is an API input.
        const updated = readFileSync(lib + '.etsd')
        const client = readFileSync(app)
        writeFileSync(spare, 'export class Extra { value: string }')
        build()
        assert.notDeepEqual(readFileSync(lib + '.etsd'), updated)
        assert.deepEqual(readFileSync(app), client)
        assert.match(build(), /no work to do/)
    }
}

test().finally(() => rmSync(root, { force: true, recursive: true }))
