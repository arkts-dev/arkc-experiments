'use strict'

const assert = require('node:assert/strict')
const { execFileSync } = require('node:child_process')
const { mkdtempSync, writeFileSync, statSync, rmSync, mkdirSync } = require('node:fs')
const { tmpdir } = require('node:os')
const { join, resolve } = require('node:path')
const register = require('./declaration-build.cjs')
const sdk = resolve(process.argv[2], 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui')
const { createNinja, escapeNinjaPath } = require(join(sdk, 'smart-arkts/lib/src/build/ninja.js'))
const ninja = createNinja()
const root = mkdtempSync(join(tmpdir(), 'declarations-'))

function unit(name, input, deps) {
    const dir = join(root, name)
    mkdirSync(dir)
    const configPath = join(dir, 'ui2abcconfig.json')
    const compilerOptions = { package: name, baseUrl: dir, paths: { numbers: [join(root, 'numbers')] } }
    writeFileSync(configPath, JSON.stringify({ compilerOptions }))
    const output = join(dir, 'common.abc')
    const driver = { kind: 'libarkts', command: process.execPath, args: [join(__dirname, 'compiler-driver.js')] }
    register(assert.fail, escapeNinjaPath, ninja, join(dir, 'build.ninja'), {
        compilerDriver: driver, configPath, sourceFiles: [join(dir, input)], simultaneous: true,
        outputAbcPath: output, extraArgs: '', dependencyStampPaths: deps.map(path => path + '.stamp'),
    })
    return output
}

try {
    const lib = unit('numbers', 'index.ets', [])
    const app = unit('app', 'client.ets', [lib])
    ninja.root(join(root, 'build.ninja'))
    ninja.dump()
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
} finally {
    rmSync(root, { force: true, recursive: true })
}
