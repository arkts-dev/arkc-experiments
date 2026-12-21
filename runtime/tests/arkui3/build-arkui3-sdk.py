#!/usr/bin/env python3
"""Assemble the pinned development SDK around existing Ark artifacts; never rebuild Ark."""
import argparse, hashlib, json, os, pathlib, re, shlex, shutil, stat, subprocess, tempfile, zipfile
ROOT = pathlib.Path(__file__).resolve().parents[3]
BASE = ROOT / 'build'
VERSION = '0.4.13'
SHA256 = 'cc90f675841ba2835aa51e9d8e2edd5020f64fd91343c5b4d3cda80d6fdb87f9'
BOOT = BASE / ('arkui3-sdk-' + VERSION)
SDK = BASE / 'arkui3-sdk-local'
REPO = pathlib.Path(__file__).resolve().parent / 'source'

def digest(file):
    h=hashlib.sha256()
    with open(file,'rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''): h.update(chunk)
    return h.hexdigest()

def link(src,dest):
    dest.parent.mkdir(parents=True,exist_ok=True)
    if dest.is_symlink():
        if dest.resolve()==src.resolve(): return
        # Only replace our previous SDK links.
        if not str(dest.resolve()).startswith(str(BASE)+'/'): raise RuntimeError('Foreign symlink: '+str(dest))
        dest.unlink()
    elif dest.exists(): raise RuntimeError('Refusing to replace '+str(dest))
    dest.symlink_to(src)

def adapt_static_frontend(sdk):
    """Adapt the pinned SDK to the static frontend AST interfaces."""
    redirects = {
        'TSEnumDeclaration2': 'TSEnumDeclaration',
        'TSEnumDeclaration3': 'TSEnumDeclaration1',
        'TSInterfaceDeclaration1': 'TSInterfaceDeclaration',
        'ScriptFunction1': 'ScriptFunction',
        'ClassDefinition3': 'ClassDefinition',
        'ClassDefinition4': 'ClassDefinition1',
        'ClassDefinition5': 'ClassDefinition2',
        'ETSModule1': 'ETSModule',
    }
    lines = ['    // arkc: static frontend SDK adapter']
    for old, new in redirects.items():
        for action in ['Create', 'Update']:
            drop = 'args.splice(' + ('6' if action == 'Update' else '5') + ', 1)' if old == 'ETSModule1' else 'args.pop()'
            lines.append(f'    instance._{action}{old} = (...args) => {{ {drop}; return instance._{action}{new}(...args); }};')
    # The archive exposes these getters to SDK helpers. No language state remains
    # in the compiler; 3 is the archive's fixed numeric tag for static ArkTS.
    for node in ['TSEnumDeclaration', 'TSInterfaceDeclaration', 'ScriptFunction',
                 'ClassDefinition', 'ETSModule', 'ETSImportDeclaration']:
        lines.append(f'    instance._{node}LanguageConst = () => 3;')
    adapter = '\n'.join(lines) + '\n'
    # The SDK forwards this field when cloning a template. The constructor
    # takes its text and substitutions from the parsed elements.
    template_adapter = "    instance._TemplateLiteralGetMultilineStringConst = () => '';\n"
    patched = []
    for path in sorted(sdk.rglob('libarkts.js')):
        text = path.read_text()
        marker = 'function initGeneratedEs2panda() {'
        if marker not in text:
            continue
        begin = text.index(marker)
        end = text.index('\n}', begin)
        original = text[begin:end]
        body = original
        if lines[0] not in body:
            anchor = "    interop.loadNativeModuleLibrary('NativeModule', instance);\n"
            if body.count(anchor) != 1:
                raise RuntimeError('Unexpected pinned SDK binding initialization: ' + str(path))
            body = body.replace(anchor, anchor + adapter)
        if template_adapter not in body:
            body = body.replace(lines[0] + '\n', lines[0] + '\n' + template_adapter, 1)
        # The native helper sets parents using a cached context populated only
        # by a previous whole-tree traversal. Use the live context for each edit.
        old = 'global$1.es2panda._AstNodeSetChildrenParentPtr(global$1.context, this.peer);'
        new = 'for (const child of this.getChildren()) child.parent = this;'
        updated = (text[:begin] + body + text[end:]).replace(old, new)
        if updated.count(new) != 2:
            raise RuntimeError('Unexpected pinned SDK parent setters: ' + str(path))
        if updated != text:
            path.write_text(updated)
        patched.append(str(path.relative_to(sdk)))
    if not patched:
        raise RuntimeError('Pinned SDK libarkts bindings not found')
    return patched

def adapt_compiler_api(sdk, build):
    """Install SDK type formatting and the checked memo call adapter."""
    source = pathlib.Path(__file__).with_name('compiler-adapter.cpp')
    output = BASE / 'arkui3-compiler-adapter.node'
    commands = json.loads((build / 'compile_commands.json').read_text())
    command = next(c for c in commands if c['file'].endswith('/checker/typeErasure.cpp'))
    args = shlex.split(command['command'])
    flags = []
    it = iter(args[1:])
    for arg in it:
        if arg == '-isystem':
            flags.extend([arg, next(it)])
        elif arg.startswith(('-I', '-D')):
            flags.append(arg)
    subprocess.run([args[0], *flags, '-I/usr/include/node', '-std=c++17', '-fPIC', '-shared', '-O2',
                    str(source), '-L' + str(build / 'lib'), '-les2panda-lib',
                    '-Wl,-rpath,' + str(build / 'lib'), '-o', str(output)], check=True)
    begin_marker = '    // arkc: dedicated type query adapter'
    end_marker = '    // arkc: end dedicated type query adapter'
    # The SDK opens its public library lazily. Loading the core via this addon
    # first splits legacy inline annotation state between the two DSOs. Defer the
    # addon until a live Type is requested, after the SDK has initialized them.
    # Resolve all compiler symbols when loading the adapter. A stale build
    # should fail at import, before it processes any checked declarations.
    lines = [begin_marker, '    let compilerAdapter;',
             '    function getCompilerAdapter() {',
             '        if (!compilerAdapter) {',
             '            const addon = {exports: {}};',
             f"            process.dlopen(addon, {json.dumps(str(output))}, require('node:os').constants.dlopen.RTLD_NOW);",
             '            compilerAdapter = addon.exports;',
             '        }',
             '        return compilerAdapter;',
             '    }']
    for method, mode in [('ToString', 0), ('ToStringPrecise', 1), ('ToStringAsSrc', 0),
                         ('ToAssemblerType', 3), ('ToAssemblerTypeWithRank', 2)]:
        lines.append(f'    instance._Type{method}Const = (_context, type) => getCompilerAdapter().render(type, {mode});')
    lines += ['    instance._TypeRankConst = (_context, type) => getCompilerAdapter().rank(type);',
              '    instance._ApplyMemoPlan = (context, calls, imports) => getCompilerAdapter().applyMemoPlan(context, calls, imports);',
              end_marker]
    adapter = '\n'.join(lines) + '\n'
    patched = []
    for path in sorted(sdk.rglob('libarkts.js')):
        text = path.read_text()
        anchor = "    interop.loadNativeModuleLibrary('NativeModule', instance);\n"
        if anchor not in text:
            continue
        if begin_marker in text:
            text = re.sub(re.escape(begin_marker) + r'.*?' + re.escape(end_marker) + r'\n',
                          lambda _: adapter, text, flags=re.S)
        else:
            text = text.replace(anchor, anchor + adapter)
        old = '''    if (typeof peer === 'string') {
        console.warn("Expected pointer to native data, but received string");
    }'''
        new = '''    if (typeof peer === 'string') {
        return peer; // arkc: dedicated query adapter returns owned JS strings
    }'''
        if old in text:
            text = text.replace(old, new)
        elif new not in text:
            raise RuntimeError('Unexpected pinned SDK string conversion: ' + str(path))
        path.write_text(text)
        patched.append(str(path.relative_to(sdk)))
    if not patched:
        raise RuntimeError('Pinned SDK compiler adapter targets not found')
    return {'bindings': patched, 'native_adapter': str(output), 'sha256': digest(output)}

def adapt_diagnostic_failure(sdk):
    """Flush diagnostics during teardown and use the supported simultaneous API."""
    patched = []
    for path in sorted(sdk.rglob('libarkts.js')):
        text = path.read_text()
        begin = text.find('function checkErrors(proceedTo) {')
        if begin < 0:
            continue
        end = text.index('\nfunction proceedToState(', begin)
        body = text[begin:end]
        marker = '// arkc: diagnostic failure uses normal context/config teardown'
        if marker not in body:
            first = body.index('        const errorMessage = ')
            last = body.index('\n    }', first)
            body = body[:first] + '''        // arkc: diagnostic failure uses normal context/config teardown
        const actionMsg = proceedTo ? " to " + proceedTo : "";
        throwError("Failed to proceed" + actionMsg);
'''.rstrip() + body[last:]
            path.write_text(text[:begin] + body + text[end:])
        patched.append(str(path.relative_to(sdk)))
    for path in sorted(sdk.rglob('es2panda.js')):
        text = path.read_text()
        begin = text.find('function invoke(configPath, filePaths, outputPath, plugins,')
        if begin < 0:
            continue
        end = text.index('\nfunction loadPlugin(', begin)
        body = text[begin:end]
        # The SDK derives its binary names from the configured source root.
        # Keep every other diagnostic subject to the zero-warning policy.
        options = "'--extension', 'ets', '--stdlib'"
        strict = "'--extension', 'ets', '--warnings-as-errors=true', '--warn-implicit-module-name=false', '--stdlib'"
        body = body.replace(options, strict)
        body = body.replace("'--extension', 'ets', '--warnings-as-errors=true', '--stdlib'", strict)
        if body.count(strict) != 1:
            raise RuntimeError('Unexpected pinned SDK compiler options: ' + str(path))
        marker = '// arkc: always flush diagnostics, including failed compilation'
        if marker not in body:
            first = body.index('    const options = libarkts.Options.createOptions(')
            cleanup = body.index('    compilerContext.destroy();', first)
            closing = body.rindex('\n}')
            work = body[first:cleanup]
            teardown = body[cleanup:closing]
            indent = lambda block: '\n'.join('    ' + line if line else line for line in block.split('\n'))
            body = (body[:first] + '    // arkc: always flush diagnostics, including failed compilation\n'
                    + '    try {\n' + indent(work).rstrip() + '\n    } finally {\n'
                    + indent(teardown).rstrip() + '\n    }' + body[closing:])
        # Both the combined build and each per-file invocation pass their sources
        # through CreateContextSimultaneousMode. The driver still owns the
        # grouping of inputs and produces one artifact per invocation.
        old = "    if (simultaneous) {\n        cmd.push('--simultaneous');\n    }"
        args = "cmd.push(filePaths[0]);"
        single = "    cmd.push('--simultaneous');"
        for original in (old + "\n    " + args, old + " else {\n        " + args + "\n    }"):
            body = body.replace(original, single)
        if body.count(single) != 1 or args in body:
            raise RuntimeError('Unexpected pinned SDK source arguments: ' + str(path))
        # Forward the option only for producers that publish binary declarations.
        flag = "    if (process.argv.includes('--emit-declaration')) cmd.push('--emit-declaration');"
        if flag not in body:
            body = body.replace(single, single + '\n' + flag)
        adapted = text[:begin] + body + text[end:]
        # Only a single invocation can omit trailing dependency IDs without
        # changing the positional counter seen by a subsequent compilation.
        anchor = '        isUi2abc: true,'
        config = anchor + '\n        simultaneous,'
        if config not in adapted:
            if adapted.count(anchor) != 1:
                raise RuntimeError('Unexpected pinned SDK project config: ' + str(path))
            adapted = adapted.replace(anchor, config)
        option = ".option('--emit-declaration', 'Embed source declarations in the output ABC')"
        if option not in adapted:
            anchor = ".option('--simultaneous',"
            if adapted.count(anchor) != 1:
                raise RuntimeError('Unexpected pinned SDK driver options: ' + str(path))
            adapted = adapted.replace(anchor, option + '\n        ' + anchor)
        adapted = adapted.replace('libarkts.Context.createFromFile(filePaths[0])',
                                  'libarkts.Context.createContextSimultaneousMode(filePaths)')
        if adapted.count('libarkts.Context.createContextSimultaneousMode(filePaths)') != 1:
            raise RuntimeError('Unexpected pinned SDK per-file API: ' + str(path))
        old_api = 'libarkts.Context.createContextGenerateAbcForExternalSourceFiles);'
        new_api = 'libarkts.Context.createContextSimultaneousMode);'
        if adapted.count(old_api) == 1:
            adapted = adapted.replace(old_api, new_api)
        elif adapted.count(new_api) != 1:
            raise RuntimeError('Unexpected pinned SDK simultaneous API: ' + str(path))
        if adapted != text:
            path.write_text(adapted)
        patched.append(str(path.relative_to(sdk)))
    if not patched:
        raise RuntimeError('Pinned SDK diagnostic adapter targets not found')
    return patched

def validate_diagnostics(sdk, build, name, source_text, diagnostic=None, *, simultaneous=True):
    """Require clean bytecode output or rejection with the expected source diagnostic."""
    probe = BASE / 'arkui3-sdk-probes'
    probe.mkdir(exist_ok=True)
    source = probe / (name + '.ets')
    artifact = source.with_suffix('.abc')
    artifact.unlink(missing_ok=True)
    source.write_text(source_text)
    driver = sdk / 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/libarkts/lib/es2panda.js'
    env = dict(os.environ, PANDA_SDK_PATH=str(BASE / 'arkui3-toolchain'), LLVM_PROFILE_FILE='/dev/null')
    mode = ['--simultaneous'] if simultaneous else []
    result = subprocess.run(
        ['node', str(driver), *mode, '--arktsconfig', str(build / 'tools/es2panda/generated/arktsconfig.json'),
         '--output', str(artifact), str(source)],
        env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
    log = source.with_suffix('.log')
    log.write_text(result.stdout)
    if diagnostic is None:
        passed = (result.returncode == 0 and artifact.is_file() and artifact.stat().st_size > 0
                  and not re.search(r'Warning W\d+:', result.stdout))
    else:
        passed = (result.returncode == 1 and not artifact.exists()
                  and re.search(r'^\[[^\n]+\] ' + re.escape(diagnostic) + r':', result.stdout, flags=re.M))
    if not passed:
        raise RuntimeError(f'SDK diagnostic probe failed: {log}\n' + result.stdout[-4000:])
    return {'exit_code': result.returncode, 'diagnostic': diagnostic, 'log': str(log)}

def adapt_platform_assets(sdk):
    # Keep the bundled CLI in sync with platform-bundle.ts.
    path = sdk / 'arktsx/sdk/cli/dist/arkui3.js'
    text = path.read_text()
    old = 'const assetPaths = config.assets ?? [];'
    new = 'const assetPaths = config.assetsByPlatform?.[platform] ?? config.assets ?? [];'
    if text.count(old) == 1:
        path.write_text(text.replace(old, new))
    elif text.count(new) != 1:
        raise RuntimeError('Unexpected pinned SDK asset selection: ' + str(path))


def adapt_module_names(nested):
    # The pinned tools build entry points from package and file names. Only
    # the UI plugin sees the compiler's private AST identifier.
    tools = nested / '@koalaui/arkts/dist'
    for path, old, new in [
        (tools / 'arkts.cjs', '`--ets-module --arktsconfig $config --output $out`', '`--arktsconfig $config --output $out`'),
        (tools / 'arkts.cjs', '${dotted}.ETSGLOBAL::main', '${dotted}::main'),
        (tools / 'arkts.cjs', '${testName}.main.ETSGLOBAL::main', '${testName}.main::main'),
        (tools / 'run/entry_point.js', '${dotted}.ETSGLOBAL::main', '${dotted}::main'),
        (tools / 'commands/test.js', '${testName}.main.ETSGLOBAL::main', '${testName}.main::main'),
        (nested / '@ohos/arkui-plugins/lib/ui-plugin.js', "=== 'ETSGLOBAL'", "=== '#module'"),
    ]:
        text = path.read_text()
        if text.count(old) == 1:
            path.write_text(text.replace(old, new))
        elif text.count(new) != 1:
            raise RuntimeError('Unexpected pinned SDK module lookup in ' + str(path))


def adapt_test_runner(sdk):
    # Each entry has a known result type. Await handles both synchronous and
    # asynchronous tests without generating a constant instanceof condition.
    path = sdk / 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/arkts/dist/arkts.cjs'
    text = path.read_text()
    old = """        `            const ${e.alias}Result: void | Promise<void> = ${e.alias}();`,
        `            if (${e.alias}Result instanceof Promise) {`,
        `                await ${e.alias}Result;`,
        `            }`,"""
    new = '        `            await ${e.alias}();`,'
    if text.count(old) == 1:
        path.write_text(text.replace(old, new))
    elif text.count(new) != 1:
        raise RuntimeError('Unexpected pinned SDK test entry generator: ' + str(path))


def adapt_runtime_exit_status(sdk):
    """The pinned CLI must report a signalled runtime child as a failure."""
    path = sdk / 'node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/arkts/dist/arkts.cjs'
    text = path.read_text()
    begin = text.index('function runCommand(bin, args, opts) {')
    end = text.index('\n/**', begin)
    body = text[begin:end]
    old = 'const exitCode = code !== null && code !== void 0 ? code : 0;'
    new = 'const exitCode = code !== null && code !== void 0 ? code : 1;'
    if body.count(old) == 1:
        body = body.replace(old, new)
        path.write_text(text[:begin] + body + text[end:])
    elif body.count(new) != 1:
        raise RuntimeError('Unexpected pinned SDK runtime exit handling: ' + str(path))
    # Exercise the shipped helper itself, including a child that dies by signal.
    probe = r'''
const child_process$5 = require('node:child_process');
const runCommand = require('node:vm').runInNewContext(
    process.argv[1] + '; runCommand', {child_process$5});
(async () => {
    const logger = {stderr: process.stderr};
    const cases = [['process.exit(0)', 0], ['process.exit(7)', 7],
                   ["process.kill(process.pid, 'SIGTERM')", 1]];
    for (const [source, expected] of cases) {
        const result = await runCommand(process.execPath, ['-e', source], {logger});
        if (result.exitCode !== expected) {
            throw new Error('SDK child exit mismatch: ' + JSON.stringify(result));
        }
    }
})().catch(error => { console.error(error); process.exitCode = 1; });
'''
    subprocess.run(['node', '-e', probe, body], check=True)
    return str(path.relative_to(sdk))

def adapt_pinned_ani_bindings(package, source, dest):
    """Migrate only the immutable 0.4.13 bootstrap inputs, never generated source."""
    if VERSION != '0.4.13':
        return
    patches = pathlib.Path(__file__).resolve().parent / 'patches'
    inventory = json.loads((patches / 'arkui3-0.4.13-ani-bindings.json').read_text())
    entry = inventory.get(package + '/lib/generated/framework.ets')
    if entry is None:
        return
    original = source / 'framework.ets'
    binding = dest / 'framework.ets'
    if digest(original) != entry['original']:
        raise RuntimeError('Unexpected pinned ANI binding: ' + str(original))
    if not binding.exists():
        return  # A locally generated module may have a different layout.
    actual = digest(binding)
    if actual == entry['adapted']:
        return
    if actual not in (entry['original'], entry.get('previous')):
        return  # Locally regenerated source belongs to the generator, not this adapter.
    # Methods that can resolve a pending promise require a VM context.
    # Patch the pinned input, including when upgrading a previously adapted cache.
    patch = patches / f"arkui3-{VERSION}-{package.removeprefix('arktsx.')}-force-context.patch"
    if patch.is_file():
        text = subprocess.run(['patch', '--batch', '--forward', '--fuzz=0', '--silent', '--reject-file=-',
                               '--output=-', str(original), str(patch)], check=True, stdout=subprocess.PIPE).stdout
    else:
        text = binding.read_bytes()
    text = text.replace(b'\nimport { registerNativeModuleLibraryName,',
                        b'\nimport { ani } from "arkruntime";\nimport { registerNativeModuleLibraryName,', 1)
    if hashlib.sha256(text).hexdigest() != entry['adapted']:
        raise RuntimeError('Unexpected patched ANI binding: ' + str(binding))
    binding.write_bytes(text)


def adapt_resource_generator(sdk):
    generator = sdk / 'arktsx/tools/resource-plugin/dist/generator.js'
    original = '37c0883072925b48ef0254858c5c4c727867256b3ccdf9cdb71bfc09111e8b46'
    expected = 'f3c61ecce54f9d49bacda5786bdb106905718ba112693f5c0252ac2d16f932d5'
    actual = digest(generator)
    if actual == expected:
        return
    if actual != original:
        raise RuntimeError('Unexpected pinned resource generator: ' + str(generator))
    patch = pathlib.Path(__file__).resolve().parent / 'patches/arkui3-0.4.13-resource-warnings.patch'
    text = subprocess.run(['patch', '--batch', '--forward', '--fuzz=0', '--silent', '--output=-',
                           str(generator), str(patch)], check=True, stdout=subprocess.PIPE).stdout
    if hashlib.sha256(text).hexdigest() != expected:
        raise RuntimeError('Unexpected patched resource generator: ' + str(generator))
    generator.write_bytes(text)


def build_memo_plugin(nested):
    source = REPO.parent / 'memo-plugin'
    tools = nested / '@panda/sdk/driver/build_system/node_modules'
    bindings = nested / '@koalaui/libarkts/lib/types/src/index.d.ts'
    with tempfile.TemporaryDirectory(dir=BASE) as tmp:
        output = pathlib.Path(tmp) / 'lib'
        config = output.parent / 'tsconfig.json'
        config.write_text(json.dumps({
            'compilerOptions': {
                'target': 'ES2018', 'module': 'CommonJS', 'lib': ['ESNext'],
                'strict': True, 'noUnusedLocals': True, 'skipLibCheck': True, 'esModuleInterop': True,
                'typeRoots': [str(tools / '@types')], 'types': ['node'],
                'paths': {'@koalaui/libarkts': [str(bindings)]},
                'rootDir': str(source), 'outDir': str(output),
            },
            'files': [str(source / 'entry.ts')],
        }))
        subprocess.run(['node', tools / 'typescript/bin/tsc', '--project', config], check=True)

        # Each driver resolves libarkts relative to its own node_modules.
        destinations = [root / '@koalaui/memo-plugin-ng/lib' for root in (BOOT / 'node_modules', nested)]
        for dest in destinations:
            if not dest.is_dir() or dest.resolve() != dest:
                raise RuntimeError(f'Missing or redirected memo plugin directory: {dest}')
        for dest in destinations:
            shutil.copytree(output, dest, dirs_exist_ok=True)
    return [str(dest.relative_to(BOOT)) for dest in destinations]


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--clean',action='store_true',help='Re-extract the cached archive and reassemble the development SDK')
    args=ap.parse_args()
    BASE.mkdir(exist_ok=True)
    archive=BASE/('arkui3-sdk-'+VERSION+'.zip')
    if not archive.exists():
        subprocess.run(['curl','-fL','--retry','3','https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/arkui3-sdk/'+VERSION+'/arkui3-sdk-linux-x64.zip','-o',str(archive)+'.download'],check=True)
        pathlib.Path(str(archive)+'.download').rename(archive)
    if digest(archive)!=SHA256: raise RuntimeError('Pinned SDK archive SHA256 mismatch')
    if args.clean:
        for p in (SDK,BOOT):
            if p.is_symlink(): raise RuntimeError('Unexpected SDK symlink: '+str(p))
            if p.exists(): shutil.rmtree(p)
    if not BOOT.exists():
        staging=BASE/('arkui3-sdk-'+VERSION+'.extracting')
        if staging.exists(): shutil.rmtree(staging)
        staging.mkdir()
        with zipfile.ZipFile(archive) as z:
            for item in z.infolist():
                target=(staging/item.filename).resolve()
                if not target.is_relative_to(staging.resolve()): raise RuntimeError('Unsafe archive member')
                mode=item.external_attr>>16
                if stat.S_ISLNK(mode):
                    link_target=z.read(item).decode('utf8')
                    if not (target.parent/link_target).resolve().is_relative_to(staging.resolve()):
                        raise RuntimeError('Unsafe archive symlink')
                    target.parent.mkdir(parents=True,exist_ok=True)
                    target.symlink_to(link_target)
                else:
                    z.extract(item,staging)
                    if mode and not item.is_dir(): target.chmod(mode&0o777)
        staging.rename(BOOT)
    nested=BOOT/'node_modules/@idlizer/ui2abc/dest/node_modules'
    for package,version in [('@koalaui/libarkts','1.5.0-dev.78036-10034'),('@panda/sdk','1.5.0-dev.78036')]:
        actual=json.loads((nested/package/'package.json').read_text())['version']
        if actual!=version: raise RuntimeError('Unexpected '+package+' version '+actual)
    adapted_bindings = adapt_static_frontend(BOOT)
    adapt_module_names(nested)
    adapt_test_runner(BOOT)
    adapted_runtime_exit = adapt_runtime_exit_status(BOOT)
    adapted_diagnostics = adapt_diagnostic_failure(BOOT)
    memo_plugins = build_memo_plugin(nested)
    adapt_resource_generator(BOOT)
    subprocess.run(['bash',str(pathlib.Path(__file__).resolve().parent/'prepare-arkui3-toolchain.sh')],check=True)
    SDK.mkdir(exist_ok=True)
    for rel in ['bin','arktsx/sdk/cli']:
        destination=SDK/rel
        if not destination.exists(): shutil.copytree(BOOT/rel,destination)
    adapt_platform_assets(SDK)
    for rel in ['node_modules','packages','arktsx/tools','third-party','scripts']:
        if (BOOT/rel).exists(): link(BOOT/rel,SDK/rel)
    link(SDK/'node_modules',REPO/'node_modules')
    # Bootstrap generated source bindings and native assets, retaining source ownership.
    generated=[]
    for manifest in REPO.rglob('arkts.yml'):
        if any(p in ('.git','node_modules','.arkts_tool','platforms','prebuilts') for p in manifest.relative_to(REPO).parts): continue
        # Only a top-level scalar package name is needed; the inventory handles full YAML.
        names=[line.split(':',1)[1].strip().strip('"\x27') for line in manifest.read_text().splitlines() if line.startswith('name:')]
        if not names: continue
        name=names[0].lstrip('@').replace('/','-')
        source=BOOT/'packages'/name
        if not source.exists(): continue
        if (source/'prebuilts').exists():
            dest=manifest.parent/'prebuilts'
            if not dest.exists() or dest.is_symlink(): link(source/'prebuilts',dest)
        gen=source/'lib/generated'
        dest=manifest.parent/'lib/generated'
        if gen.exists():
            if dest.is_symlink():
                if not str(dest.resolve()).startswith(str(BASE)+'/'): raise RuntimeError('Foreign generated source link')
                dest.unlink()
            if not dest.exists(): shutil.copytree(gen,dest)
            adapt_pinned_ani_bindings(name, gen, dest)
            generated.append(str(dest.relative_to(REPO)))
    rc=REPO/'.apmrc'
    desired='cache: '+str(BASE/'arkts-cache')+'\nregistry: https://nexus.cn.bz-openlab.ru:10443/repository/arkts-npm/\n'
    if rc.exists() and rc.read_text()!=desired: raise RuntimeError('Existing .apmrc differs; preserve and reconcile it')
    rc.write_text(desired)
    build=pathlib.Path(os.environ.get('ARKC_BUILD',str(BASE/'default'))).resolve()
    compiler_adapter = adapt_compiler_api(BOOT, build)
    diagnostic_probe = validate_diagnostics(BOOT, build, 'diagnostic-failure',
        'function main(): void { let value: int = "invalid"; }\n', 'Semantic error ESE0318')
    cast = 'function redundantCast(value: string): string {\n    return value as string;\n}\n'
    suppressed = cast.replace('    return', '    // @SuppressWarnings("redundant-cast")\n    return')
    warning_probe = validate_diagnostics(BOOT, build, 'warning-as-error', cast, 'Warning W816719')
    suppressed_probe = validate_diagnostics(BOOT, build, 'suppressed-warning', suppressed)
    partial = suppressed.replace('return value as string;', 'const copy = value as string;\n    return copy as string;')
    per_file_probe = validate_diagnostics(BOOT, build, 'per-file-warning', partial,
                                          'Warning W816719', simultaneous=False)
    unused_probe = validate_diagnostics(BOOT, build, 'unused-suppression',
        suppressed.replace('value as string', 'value'), 'Warning W326047')
    artifacts={str(p.relative_to(build)):digest(p) for p in [build/'bin/es2panda',build/'lib/libes2panda-lib.so',build/'lib/libes2panda-public.so',build/'bin/ark']}
    manifest={'sdk':VERSION,'archive_sha256':SHA256,'ark_build':str(build),'ark_artifacts':artifacts,'generated_sources':generated,'rebuilt_ark':False,'static_frontend_bindings':adapted_bindings,'runtime_exit_status_adapter':adapted_runtime_exit,'diagnostic_failure_adapters':adapted_diagnostics,'diagnostic_failure_probe':diagnostic_probe,'compiler_adapter':compiler_adapter}
    manifest['memo_plugins'] = memo_plugins
    manifest['warning_as_error_probe'] = warning_probe
    manifest['suppressed_warning_probe'] = suppressed_probe
    manifest['per_file_warning_probe'] = per_file_probe
    manifest['unused_suppression_probe'] = unused_probe
    (SDK/'local-build.json').write_text(json.dumps(manifest,indent=2)+'\n')
    tools=SDK/'build-tools'
    tools.mkdir(exist_ok=True)
    search_path=os.pathsep.join(p for p in os.environ.get('PATH','').split(os.pathsep) if pathlib.Path(p).resolve()!=tools.resolve())
    ninja=shutil.which('ninja',path=search_path)
    if not ninja: raise RuntimeError('Install ninja-build on the host')
    wrapper=tools/'ninja'
    wrapper.write_text('#!/bin/sh\nexec '+shlex.quote(ninja)+' -j"${BUILD_JOBS:-24}" "$@"\n')
    wrapper.chmod(0o755)
    env='source '+shlex.quote(str(ROOT/'build/arkui3-toolchain/env.sh'))+'\n'
    env+='export ARKUI3_SDK_ROOT='+shlex.quote(str(SDK))+'\n'
    env+='export PATH='+shlex.quote(str(tools)+':'+str(SDK/'bin'))+':"$PATH"\n'
    (SDK/'env.sh').write_text(env)
    print('Development SDK ready:',SDK)
    print('Reused Ark artifacts; no Ark build command was invoked.')
if __name__=='__main__': main()
