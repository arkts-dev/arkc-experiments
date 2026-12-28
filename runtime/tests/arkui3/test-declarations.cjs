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
const root = mkdtempSync(join(tmpdir(), "declarations ' $-"))

function generate(buffered) {
    const ninja = createNinja()
    function unit(name, input, deps) {
        const dir = join(root, name)
        mkdirSync(dir, { recursive: true })
        const configPath = join(dir, 'ui2abcconfig.json')
        const compilerOptions = { package: name, baseUrl: dir, paths: { numbers: [join(root, 'numbers')] } }
        const content = JSON.stringify({ compilerOptions })
        if (buffered) ninja.fs.writeFileSync(configPath, content)
        else writeFileSync(configPath, content)
        const output = join(dir, 'common.abc')
        const driver = { kind: 'libarkts', command: process.execPath, args: [join(__dirname, 'compiler-driver.js')] }
        register(assert.fail, escapeNinjaPath, ninja, join(dir, 'build.ninja'), {
            compilerDriver: driver, configPath, sourceFiles: [join(dir, input)], simultaneous: true,
            outputAbcPath: output, extraArgs: '', dependencyStampPaths: deps.map(path => path + '.stamp'),
        })
        return output
    }
    const lib = unit('numbers', 'index.ets', [])
    const app = unit('app', 'client.ets', [lib])
    ninja.root(join(root, 'build.ninja'))
    ninja.dump()
    return { lib, app, rule: readFileSync(join(root, 'app/build.ninja'), 'utf8') }
}

try {
    const { lib, app, rule } = generate(true)
    assert.match(rule, /linux_host_tools\/bin\/es2panda/)
    assert.doesNotMatch(rule, /--dependencies/)
    const config = JSON.parse(readFileSync(app + '.config.json', 'utf8'))
    assert.deepEqual(config.compilerOptions.dependencies.numbers, { path: lib, declarations: lib + '.etsd' })
    const build = () => execFileSync('ninja', [app], { cwd: root, encoding: 'utf8' })
    const write = (value, type = 'int') => writeFileSync(join(root, 'numbers/index.ets'),
        'export function answer(): ' + type + ' { return ' + value + ' }')
    writeFileSync(join(root, 'app/client.ets'), 'import {answer} from "numbers"\nfunction main(): void { console.log(answer()) }')
    write('42')
    build()
    const mtime = path => statSync(path, { bigint: true }).mtimeNs
    const original = [mtime(lib), mtime(app), mtime(lib + '.etsd')]
    write('21')
    build()
    assert.notEqual(mtime(lib), original[0])
    assert.equal(mtime(app), original[1])
    assert.equal(mtime(lib + '.etsd'), original[2])
    write('"hello"', 'string')
    build()
    assert.notEqual(mtime(app), original[1])
    assert.notEqual(mtime(lib + '.etsd'), original[2])
    assert.match(build(), /no work to do/)

    const valid = mtime(lib + '.etsd')
    const image = readFileSync(app)
    write('missing')
    assert.throws(build)
    assert.equal(mtime(lib + '.etsd'), valid)
    write('"hello"', 'string')
    assert.match(generate(false).rule, /--dependencies/)
    build()
    assert.deepEqual(readFileSync(app), image)
    assert.equal(mtime(lib + '.etsd'), valid)
    assert.match(build(), /no work to do/)

    const read = path => readFileSync(path, 'utf8')
    assert.throws(() => configureDependencies(config, [lib], read), /Duplicate declaration producer/)
    const overlay = { compilerOptions: { paths: { numbers: [] } } }
    configureDependencies(overlay, [lib], () => JSON.stringify({ exclude: ['excluded.ets'] }))
    assert.deepEqual(overlay.compilerOptions.dependencies, {})
} finally {
    rmSync(root, { force: true, recursive: true })
}
