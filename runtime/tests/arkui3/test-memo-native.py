#!/usr/bin/env python3
"""Exercise the native memo hooks against FastVerify without the SDK or Node."""
import json
import os
from pathlib import Path
import re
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

        def compile_module(name, sources, dependencies=None, *flags, errors=None, contains='', context=None):
            options_env = env if context is None else dict(env, ARKUI3_MEMO_CONTEXT=context)
            options = {'baseUrl': tmp, 'dependencies': dependencies or {}}
            project = {'extends': str(build / 'bin/arktsconfig.json'), 'compilerOptions': options,
                       'files': [str(path) for path in sources]}
            config = root / f'{name}.json'
            config.write_text(json.dumps(project))
            abc = root / f'{name}.abc'
            command = [*compiler, f'--arktsconfig={config}', f'--output={abc}', *flags]
            if errors:
                result = subprocess.run(command, cwd=root, env=options_env, text=True, capture_output=True)
                diagnostics = result.stdout + result.stderr
                if (result.returncode <= 0 or contains not in diagnostics
                        or any(diagnostics.count(code) != count for code, count in errors.items())):
                    raise AssertionError(f'Expected {errors} in {name}\n{diagnostics}')
            else:
                subprocess.run(command, cwd=root, env=options_env, check=True)
            return abc

        sources = [FIXTURES / f'{name}.ets' for name in (
            'annotations', 'builder', 'sdk-annotation', 'state', 'runtime', 'callback', 'internals', 'node',
            'testing', 'dispatch')]
        sources.extend(HERE / 'memo-binary' / f'{name}.ets' for name in (
            'cached-provider', 'cached-declaration', 'entries', 'owned-declaration',
            'producer', 'omitted-provider', 'callable-provider', 'computed-provider', 'computed-declaration',
            'method-reference-provider', 'method-reference', 'stored-reference', 'inferred-entry', 'inferred',
            'mutable-capture', 'default-capture-mutation', 'callback-assignment', 'internals'))
        provider = compile_module('provider', sources, None, '--declaration-output=provider.etsd')
        for name in ('mutable_capture', 'default_capture_mutation', 'callback_assignment', 'internals'):
            subprocess.run([*runtime, provider, f'memo_{name}::main'], cwd=root, env=env, check=True)

        for level in (0, 1):
            debug = compile_module(f'debug{level}', sources, None, '--debug-info', f'--opt-level={level}')
            listing = debug.with_suffix('.pa')
            subprocess.run([build / 'bin/ark_disasm', '--verbose', debug, listing], cwd=root, env=env, check=True)
            body = listing.read_text().split(' memo_mutable_capture.count(', 1)[1].split('\n}', 1)[0]
            params = re.findall(r'\(a(\d+)\)\s+(\S+)\s+(\S+)', body)
            assert params == [
                ('0', '%%implicit0', 'Larkui/incremental/runtime/state/StateContext;'),
                ('1', '%%implicit1', 'I'),
                ('2', 'initial', 'I'),
            ], params
            subprocess.run([*runtime, debug, 'memo_mutable_capture::main'], cwd=root, env=env, check=True)

        modules = (line.split()[1] for path in sources for line in path.read_text().splitlines()
                   if line.startswith('module '))
        dependencies = {module: {'path': str(root / 'provider.etsd')} for module in modules}
        # The plugin loads its provider without installing source bindings.
        hidden = root / 'hidden.ets'
        hidden.write_text('module hidden\nfunction f(x: __memo_id_type, y: __memo_context_type) {}\n')
        compile_module('hidden', [hidden], dependencies, errors={'ESE0371': 2})

        # A configured locator can select a differently named module and its re-exports.
        facade = root / 'context.ets'
        facade.write_text('module custom.provider\n'
                          'export { StateContext as __memo_context_type, __memo_id_type } '
                          'from arkui.incremental.runtime.state\n')
        caller = root / 'caller.ets'
        caller.write_text('module arkui.incremental.runtimeClient\n'
                          'import { memo } from arkui.incremental.runtime.annotations\n'
                          '@memo export function read(): int { return 42 }\n')
        compile_module('custom', [caller, facade], dependencies, context='./context')
        # A namespace also lowers to a class, but cannot supply a context type.
        facade.write_text('module custom.provider\n'
                          'export namespace __memo_context_type { export class State {} }\n'
                          'export type __memo_id_type = int\n')
        compile_module('namespace', [caller, facade], dependencies, context='./context',
                       errors={'EP0003': 1}, contains='Memo functions require')
        facade.write_text('module custom.provider\n'
                          'import { StateContext } from arkui.incremental.runtime.state\n'
                          'type __memo_context_type = StateContext\ntype __memo_id_type = int\n')
        compile_module('private', [caller, facade], dependencies, context='./context',
                       errors={'EP0003': 1}, contains='Memo functions require')

        clients = [FIXTURES / 'app.ets', FIXTURES / 'shadow.ets']
        clients.extend(HERE / 'memo-binary' / f'{name}.ets' for name in (
            'callable-client', 'contextual-callback', 'entry-client', 'plain', 'consumer', 'mixed', 'repeat',
            'inferred-reexport', 'inherited-reference', 'lazy'))
        # Run the same callers against the checked sources and the compiled interface.
        source = compile_module('source', sources + clients)
        client = compile_module('client', clients, dependencies)
        linked = root / 'linked.abc'
        subprocess.run([build / 'bin/ark_link', '--output', linked, '--', provider, client],
                       cwd=root, env=env, check=True)
        for files in ([source], [f'--panda-files={provider}', client], [linked]):
            for module in ('app', 'memo_callable_client', 'memo_contextual_callback', 'memo_entry_client',
                           'memo_callbacks_consumer', 'memo_mixed', 'memo_repeat', 'arkui.shadow'):
                subprocess.run([*runtime, *files, f'{module}::main'], cwd=root, env=env, check=True)
        compile_module('negative', [FIXTURES / 'negative.ets'], dependencies,
                       errors={'ESE0046': 3, 'ESE0068': 1, 'ESE0091': 1, 'ESE0131': 1, 'ESE0136': 1, 'ESE0244': 1},
                       contains='@memo')
        compile_module('invalid-entries', [FIXTURES / 'invalid-entries.ets'], dependencies,
                       errors={'EP0003': 3,
                               "A memo entry requires a parameter '__memo_context' of type '__memo_context_type' "
                               "or a subtype.": 1,
                               "A memo entry requires a parameter '__memo_id' of type 'int'.": 1,
                               "A memo entry cannot also take implicit arguments.": 1})
        compile_module('overload', [FIXTURES / 'overload.ets'], dependencies, errors={'EP0001': 1})
        compile_module('override', [FIXTURES / 'override.ets'], dependencies, errors={'ESE293850': 1})

        # Both the method and argument kinds must survive without an executable.
        header = compile_module('header', [FIXTURES / 'metadata.ets'], dependencies, '--declaration-output=header.etsd')
        dependencies['memo_metadata'] = {'path': str(root / 'header.etsd')}
        hidden = header.rename(root / 'unavailable')
        client = compile_module('reader', [FIXTURES / 'metadata-client.ets'], dependencies)
        hidden.rename(header)
        subprocess.run([*runtime, f'--panda-files={provider}:{header}', client, 'memo_metadata_client::main'],
                       cwd=root, env=env, check=True)


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve())
