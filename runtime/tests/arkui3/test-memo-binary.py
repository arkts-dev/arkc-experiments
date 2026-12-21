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


def compile_module(driver, directory, source, options, support, emit_declaration=False, *,
                   expect_no_recheck=None, simultaneous=True):
    directory.mkdir()
    copied = directory / source.name
    shutil.copyfile(source, copied)
    config = directory / 'arktsconfig.json'
    plugins = {'memo': '@koalaui/memo-plugin-ng'}
    config.write_text(json.dumps({'compilerOptions': options, 'plugins': plugins, 'memoPluginOptions': {'verbose': True}}))
    inputs = directory / 'inputs.rsp'
    inputs.write_text(' '.join(map(str, (copied, *support))))
    output = copied.with_suffix('.abc')
    mode = ['--simultaneous'] if simultaneous else []
    command = ['node', driver, *mode, '--arktsconfig', config, '--output', output]
    if emit_declaration:
        command.append('--emit-declaration')
    command.append('@' + str(inputs))
    if expect_no_recheck is None:
        run(command, directory)
    else:
        result = subprocess.run(command, cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        skipped = 'Completed memo processing without recheck' in result.stdout
        if result.returncode or 'Memo plugin analysis info:' not in result.stdout or skipped != expect_no_recheck:
            expected = 'no recheck' if expect_no_recheck else 'full memo transformation'
            raise RuntimeError(f'{directory.name}: expected {expected}\n{result.stdout}')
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
                producer_support.append(fixture / 'cached-provider.ets')
                producer_support.append(fixture / 'computed-provider.ets')
                producer_support.append(fixture / 'omitted-provider.ets')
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
                dependencies['memo_cached_provider'] = binary
                dependencies['memo_computed_provider'] = binary
                dependencies['memo_omitted_provider'] = binary
                dependencies.update(dict.fromkeys(modules, binary))
                dependencies.update({key: {**binary, 'mainFile': 'index'} for key in packages})
            else:
                client_paths.update(source_options['paths'])
                client_paths['memo_inferred_producer'] = [str(inferred)]
                support.extend(modules.values())
            options = {'baseUrl': '.', 'dependencies': dependencies, 'paths': client_paths}
            if binary_runtime:
                compile_module(driver, directory / 'lazy', fixture / 'lazy.ets', options, ())
                # Neither use has an explicit memo argument. Only the second
                # calls a provider whose omitted parameter changes its entry.
                compile_module(driver, directory / 'plain', fixture / 'plain.ets', options, (), expect_no_recheck=True)
                omitted = compile_module(driver, directory / 'omitted', fixture / 'mixed.ets', options,
                                         (fixture / 'internals.ets',), expect_no_recheck=False)
                run_modules(ark_build, stdlib, directory / 'omitted', 'memo_mixed', producer, omitted)
                run_modules(ark_build, stdlib, directory / 'omitted', 'memo_internals', producer, omitted)
                cached_source = {**options,
                                 'paths': {**client_paths, 'memo_cached_provider':
                                           [str(fixture / 'cached-provider.ets')],
                                           'memo_omitted_provider': [str(fixture / 'omitted-provider.ets')]},
                                 'dependencies': {key: value for key, value in dependencies.items()
                                                  if key not in ('memo_cached_provider', 'memo_omitted_provider')}}
                compile_module(driver, directory / 'cached-source', fixture / 'cached-declaration.ets',
                               cached_source, (fixture / 'owned-declaration.ets',), expect_no_recheck=True)
                internals = compile_module(driver, directory / 'internals', fixture / 'internals.ets', options, (),
                                           expect_no_recheck=True)
                run_modules(ark_build, stdlib, directory / 'internals', 'memo_internals', producer, internals)
                # The key callback and the memo callback occupy distinct cache
                # slots and have different physical invocation signatures.
                repeated = compile_module(driver, directory / 'repeat', fixture / 'repeat.ets', options, (),
                                          expect_no_recheck=True)
                run_modules(ark_build, stdlib, directory / 'repeat', 'memo_repeat', producer, repeated)
                # An earlier closure captures a tracked parameter. Two later
                # closures must share one mutable local, even on a declined plan.
                captures = compile_module(driver, directory / 'capture', fixture / 'mutable-capture.ets', options, ())
                run_modules(ark_build, stdlib, directory / 'capture', 'memo_mutable_capture', producer, captures)
                # Callback frames and named declarations share one checked plan.
                owned = compile_module(driver, directory / 'owned', fixture / 'owned-declaration.ets', options,
                                       (fixture / 'inferred-entry.ets', fixture / 'cached-declaration.ets',
                                        fixture / 'computed-declaration.ets', fixture / 'callable-provider.ets'),
                                       emit_declaration=True, expect_no_recheck=True)
                owned.with_suffix('.ets').unlink()
                # Import the memo function through the published declaration only.
                # The same client must call the same entry whether it sees
                # the checked source or only the provider's binary declaration.
                callable_source = {**options, 'paths': {
                    **client_paths, 'memo_callable_provider': [str(fixture / 'callable-provider.ets')],
                }}
                callable_binary = {**options, 'dependencies': {
                    **dependencies, 'memo_callable_provider': {'path': str(owned)},
                }}
                for name, config in (('source', callable_source), ('binary', callable_binary)):
                    work = directory / ('callable-' + name)
                    client = compile_module(driver, work, fixture / 'callable-client.ets', config, (),
                                            expect_no_recheck=True)
                    run_modules(ark_build, stdlib, work, 'memo_callable_client', producer, owned, client)
                rewritten = compile_module(driver, directory / 'callable-write',
                                           fixture / 'callback-assignment.ets', options, ())
                run_modules(ark_build, stdlib, directory / 'callable-write', 'memo_callback_assignment',
                            producer, rewritten)
                mutable = compile_module(driver, directory / 'default-capture-mutation',
                                         fixture / 'default-capture-mutation.ets', options, ())
                run_modules(ark_build, stdlib, directory / 'default-capture-mutation', 'memo_default_capture_mutation',
                            producer, mutable)
                with_owned = {**options, 'dependencies': {
                    **dependencies, 'memo_owned_declaration': {'path': str(owned)},
                }}
                entries = compile_module(driver, directory / 'entries', fixture / 'entries.ets', with_owned, (),
                                         emit_declaration=True, expect_no_recheck=True)
                entries.with_suffix('.ets').unlink()
                # This client has no memo rewrite of its own. Its reference and
                # callback slot still depend on the imported source signatures.
                reference_paths = {**client_paths, 'memo_method_reference_provider':
                                   [str(fixture / 'method-reference-provider.ets')]}
                reference_options = {**options, 'paths': reference_paths}
                # The selected overload takes a two-parameter callback, even
                # though the contextual lambda spells only the first parameter.
                projected = {**options, 'dependencies': {**dependencies, 'memo_method_reference_provider': binary}}
                for name, config in (('source', reference_options), ('binary', projected)):
                    work = directory / ('contextual-' + name)
                    callback = compile_module(driver, work, fixture / 'contextual-callback.ets', config, (),
                                              expect_no_recheck=True)
                    run_modules(ark_build, stdlib, work, 'memo_contextual_callback', producer, callback)
                # Per-file mode can reuse the same plugin for a later group.
                # A dependency body must still consume its positional IDs.
                compile_module(driver, directory / 'per-file', fixture / 'contextual-callback.ets',
                               reference_options, (), expect_no_recheck=False, simultaneous=False)
                reference_source = fixture / 'method-reference.ets'
                reference = compile_module(driver, directory / 'method-reference', reference_source,
                                           reference_options, (), emit_declaration=True, expect_no_recheck=True)
                reference.with_suffix('.ets').unlink()
                # The same eligible calls must fall back when a companion module needs a different adaptation.
                compile_module(driver, directory / 'stored-reference', reference_source, reference_options,
                               (fixture / 'stored-reference.ets',), expect_no_recheck=False)
                inherited_options = {
                    **reference_options,
                    'dependencies': {key: value for key, value in dependencies.items()
                                     if key != 'memo_inferred_producer'},
                    'paths': {**reference_paths, 'memo_inferred_producer': [str(inferred)]},
                }
                compile_module(driver, directory / 'inherited-reference', reference_source, inherited_options,
                               (fixture / 'inherited-reference.ets',), expect_no_recheck=False)
                harness_dependencies = {
                    **dependencies,
                    'memo_entries': {'path': str(entries)},
                    'memo_inferred_entry': {'path': str(owned)},
                    'memo_owned_declaration': {'path': str(owned)},
                    'memo_method_reference': {'path': str(reference)},
                    'memo_method_reference_provider': binary,
                    'memo_cached_declaration': {'path': str(owned)},
                    'memo_computed_declaration': {'path': str(owned)},
                }
                client = {**options, 'dependencies': harness_dependencies}
                harness = compile_module(driver, directory / 'entry-client', fixture / 'entry-client.ets', client, ())
                run_modules(ark_build, stdlib, directory, 'memo_entry_client',
                            producer, entries, owned, reference, harness)
                mixed = compile_module(driver, directory / 'mixed', fixture / 'mixed.ets', options,
                                       [fixture / 'entries.ets', fixture / 'inferred-entry.ets',
                                        fixture / 'owned-declaration.ets'], expect_no_recheck=False)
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
