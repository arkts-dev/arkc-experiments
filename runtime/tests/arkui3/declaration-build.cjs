'use strict'

const { readFileSync } = require('node:fs')
const { dirname, join } = require('node:path')

function quote(value) {
    return "'" + value.replaceAll("'", "'\\''") + "'"
}

// Leave space for the executable, plugin settings and output paths within
// Linux's per-argument limit for the shell command.
const MAX_SOURCE_BYTES = 96 * 1024

function nativeCommand(driver, config, path, abc) {
    const { binary, args, env } = driver.compilerCommand(config, path, {
        depfile: abc + '.d', declarations: abc + '.etsd.tmp',
    })
    const assignments = Object.entries(env).map(([name, value]) => {
        const inherit = name === 'LD_LIBRARY_PATH' ? '"${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"' : ''
        return name + '=' + quote(value) + inherit
    })
    const command = [binary, ...args, '--output=' + abc].map(quote)
    return [...assignments, ...command].join(' ')
}

function declarationProducers(abc, stamps, { package: name, paths }) {
    const producers = stamps.map(path => path.slice(0, -'.stamp'.length))
    // The SDK lists other packages, but omits the common unit of this target.
    // Its platform implementation imports types from that unit.
    const suffix = '/platform'
    if (name?.endsWith(suffix) && Object.hasOwn(paths ?? {}, name.slice(0, -suffix.length))) {
        const common = join(dirname(abc), '..', 'common', 'common.abc')
        if (!producers.includes(common)) producers.push(common)
    }
    return producers.sort()
}

// The SDK buffers every target config before registering any compilation.
// Resolve the declaration producers here so a source edit only starts es2panda.
function compilation(ninja, escape, options, sources) {
    const { compilerDriver, configPath, outputAbcPath: abc, dependencyStampPaths } = options
    const read = path => ninja.fs.content(path)
    const text = read(configPath)
    const config = JSON.parse(text || readFileSync(configPath, 'utf8'))
    const producers = declarationProducers(abc, dependencyStampPaths, config.compilerOptions)
    const configs = producers.map(path => join(dirname(path), 'ui2abcconfig.json'))
    const inputs = [...configs, ...producers.map(path => path + '.etsd')]
    if (!options.extraArgs && text && !config.exclude?.length && configs.every(read) &&
        Buffer.byteLength(sources.map(quote).join(' ')) < MAX_SOURCE_BYTES) {
        const driver = require(compilerDriver.args[0])
        driver.configureDependencies(config, producers, read)
        const path = abc + '.config.json'
        ninja.fs.writeFileSync(path, JSON.stringify(config))
        const decl = quote(abc + '.etsd')
        return {
            inputs: [path, ...inputs],
            rule: {
                command: '$compiler -- $in && if cmp -s $decl $decl.tmp; ' +
                    'then unlink $decl.tmp; else mv -f $decl.tmp $decl; fi',
            },
            variables: { compiler: escape(nativeCommand(driver, config, path, abc)), decl: escape(decl) },
        }
    }

    const manifest = abc + '.inputs.json'
    ninja.fs.writeFileSync(manifest, JSON.stringify(producers))
    const headers = config.exclude?.length ? require(compilerDriver.args[0]).platformFiles(config) : []
    const driver = [compilerDriver.command, ...compilerDriver.args].map(path => escape(quote(path))).join(' ')
    return {
        inputs: [manifest, ...headers, ...inputs],
        rule: {
            command: driver + ' --arktsconfig $config --output $output --dependencies $manifest ' +
                '$extra_args --simultaneous @$response',
            rspfile: '$abc.rsp',
            rspfileContent: '$src_files',
        },
        variables: {
            config: escape(quote(configPath)),
            output: escape(quote(abc)),
            manifest: escape(quote(manifest)),
            response: escape(quote(abc + '.rsp')),
            src_files: sources.map(source => escape(JSON.stringify(source))).join(' '),
            extra_args: options.extraArgs,
        },
    }
}

// A declaration is a second output of its producer. Source stamps alone
// can complete before compilation on a clean build.
module.exports = function register(fallback, escape, ninja, file, options) {
    const { compilerDriver, configPath, sourceFiles, outputAbcPath: abc, dependencyStampPaths } = options
    if (compilerDriver.kind !== 'libarkts' || !options.simultaneous ||
        dependencyStampPaths.some(path => !path.endsWith('.abc.stamp'))) {
        return fallback(ninja, file, options)
    }

    const sdk = process.env.PANDA_SDK_PATH
    const sources = [...sourceFiles].sort()
    if (!sources.length) throw new Error('Empty SDK source list for ' + abc)
    const job = compilation(ninja, escape, options, sources)
    const tools = ['linux_host_tools/bin/es2panda', 'linux_host_tools/lib/libes2panda-lib.so',
        'linux_host_tools/lib/libes2panda-public.so', 'plugins/libmemo.so', 'ets/etsstdlib.abc.etsd']
    ninja.rule(file, {
        name: 'compile_arkts',
        description: 'Compiling $abc',
        depfile: '$abc.d',
        deps: 'gcc',
        ...job.rule,
    })
    ninja.build(file, {
        outputs: [abc, abc + '.etsd'],
        rule: 'compile_arkts',
        inputs: sources,
        implicit_deps: [configPath, ...job.inputs, ...compilerDriver.args, ...tools.map(path => join(sdk, path))],
        variables: { abc: escape(abc), restat: '1', ...job.variables },
        defaultAll: options.defaultAll,
    })
}
