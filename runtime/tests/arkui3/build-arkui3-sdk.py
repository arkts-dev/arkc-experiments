#!/usr/bin/env python3
"""Assemble the pinned development SDK around existing Ark artifacts; never rebuild Ark."""
import argparse, hashlib, json, os, pathlib, re, shlex, shutil, stat, subprocess, zipfile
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

def build_plugin(build, output):
    """Build the native memo plugin using only the public ArkTS headers."""
    subprocess.run([os.environ.get('CXX', 'c++'), '-I', ROOT / 'frontend/public/include',
                    '-std=c++17', '-fPIC', '-shared', '-O2', REPO.parent / 'memo-plugin/memo.cpp',
                    '-L' + str(build / 'lib'), '-Wl,-z,defs', '-les2panda-public', '-lcrypto',
                    '-Wl,-rpath,' + str(build / 'lib'), '-o', str(output)], check=True)


def install_compiler_driver(nested, build):
    driver = nested / '@koalaui/libarkts/lib/es2panda.js'
    if not driver.is_file() or driver.resolve() != driver:
        raise RuntimeError(f'Missing or redirected pinned SDK driver: {driver}')
    plugin = BASE / 'arkui3-toolchain/plugins/libmemo.so'
    plugin.parent.mkdir(exist_ok=True)
    build_plugin(build, plugin)
    shutil.copyfile(REPO.parent / 'compiler-driver.js', driver)
    tools = nested / '@koalaui/arkts/dist'
    shutil.copyfile(REPO.parent / 'declaration-build.cjs', tools / 'declaration-build.cjs')
    cli = tools / 'arkts.cjs'
    text = cli.read_text()
    old = 'registerAbcBuildJobs(ninja, target.ninjaPath, {'
    new = "require('./declaration-build.cjs')(registerAbcBuildJobs, ninja_1$1.escapeNinjaPath, ninja, target.ninjaPath, {"
    if text.count(old) == 1:
        cli.write_text(text.replace(old, new))
    elif text.count(new) != 1:
        raise RuntimeError(f'Unexpected pinned SDK compiler registration: {cli}')
    return {'path': str(driver.relative_to(BOOT)), 'sha256': digest(driver), 'memo_sha256': digest(plugin)}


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
    # The pinned tools build entry points from package and file names.
    tools = nested / '@koalaui/arkts/dist'
    for path, old, new in [
        (tools / 'arkts.cjs', '`--ets-module --arktsconfig $config --output $out`', '`--arktsconfig $config --output $out`'),
        (tools / 'arkts.cjs', '${dotted}.ETSGLOBAL::main', '${dotted}::main'),
        (tools / 'arkts.cjs', '${testName}.main.ETSGLOBAL::main', '${testName}.main::main'),
        (tools / 'run/entry_point.js', '${dotted}.ETSGLOBAL::main', '${dotted}::main'),
        (tools / 'commands/test.js', '${testName}.main.ETSGLOBAL::main', '${testName}.main::main'),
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
    bindings = pathlib.Path(__file__).resolve().parent / 'bindings'
    inventory = json.loads((bindings / 'arkui3-0.4.13-ani-bindings.json').read_text())
    for path, entry in inventory.items():
        if path.startswith(package + '/lib/generated/'):
            name = pathlib.Path(path).name
            adapt_pinned_binding(source / name, dest / name, entry, package, bindings)


def adapt_pinned_binding(original, binding, entry, package, bindings):
    if digest(original) != entry['original']:
        raise RuntimeError('Unexpected pinned ANI binding: ' + str(original))
    if not binding.exists():
        return  # A locally generated module may have a different layout.
    actual = digest(binding)
    if actual == entry['adapted']:
        return
    if actual not in (entry['original'], entry.get('previous')):
        return  # Locally regenerated source belongs to the generator, not this adapter.
    # Audio and device methods that settle promises require a VM context.
    # Preserve the declarations produced with the workspace ForceContext IDLs.
    text = original.read_bytes()
    if original.name == 'framework.ets':
        local = bindings / (package + '.ets')
        if local.is_file():
            text = local.read_bytes()
        else:
            text = text.replace(b'\nimport { registerNativeModuleLibraryName,',
                                b'\nimport { ani } from "arkruntime";\nimport { registerNativeModuleLibraryName,', 1)
    # Match the parameter in the libc and curl IDLs, in both declarations and forwarding calls.
    if package in ('arktsx.libc', 'arktsx.curl'):
        text = text.replace(b'(string: String,', b'(text: String,').replace(b'(string, ', b'(text, ')
    if hashlib.sha256(text).hexdigest() != entry['adapted']:
        raise RuntimeError('Unexpected ANI binding: ' + str(binding))
    binding.write_bytes(text)


def build_resource_generator(sdk, nested):
    tools = nested / '@panda/sdk/driver/build_system/node_modules'
    project = REPO / 'arktsx/tools/resource-plugin/tsconfig.json'
    target = sdk / 'arktsx/tools/resource-plugin/dist'
    subprocess.run(['node', tools / 'typescript/bin/tsc', '--project', project, '--module', 'commonjs',
                    '--typeRoots', tools / '@types', '--outDir', target], check=True)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--clean',action='store_true',help='Re-extract the cached archive and reassemble the development SDK')
    args=ap.parse_args()
    BASE.mkdir(exist_ok=True)
    archive=BASE/('arkui3-sdk-'+VERSION+'.zip')
    if not archive.exists():
        subprocess.run(['curl','-fL','--retry','3','https://nexus.de.cbgos.ru:10443/repository/arkui3-sdk/arkui3-sdk/'+VERSION+'/arkui3-sdk-linux-x64.zip','-o',str(archive)+'.download'],check=True)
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
    adapt_module_names(nested)
    adapt_test_runner(BOOT)
    adapted_runtime_exit = adapt_runtime_exit_status(BOOT)
    build_resource_generator(BOOT, nested)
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
    build=pathlib.Path(os.environ.get('ARKC_BUILD',str(BASE/'default'))).resolve()
    driver = install_compiler_driver(nested, build)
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
    manifest = {'sdk': VERSION, 'archive_sha256': SHA256, 'ark_build': str(build),
                'ark_artifacts': artifacts, 'generated_sources': generated, 'rebuilt_ark': False,
                'runtime_exit_status_adapter': adapted_runtime_exit, 'diagnostic_failure_probe': diagnostic_probe,
                'compiler_driver': driver}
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
