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


def compile_module(driver, directory, source, options, support, emit_declaration=False, *, expect_typed=False):
    directory.mkdir()
    copied = directory / source.name
    shutil.copyfile(source, copied)
    config = directory / 'arktsconfig.json'
    plugins = {'memo': '@koalaui/memo-plugin-ng'}
    config.write_text(json.dumps({'compilerOptions': options, 'plugins': plugins, 'memoPluginOptions': {'verbose': True}}))
    inputs = directory / 'inputs.rsp'
    inputs.write_text(' '.join(map(str, (copied, *support))))
    output = copied.with_suffix('.abc')
    command = ['node', driver, '--simultaneous', '--arktsconfig', config, '--output', output]
    if emit_declaration:
        command.append('--emit-declaration')
    command.append('@' + str(inputs))
    if expect_typed:
        result = subprocess.run(command, cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode or 'Emitted typed memo calls' not in result.stdout:
            raise RuntimeError(f'Typed memo call transformation failed\n{result.stdout}')
    else:
        run(command, directory)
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
    inferred = fixture / 'inferred.ets'
    for binary_runtime in (False, True):
        # Exercise the same inferred callback with source and binary declarations of TestNode.create.
        with TemporaryDirectory(prefix='arkui3-memo-binary-') as tmp:
            directory = Path(tmp)
            producer_support = [inferred]
            if binary_runtime:
                producer_support.append(fixture / 'method-reference-provider.ets')
                producer_support.extend(modules.values())
            producer = compile_module(driver, directory / 'producer', fixture / 'producer.ets', source_options,
                                      producer_support, emit_declaration=True)
            producer.with_suffix('.ets').unlink()
            binary = {'path': str(producer)}
            dependencies = {'memo_callbacks_producer': binary}
            # Link the same implementation for both sources of the re-exported declaration.
            client_paths = {'memo_inferred_reexport': [str(fixture / 'inferred-reexport.ets')]}
            support = [fixture / 'plain.ets']
            if binary_runtime:
                dependencies['memo_inferred_producer'] = binary
                dependencies.update(dict.fromkeys(modules, binary))
                dependencies.update({key: {**binary, 'mainFile': 'index'} for key in packages})
            else:
                client_paths.update(source_options['paths'])
                client_paths['memo_inferred_producer'] = [str(inferred)]
                support.extend(modules.values())
            options = {'baseUrl': '.', 'dependencies': dependencies, 'paths': client_paths}
            if binary_runtime:
                compile_module(driver, directory / 'lazy', fixture / 'lazy.ets', options, ())
                entries = compile_module(driver, directory / 'entries', fixture / 'entries.ets', options, (),
                                         emit_declaration=True, expect_typed=True)
                entries.with_suffix('.ets').unlink()
                callbacks = compile_module(driver, directory / 'callbacks', fixture / 'inferred-entry.ets', options, (),
                                           emit_declaration=True, expect_typed=True)
                callbacks.with_suffix('.ets').unlink()
                # This client has no memo rewrite of its own. Its reference and
                # callback slot still depend on the imported source signatures.
                reference_paths = {**client_paths, 'memo_method_reference_provider':
                                   [str(fixture / 'method-reference-provider.ets')]}
                reference = compile_module(driver, directory / 'method-reference', fixture / 'method-reference.ets',
                                           {**options, 'paths': reference_paths}, (), emit_declaration=True)
                reference.with_suffix('.ets').unlink()
                harness_dependencies = {
                    **dependencies,
                    'memo_entries': {'path': str(entries)},
                    'memo_inferred_entry': {'path': str(callbacks)},
                    'memo_method_reference': {'path': str(reference)},
                    'memo_method_reference_provider': binary,
                }
                client = {**options, 'dependencies': harness_dependencies}
                harness = compile_module(driver, directory / 'entry-client', fixture / 'entry-client.ets', client, ())
                run_modules(ark_build, stdlib, directory, 'memo_entry_client', producer, entries, callbacks, reference, harness)
                mixed = compile_module(driver, directory / 'mixed', fixture / 'mixed.ets', options,
                                       [fixture / 'entries.ets', fixture / 'inferred-entry.ets'])
                run_modules(ark_build, stdlib, directory, 'memo_mixed', producer, mixed)
            consumer = compile_module(driver, directory / 'consumer', fixture / 'consumer.ets', options, support)
            run_modules(ark_build, stdlib, directory, 'memo_callbacks_consumer', producer, consumer)


def run_modules(ark_build, stdlib, directory, module, *inputs):
    linked = directory / (module + '.abc')
    run([ark_build / 'bin/ark_link', '--output', linked, '--', *inputs], directory)
    run([ark_build / 'bin/ark', f'--boot-panda-files={stdlib}', '--load-runtimes=ets',
         '--compiler-enable-jit=false', '--compiler-enable-osr=false', linked, f'{module}::main'], directory)


if __name__ == '__main__':
    main(*(Path(arg).resolve() for arg in sys.argv[1:]))
