#!/usr/bin/env python3
"""Run the pinned memo plugin across a binary-only ArkTS import."""
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.parse import unquote, urlsplit

HERE = Path(__file__).resolve().parent


def run(cmd, cwd):
    args = list(map(str, cmd))
    print('+ ' + shlex.join(args), flush=True)
    subprocess.run(args, cwd=cwd, check=True)


def memo_paths(package_config):
    packages = json.loads(package_config.read_text())['packages']
    roots = {pkg['name']: Path(unquote(urlsplit(pkg['rootUri']).path)) for pkg in packages}
    runtime = roots['@koalaui/runtime'] / 'src'
    paths = {
        'arkui.incremental.runtime': runtime,
        'arkui.incremental.runtime.annotations': runtime / 'annotations',
        'arkui.incremental.runtime.state': runtime / 'state',
        'arkui.incremental.runtime.internals': runtime / 'internals',
        'arkui.incremental.runtime.memo.node': runtime / 'memo/node',
    }
    for name in ('common', 'compat', 'harness', 'interop'):
        package = f'@koalaui/{name}'
        paths[package] = roots[package] / ('src' if name == 'common' else 'src/arkts')
    return paths


def compile_module(driver, directory, source, options, support, emit_declaration=False):
    directory.mkdir()
    copied = directory / source.name
    shutil.copyfile(source, copied)
    config = directory / 'arktsconfig.json'
    config.write_text(json.dumps({'compilerOptions': options, 'plugins': {'memo': '@koalaui/memo-plugin-ng'}}))
    inputs = directory / 'inputs.rsp'
    inputs.write_text(' '.join(map(str, (copied, *support))))
    output = copied.with_suffix('.abc')
    command = ['node', driver, '--simultaneous', '--arktsconfig', config, '--output', output]
    if emit_declaration:
        command.append('--emit-declaration')
    run([*command, '@' + str(inputs)], directory)
    return output


def main(package_config, ark_build):
    sdk = Path(os.environ['ARKUI3_SDK_ROOT'])
    stdlib = Path(os.environ['PANDA_SDK_PATH']) / 'ets/etsstdlib.abc'
    driver = sdk / 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/libarkts/lib/es2panda.js'
    paths = memo_paths(package_config)
    modules = {}
    packages = ('arkui.incremental.runtime', '@koalaui/common', '@koalaui/compat')
    for package in packages:
        root = paths[package]
        for file in sorted(root.rglob('*')):
            if file.suffix in ('.ets', '.ts'):
                name = '.'.join(file.relative_to(root).with_suffix('').parts)
                modules[f'{package}.{name}'] = file
    source_options = {'baseUrl': '.', 'paths': {key: [str(path)] for key, path in paths.items()}}
    fixture = HERE / 'memo-binary'
    for binary_runtime in (False, True):
        # Exercise the same inferred callback with source and binary declarations of TestNode.create.
        with TemporaryDirectory(prefix='arkui3-memo-binary-') as tmp:
            directory = Path(tmp)
            producer = compile_module(driver, directory / 'producer', fixture / 'producer.ets', source_options,
                                      modules.values() if binary_runtime else (), emit_declaration=True)
            producer.with_suffix('.ets').unlink()
            binary = {'path': str(producer)}
            dependencies = {'memo_callbacks_producer': binary}
            if binary_runtime:
                dependencies.update(dict.fromkeys(modules, binary))
                dependencies.update({key: {**binary, 'mainFile': 'index'} for key in packages})
            options = {'baseUrl': '.', 'dependencies': dependencies}
            # The plugin rewrites imported declarations while plain.ets keeps its original source.
            support = [fixture / 'plain.ets']
            if binary_runtime:
                compile_module(driver, directory / 'lazy', fixture / 'lazy.ets', options, ())
            else:
                options.update(source_options)
                support.extend(modules.values())
            consumer = compile_module(driver, directory / 'consumer', fixture / 'consumer.ets', options, support)
            linked = directory / 'linked.abc'
            run([ark_build / 'bin/ark_link', '--output', linked, '--', producer, consumer], directory)
            run([ark_build / 'bin/ark', f'--boot-panda-files={stdlib}', '--load-runtimes=ets',
                 '--compiler-enable-jit=false', '--compiler-enable-osr=false', linked, 'memo_callbacks_consumer::main'],
                directory)


if __name__ == '__main__':
    main(*(Path(arg).resolve() for arg in sys.argv[1:]))
