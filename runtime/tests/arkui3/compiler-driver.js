// The pinned SDK passes files through a Ninja response file. Keep its explicit
// roots separate from the project's includes, which may contain other targets.
'use strict'

const { spawnSync } = require('node:child_process')
const { existsSync, readdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } = require('node:fs')
const { delimiter, dirname, join, resolve } = require('node:path')
const { parseArgs } = require('node:util')

function sources(input) {
    if (!input) throw new Error('Missing SDK compiler input')
    if (!input.startsWith('@')) return input.split(':').map(file => resolve(file))
    const text = readFileSync(input.slice(1), 'utf8')
    const names = text.match(/'[^']*'|"(?:\\.|[^"\\])*"|[^\s:]+/g)
    if (!names) throw new Error('Empty SDK source list')
    return names.map(name => {
        if (name.startsWith('"')) return resolve(JSON.parse(name))
        return resolve(name.startsWith("'") ? name.slice(1, -1) : name)
    })
}

function configurePlugins(config, plugins, args, env) {
    for (const [name, entry] of Object.entries(plugins ?? {})) {
        if (name === 'debug-plugin' && config.debugPluginOptions?.erase === false &&
            entry.endsWith('/@koalaui/arkts/debug/debug-plugin/lib/entry.js')) continue
        if (name !== 'memo' || entry !== '@koalaui/memo-plugin-ng') {
            throw new Error('Unsupported SDK compiler plugin: ' + name)
        }
        args.push('--plugins=memo')
        const options = config.memoPluginOptions ?? {}
        env.ARKUI3_MEMO_CONTEXT = options.skipParsed ? '' : options.contextImport ?? 'arkui.incremental.runtime.state'
        env.ARKUI3_MEMO_TRACK_CONTENT = options.trackContentParam ? '1' : '0'
        env.ARKUI3_MEMO_VERBOSE = options.verbose === false ? '0' : '1'
    }
}

// The SDK replaces common/platform with the chosen implementation at link
// time. Its index and handwritten declarations still belong to the common API.
function platformDirectory(config) {
    const base = config.compilerOptions?.baseUrl
    if (!base || config.exclude?.length !== 1) return
    const dir = join(base, 'platform')
    if (config.exclude[0] === join(dir, '**', '*')) return dir
}

function platformFiles(config) {
    const dir = platformDirectory(config)
    if (!dir) return []
    return readdirSync(dir, { recursive: true })
        .filter(file => file === 'index.ets' || file.endsWith('.d.ets'))
        .sort().map(file => join(dir, file))
}

function configureDependencies(config, inputs, read) {
    const options = config.compilerOptions
    const dependencies = options.dependencies ??= {}
    for (const path of inputs) {
        const unit = JSON.parse(read(join(dirname(path), 'ui2abcconfig.json')))
        if (unit.exclude?.length && !platformDirectory(unit)) continue
        const name = unit.compilerOptions.package
        if (!Object.hasOwn(options.paths, name) || name === options.package) continue
        if (Object.hasOwn(dependencies, name)) throw new Error('Duplicate declaration producer for ' + name)
        dependencies[name] = { path: path + '.etsd' }
    }
}

function compilerCommand(config, configPath, { joint, depfile, declarations }) {
    const sdk = process.env.PANDA_SDK_PATH
    if (!sdk) throw new Error('PANDA_SDK_PATH must point to the local Ark toolchain')
    const binary = join(sdk, 'linux_host_tools/bin/es2panda')
    const args = ['--extension=ets', '--thread=0', '--simultaneous', '--warnings-as-errors=true',
        '--warn-implicit-module-name=false', '--stdlib=' + join(sdk, 'ets/etsstdlib.abc.etsd'), '--arktsconfig=' + configPath]
    if (depfile) args.push('--source-depfile=' + resolve(depfile))
    if (declarations) args.push('--declaration-output=' + resolve(declarations))
    const env = { LD_LIBRARY_PATH: [join(sdk, 'plugins'), join(sdk, 'linux_host_tools/lib')].join(delimiter) }
    configurePlugins(config, joint ? config.plugins_joint : config.plugins, args, env)
    return { binary, args, env }
}

function publishDeclarations(path) {
    const pending = path + '.tmp'
    if (existsSync(path) && readFileSync(path).equals(readFileSync(pending))) {
        unlinkSync(pending)
    } else {
        renameSync(pending, path)
    }
}

function compile(command, extra) {
    const { binary, args, env } = command
    if (process.env.LD_LIBRARY_PATH) env.LD_LIBRARY_PATH += delimiter + process.env.LD_LIBRARY_PATH
    const result = spawnSync(binary, [...args, ...extra], { env: { ...process.env, ...env }, stdio: 'inherit' })
    if (result.error) throw result.error
    if (result.signal) throw new Error('es2panda terminated by ' + result.signal)
    return result.status
}

function main() {
    const { values, positionals } = parseArgs({
        allowPositionals: true,
        options: {
            arktsconfig: { type: 'string' },
            output: { type: 'string' },
            file: { type: 'string' },
            simultaneous: { type: 'boolean' },
            joint: { type: 'boolean' },
            'declaration-output': { type: 'string' },
            dependencies: { type: 'string' },
        },
    })
    if (positionals.length + Number(!!values.file) !== 1) throw new Error('Expected one SDK file list')
    const files = sources(values.file ?? positionals[0])
    const outputs = values.output.split(':')
    if (outputs.length !== (values.simultaneous ? 1 : files.length)) {
        throw new Error('Expected one output per compilation')
    }
    let configPath = resolve(values.arktsconfig)
    const config = JSON.parse(readFileSync(configPath, 'utf8'))
    if (values.dependencies) {
        if (!values.simultaneous) throw new Error('Declaration inputs require a simultaneous compilation')
        const read = path => readFileSync(path, 'utf8')
        configureDependencies(config, JSON.parse(read(values.dependencies)), read)
        configPath = resolve(values.output) + '.config.json'
        writeFileSync(configPath, JSON.stringify(config))
    }
    const platform = values.dependencies ? platformFiles(config) : []
    for (const [i, output] of outputs.entries()) {
        const roots = values.simultaneous ? files : [files[i]]
        const joint = values.joint
        const declarations = values.dependencies ? output + '.etsd.tmp' : values['declaration-output']
        if (platform.length) {
            const api = compilerCommand(config, configPath, { joint, declarations })
            const checked = compile(api, ['--declarations-only', '--', ...roots, ...platform])
            if (checked !== 0) return checked
        }
        const command = compilerCommand(config, configPath, {
            joint, depfile: values.dependencies && output + '.d', declarations: platform.length ? undefined : declarations,
        })
        const status = compile(command, ['--output=' + resolve(output), '--', ...roots])
        if (status !== 0) return status
        if (values.dependencies) publishDeclarations(resolve(output) + '.etsd')
    }
    return 0
}

module.exports = { compilerCommand, configureDependencies, platformFiles }
if (require.main === module) process.exitCode = main()
