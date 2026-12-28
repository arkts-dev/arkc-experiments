'use strict'

const { dirname, join } = require('node:path')

// The SDK's source stamps can complete before compilation. A declaration is a
// second output of the producer, so Ninja waits for it even on a clean build.
module.exports = function register(fallback, escape, ninja, file, options) {
    const { compilerDriver, configPath, sourceFiles, outputAbcPath: abc, dependencyStampPaths } = options
    if (compilerDriver.kind !== 'libarkts' || !options.simultaneous ||
        dependencyStampPaths.some(path => !path.endsWith('.abc.stamp'))) {
        return fallback(ninja, file, options)
    }

    const sdk = process.env.PANDA_SDK_PATH
    const inputs = dependencyStampPaths.map(path => path.slice(0, -'.stamp'.length)).sort()
    const manifest = abc + '.inputs.json'
    ninja.fs.writeFileSync(manifest, JSON.stringify(inputs))
    const tools = ['linux_host_tools/bin/es2panda', 'linux_host_tools/lib/libes2panda-lib.so',
        'linux_host_tools/lib/libes2panda-public.so', 'plugins/libmemo.so', 'ets/etsstdlib.abc']
    const driver = [compilerDriver.command, ...compilerDriver.args].map(escape).join(' ')
    ninja.rule(file, {
        name: 'compile_arkts',
        command: driver + ' --arktsconfig $config --output $abc --dependencies $manifest $extra_args --simultaneous @$rsp_file',
        description: 'Compiling $abc',
        depfile: '$abc.d',
        deps: 'gcc',
        rspfile: '$rsp_file',
        rspfileContent: '$src_files',
    })
    const sources = [...sourceFiles].sort()
    ninja.build(file, {
        outputs: [abc, abc + '.etsd'],
        rule: 'compile_arkts',
        inputs: sources,
        implicit_deps: [configPath, manifest, ...compilerDriver.args, ...tools.map(path => join(sdk, path)),
            ...inputs.map(path => path + '.etsd'),
            ...inputs.map(path => join(dirname(path), 'ui2abcconfig.json'))],
        variables: {
            config: escape(configPath),
            abc: escape(abc),
            manifest: escape(manifest),
            rsp_file: escape(abc + '.rsp'),
            src_files: sources.map(escape).join(' '),
            extra_args: options.extraArgs,
            restat: '1',
        },
        defaultAll: options.defaultAll,
    })
}
