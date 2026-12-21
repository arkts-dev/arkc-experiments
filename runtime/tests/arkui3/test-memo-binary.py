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
    }
    for name in ('common', 'compat', 'harness', 'interop'):
        package = f'@koalaui/{name}'
        paths[package] = roots[package] / ('src' if name == 'common' else 'src/arkts')
    return paths


def compile_module(driver, directory, source, paths, support=(), producer=None):
    directory.mkdir()
    copied = directory / source.name
    shutil.copyfile(source, copied)
    options = {'baseUrl': '.', 'paths': {key: [str(path)] for key, path in paths.items()}}
    if producer is not None:
        options['dependencies'] = {'memo-api': {'path': str(producer)}}
    config = directory / 'arktsconfig.json'
    config.write_text(json.dumps({'compilerOptions': options, 'plugins': {'memo': '@koalaui/memo-plugin-ng'}}))
    inputs = directory / 'inputs.rsp'
    inputs.write_text(' '.join(map(str, (copied, *support))))
    output = copied.with_suffix('.abc')
    command = ['node', driver, '--simultaneous', '--arktsconfig', config, '--output', output]
    if producer is None:
        command.append('--emit-declaration')
    run([*command, '@' + str(inputs)], directory)
    return output


def main(package_config, ark_build):
    sdk = Path(os.environ['ARKUI3_SDK_ROOT'])
    stdlib = Path(os.environ['PANDA_SDK_PATH']) / 'ets/etsstdlib.abc'
    driver = sdk / 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/libarkts/lib/es2panda.js'
    paths = memo_paths(package_config)
    roots = [paths[name] for name in ('arkui.incremental.runtime', '@koalaui/common', '@koalaui/compat')]
    support = sorted(file for root in roots for file in root.rglob('*') if file.suffix in ('.ets', '.ts'))
    fixture = HERE / 'memo-binary'
    with TemporaryDirectory(prefix='arkui3-memo-binary-') as tmp:
        directory = Path(tmp)
        producer = compile_module(driver, directory / 'producer', fixture / 'producer.ets', paths)
        # The consumer can resolve the producer only through this ABC dependency.
        producer.with_suffix('.ets').unlink()
        # The plugin rewrites the binary declarations while plain.ets keeps its original source.
        consumer = compile_module(driver, directory / 'consumer', fixture / 'consumer.ets',
                                  paths, [fixture / 'plain.ets', *support], producer)
        linked = directory / 'linked.abc'
        run([ark_build / 'bin/ark_link', '--output', linked, '--', producer, consumer], directory)
        run([ark_build / 'bin/ark', f'--boot-panda-files={stdlib}', '--load-runtimes=ets',
             '--compiler-enable-jit=false', '--compiler-enable-osr=false', linked, 'memo_callbacks_consumer::main'],
            directory)


if __name__ == '__main__':
    main(*(Path(arg).resolve() for arg in sys.argv[1:]))
