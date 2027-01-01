'use strict'

const assert = require('node:assert/strict')
const { execFileSync } = require('node:child_process')
const { mkdtempSync, writeFileSync, statSync, rmSync, mkdirSync, readFileSync } = require('node:fs')
const { tmpdir } = require('node:os')
const { join, resolve } = require('node:path')
const register = require('./declaration-build.cjs')
const { configureDependencies } = require('./compiler-driver.js')
const sdk = resolve(process.argv[2], 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui')
const { createNinja, escapeNinjaPath } = require(join(sdk, 'smart-arkts/lib/src/build/ninja.js'))
const { resolveDependencies } = require(join(sdk, 'smart-arkts/lib/src/build/dependency_collector.js'))
const root = mkdtempSync(join(tmpdir(), "declarations ' $-"))

async function generate(buffered) {
    const ninja = createNinja()
    const targets = []
    const rootConfig = { projectRoot: root, config: { targets } }
    const image = name => join(root, name, 'common.abc')
    async function unit(name, input, dependency) {
        const dependencies = dependency ? [{ internal: { targetId: dependency } }] : []
        const target = { targetId: name, targetKind: 'single-target', dependencies }
        targets.push(target)
        const deps = await resolveDependencies({ rootConfig, target, platformId: 'common' })
        const dir = join(root, name)
        mkdirSync(dir, { recursive: true })
        const configPath = join(dir, 'ui2abcconfig.json')
        const paths = { numbers: [join(root, 'numbers')], api: [join(root, 'api')] }
        const compilerOptions = { package: name, baseUrl: dir, paths }
        const content = JSON.stringify({ compilerOptions })
        if (buffered) ninja.fs.writeFileSync(configPath, content)
        else writeFileSync(configPath, content)
        const output = image(name)
        const driver = { kind: 'libarkts', command: process.execPath, args: [join(__dirname, 'compiler-driver.js')] }
        register(assert.fail, escapeNinjaPath, ninja, join(dir, 'build.ninja'), {
            compilerDriver: driver, configPath, sourceFiles: [join(dir, input)], simultaneous: true,
            outputAbcPath: output, extraArgs: '', dependencyStampPaths: deps.map(dep => image(dep.name) + '.stamp'),
        })
        return output
    }
    const lib = await unit('numbers', 'index.ets')
    const api = await unit('api', 'index.ets', 'numbers')
    const app = await unit('app', 'client.ets', 'api')
    ninja.root(join(root, 'build.ninja'))
    ninja.dump()
    return { lib, api, app, rule: readFileSync(join(root, 'app/build.ninja'), 'utf8') }
}

async function test() {
    const { lib, api, app, rule } = await generate(true)
    assert.match(rule, /linux_host_tools\/bin\/es2panda/)
    assert.doesNotMatch(rule, /--dependencies/)
    const config = JSON.parse(readFileSync(app + '.config.json', 'utf8'))
    assert.deepEqual(config.compilerOptions.dependencies.numbers, { path: lib + '.etsd' })
    const build = () => execFileSync('ninja', [app], { cwd: root, encoding: 'utf8' })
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
}

test().finally(() => rmSync(root, { force: true, recursive: true }))
