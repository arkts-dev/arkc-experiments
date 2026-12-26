#!/usr/bin/env python3
"""Exercise the native memo hooks against FastVerify without the SDK or Node."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / 'memo-native'


def main(build):
    build_plugin = runpy.run_path(str(HERE / 'build-arkui3-sdk.py'))['build_plugin']
    with tempfile.TemporaryDirectory(prefix='memo-native-') as tmp:
        root = Path(tmp)
        build_plugin(build, root / 'libmemo.so')
        env = os.environ.copy()
        env['LD_LIBRARY_PATH'] = os.pathsep.join((tmp, str(build / 'lib'), env.get('LD_LIBRARY_PATH', '')))
        compiler = [build / 'bin/es2panda', '--extension=ets', '--plugins=memo', '--thread=0',
                    '--warnings-as-errors=true', '--simultaneous']
        runtime = [build / 'bin/ark', f'--boot-panda-files={build}/plugins/ets/etsstdlib.abc',
                   '--load-runtimes=ets', '--compiler-enable-jit=false', '--compiler-enable-osr=false']

        def compile_module(name, sources, dependencies=None, *flags):
            options = {'baseUrl': tmp, 'dependencies': dependencies or {}}
            project = {'extends': str(build / 'bin/arktsconfig.json'), 'compilerOptions': options,
                       'files': [str(path) for path in sources]}
            config = root / f'{name}.json'
            config.write_text(json.dumps(project))
            abc = root / f'{name}.abc'
            command = [*compiler, f'--arktsconfig={config}', f'--output={abc}', *flags]
            if name == 'negative':
                result = subprocess.run(command, cwd=root, env=env, text=True, capture_output=True)
                diagnostics = result.stdout + result.stderr
                if (result.returncode <= 0 or diagnostics.count('ESE0046') != 2 or '@memo' not in diagnostics
                        or 'ESE0131' not in diagnostics or 'ESE0136' not in diagnostics):
                    raise AssertionError(diagnostics)
            else:
                subprocess.run(command, cwd=root, env=env, check=True)
            return abc

        sources = [FIXTURES / f'{name}.ets' for name in (
            'annotations', 'state', 'runtime', 'callback', 'internals', 'node', 'testing')]
        sources.extend(HERE / 'memo-binary' / f'{name}.ets' for name in (
            'cached-provider', 'cached-declaration', 'entries', 'owned-declaration',
            'producer', 'omitted-provider', 'callable-provider', 'computed-provider', 'computed-declaration',
            'method-reference-provider', 'method-reference', 'stored-reference', 'inferred-entry', 'inferred',
            'mutable-capture', 'default-capture-mutation', 'callback-assignment', 'internals'))
        provider = compile_module('provider', sources, None, '--emit-declaration')
        for name in ('mutable_capture', 'default_capture_mutation', 'callback_assignment', 'internals'):
            subprocess.run([*runtime, provider, f'memo_{name}::main'], cwd=root, env=env, check=True)

        modules = (line.split()[1] for path in sources for line in path.read_text().splitlines()
                   if line.startswith('module '))
        dependencies = {module: {'path': str(provider)} for module in modules}
        clients = [FIXTURES / 'app.ets']
        clients.extend(HERE / 'memo-binary' / f'{name}.ets' for name in (
            'callable-client', 'contextual-callback', 'entry-client', 'plain', 'consumer', 'mixed', 'repeat',
            'inferred-reexport', 'inherited-reference', 'lazy'))
        # Run the same callers against the checked sources and the embedded declarations.
        source = compile_module('source', sources + clients)
        client = compile_module('client', clients, dependencies)
        for files in ([source], [f'--panda-files={provider}', client]):
            for module in ('app', 'memo_callable_client', 'memo_contextual_callback', 'memo_entry_client',
                           'memo_callbacks_consumer', 'memo_mixed', 'memo_repeat'):
                subprocess.run([*runtime, *files, f'{module}::main'], cwd=root, env=env, check=True)
        compile_module('negative', [FIXTURES / 'negative.ets'], dependencies)

        # The metadata-only provider must retain both the method and argument kinds.
        header = compile_module('header', [FIXTURES / 'metadata.ets'], dependencies, '--emit-metadata')
        dependencies['memo_metadata'] = {'path': str(header)}
        client = compile_module('reader', [FIXTURES / 'metadata-client.ets'], dependencies, '--read-metadata')
        subprocess.run([*runtime, f'--panda-files={provider}:{header}', client, 'memo_metadata_client::main'],
                       cwd=root, env=env, check=True)


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve())
