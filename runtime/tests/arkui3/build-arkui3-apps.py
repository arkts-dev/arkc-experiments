#!/usr/bin/env python3
"""Compile every ArkUI3 workspace target and runnable demo using the existing frontend build."""
import argparse, datetime, filecmp, hashlib, json, os, pathlib, re, shutil, signal, subprocess, sys, time, zipfile
ROOT=pathlib.Path(__file__).resolve().parents[3]
REPO=pathlib.Path(__file__).resolve().parent/'source'
SDK=ROOT/'build/arkui3-sdk-local'

def call(cmd,cwd,env,log,timeout=None):
    print('+ '+' '.join(map(str,cmd)),flush=True)
    with open(log,'w') as f:
        result=subprocess.Popen(list(map(str,cmd)),cwd=cwd,env=env,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
        try:
            return result.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(result.pid,signal.SIGKILL)
            result.wait()
            f.write('Host test timeout exceeded\n')
            return 124

# The compiler handles source suppressions and warnings-as-errors. Native
# packagers and resource tools can emit diagnostics while returning success.
BUILD_WARNING = re.compile(
    r'(?:^|\s)(?:warning(?: W\d+)?:|CMake Warning\b|(?:npm|yarn) warn\b|\[warn(?:ing)?\]|warn:)',
    re.IGNORECASE,
)


def build_step(cmd, cwd, env, log):
    code = call(cmd, cwd, env, log)
    if code == 0:
        with log.open(errors='replace') as output:
            for number, line in enumerate(output, 1):
                if BUILD_WARNING.search(re.sub(r'\x1b\[[0-9;]*m', '', line)):
                    print(f'{log}:{number}: {line.strip()}', file=sys.stderr)
                    return 1
    return code


def read_inventory(env,out):
    text=subprocess.check_output(['node',str(pathlib.Path(__file__).resolve().parent/'arkui3-inventory.cjs'),str(REPO),str(SDK)],env=env,text=True)
    (out/'inventory.json').write_text(text)
    return json.loads(text)

def clean_outputs():
    # Only gitignored derived build trees inside this checkout are eligible.
    candidates=[]
    for current,dirs,files in os.walk(REPO,followlinks=False):
        dirs[:]=[d for d in dirs if d not in ('.git','node_modules','prebuilts')]
        for name in list(dirs):
            p=pathlib.Path(current)/name
            if name=='.arkts_tool' or (name=='build' and '/platforms/linux/' in str(p)+'/'):
                relative=str(p.relative_to(REPO))
                if subprocess.run(['git','check-ignore','--quiet',relative],cwd=REPO).returncode:
                    raise RuntimeError('Refusing to clean non-ignored directory: '+str(p))
                candidates.append(p); dirs.remove(name)
    for p in candidates:
        if p.is_symlink(): raise RuntimeError('Unexpected build-tree symlink: '+str(p))
        shutil.rmtree(p)
    print('Removed',len(candidates),'derived app build trees; retained source, SDK caches and Ark build.')


def prepare_cv_test_models(out):
    # These four pinned test fixtures are not part of the source/SDK archive.
    archive_name='cv-models-test-1.1.0.zip'
    expected='de0542ca05e93d6b4ae115a158da03fe0f4e5d1d9d2631db4dde8340d9569d18'
    url='https://nexus.de.cbgos.ru:10443/repository/arkui3-sdk/cv-models/1.1.0/'+archive_name
    cache=ROOT/'build/arkui3-test-assets'
    cache.mkdir(parents=True,exist_ok=True)
    archive=cache/archive_name
    if not archive.exists():
        temporary=cache/(archive_name+'.download')
        subprocess.run(['curl','--fail','--location','--retry','2','--max-time','180',
                        '--output',str(temporary),url],check=True)
        temporary.replace(archive)
    actual=hashlib.sha256(archive.read_bytes()).hexdigest()
    if actual!=expected: raise RuntimeError('CV test model archive checksum mismatch: '+str(archive))
    models=REPO/'arktsx/cv/models'
    models.mkdir(parents=True,exist_ok=True)
    files=['scrfd_10g_kps-opt2.param','scrfd_10g_kps-opt2.bin',
           'l2cs_gaze360_resnet50.param','l2cs_gaze360_resnet50.bin']
    hashes={}
    with zipfile.ZipFile(archive) as package:
        for name in files:
            data=package.read('cv-models-test-1.1.0/'+name)
            destination=models/name
            if not destination.exists() or destination.read_bytes()!=data:
                destination.write_bytes(data)
            hashes[name]=hashlib.sha256(data).hexdigest()
    (out/'test-assets.json').write_text(json.dumps({'url':url,'sha256':expected,'files':hashes},indent=2)+'\n')

def prepare_io_test_resources(out):
    resources=REPO/'arktsx/io/test/resources'
    resources.mkdir(parents=True,exist_ok=True)
    fixture=resources/'test.txt'
    content=b'Hello, world!\n'
    if fixture.exists() and fixture.read_bytes()!=content:
        raise RuntimeError('Unexpected I/O test fixture content: '+str(fixture))
    fixture.write_bytes(content)
    (out/'io-test-fixtures.json').write_text(json.dumps({
        'path':str(fixture.relative_to(REPO)),
        'sha256':hashlib.sha256(content).hexdigest(),
    },indent=2)+'\n')

def prepare_native_modules(env,out,ark_build):
    # Rebuild native bindings from this checkout.
    # The pinned SDK supplies their headers and native build tools.
    bundle=SDK/'node_modules/@idlizer/ui2abc/dest/node_modules/@panda/sdk/driver/build_system/node_modules'
    for dependency in ('chalk','minimist','json5'):
        if not (bundle/dependency/'package.json').is_file():
            raise RuntimeError('Missing bundled native build dependency: '+dependency)
    for directory in (REPO/'arktsx/scripts',REPO/'arktsx/tools'):
        modules=directory/'node_modules'
        if modules.is_symlink() and modules.resolve()!=bundle.resolve():
            raise RuntimeError('Foreign native-build node_modules: '+str(modules))
        if not modules.exists() and not modules.is_symlink():
            modules.symlink_to(bundle, target_is_directory=True)
    for name in ('device', 'audio', 'assembler'):
        module=REPO/'arktsx'/name
        prebuilts=module/'prebuilts'
        if prebuilts.is_symlink():
            if not prebuilts.resolve().is_relative_to(ROOT/'build/arkui3-sdk-0.4.13'):
                raise RuntimeError('Foreign native prebuilt symlink: '+str(prebuilts))
            prebuilts.unlink()
            prebuilts.mkdir()
        log=out/'logs'/(name+'-native-build.log')
        command=['node',REPO/'arktsx/scripts/build-native.mjs','.','linux-x64']
        if name=='audio':
            command+=['-D','third_party='+str(SDK/'third-party')]
        if name=='assembler':
            command+=['-D','arkc_source='+str(ROOT),'-D','arkc_build='+str(ark_build)]
        code=build_step(command,module,env,log)
        if code: raise RuntimeError('Native build failed; see '+str(log))

def bundle_native_modules(directory,env):
    # The SDK launcher can finish with an empty native asset manifest. Use the
    # project's hook outputs so generated bindings and the modules they load
    # always come from the same build, even when a bundle already exists.
    lib=directory/'platforms/linux/build/x64/debug/bundle/lib'
    paths=subprocess.check_output([SDK/'bin/arkts','tool','hooks','-p',directory,
                                   '--platform','linux','--arch','x64'],cwd=directory,env=env,text=True)
    modules={}
    for path in paths.splitlines():
        for asset in json.loads(pathlib.Path(path).read_text())['assets']:
            source=pathlib.Path(asset['encoding']['file'])
            if modules.setdefault(source.name,source)!=source:
                raise RuntimeError(f'Conflicting native modules for {source.name}')
    if not modules:
        raise RuntimeError(f'No native modules declared for {directory}')
    for name,source in modules.items():
        dest=lib/name
        if not dest.is_file() or not filecmp.cmp(source,dest,shallow=False):
            shutil.copy2(source,dest)

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--clean',action='store_true',help='Remove only gitignored app build products before compiling')
    ap.add_argument('--output',type=pathlib.Path,default=ROOT/'build/arkui3-apps')
    ap.add_argument('--tests',action='store_true',help='Also compile declared test targets')
    ap.add_argument('--run-tests',action='store_true',help='Compile and execute host test targets, with headless native assets')
    ap.add_argument('--tests-only',action='store_true',help='Only execute host tests; requires --run-tests')
    ap.add_argument('--test-timeout',type=int,default=300,help='Maximum seconds per host test target')
    ap.add_argument('--native',action='store_true',help='Also package native Linux launchers where supplied')
    ap.add_argument('--package',action='append',default=[],help='Limit to package name(s); default is the entire workspace')
    args=ap.parse_args()
    if args.tests_only and not args.run_tests: ap.error('--tests-only requires --run-tests')
    if not (SDK/'local-build.json').exists(): raise RuntimeError('Run runtime/tests/arkui3/build-arkui3-sdk.py first')
    before=json.loads((SDK/'local-build.json').read_text())
    ark_build=pathlib.Path(before['ark_build'])
    out=args.output.resolve()
    if not out.is_relative_to(ROOT/'build') or out==ROOT/'build' or any(out.is_relative_to(p) for p in [ark_build.resolve(),SDK,ROOT/'build/arkui3-toolchain',ROOT/'build/arkui3-sdk-0.4.13',ROOT/'build/arkts-cache']):
        raise RuntimeError('App output must be a separate directory under b/')
    if args.clean and out.exists():
        if not (out/'results.json').exists() and not (out/'.arkui3-app-build').exists():
            raise RuntimeError('Refusing to clean an unrecognized output directory')
        shutil.rmtree(out)
    if args.clean: clean_outputs()
    out.mkdir(parents=True,exist_ok=True)
    (out/'.arkui3-app-build').write_text('ArkUI3 app build products\n')
    (out/'logs').mkdir(exist_ok=True)
    profile_mode=os.environ.get('ARKC_COLLECT_PROFILES','0')
    if profile_mode not in ('0','1'):
        raise RuntimeError('ARKC_COLLECT_PROFILES must be 0 or 1')
    collect_profiles=profile_mode=='1'
    profiles=out/'profiles'
    if collect_profiles: profiles.mkdir(exist_ok=True)
    def profile(label):
        return str(profiles/(label+'-%m-%p.profraw')) if collect_profiles else os.devnull
    # Optional live-service tests must not opt in via a developer's shell.
    env = {name: os.environ[name] for name in os.environ if not name.endswith('_API_KEY')}
    env.update({'PANDA_SDK_PATH':str(ROOT/'build/arkui3-toolchain'),'ARKUI3_SDK_ROOT':str(SDK),
                'ARK_PATH':str(ark_build/'bin/ark'),'ARKLINK_PATH':str(ark_build/'bin/ark_link'),
                'CMAKE_BUILD_PARALLEL_LEVEL':os.environ.get('BUILD_JOBS','24'),
                'NINJA_OPTIONS':'-j'+os.environ.get('BUILD_JOBS','24'),
                'CC':os.environ.get('CC','clang'),'CXX':os.environ.get('CXX','clang++')})
    env['PATH']=str(SDK/'build-tools')+os.pathsep+str(SDK/'bin')+os.pathsep+env.get('PATH','')
    env['LLVM_PROFILE_FILE']=profile('setup')
    before=json.loads((SDK/'local-build.json').read_text())
    ark_before={name:hashlib.sha256((pathlib.Path(before['ark_build'])/name).read_bytes()).hexdigest() for name in before['ark_artifacts']}
    if build_step([SDK/'bin/arkts','apm','install'],REPO,env,out/'logs/install.log'): raise RuntimeError('Dependency resolution failed; see install.log')
    prepare_native_modules(env,out,ark_build)
    inventory=read_inventory(env,out)
    if args.package: inventory=[p for p in inventory if p['name'] in args.package]
    if args.tests_only: inventory=[p for p in inventory if 'test' in p['targets'] or p['name'] in ('arktsx.ui.test','arktsx.ui.test.headless')]
    if not inventory: raise RuntimeError('No matching packages')
    if args.run_tests and any(p['name']=='arktsx.io' for p in inventory):
        prepare_io_test_resources(out)
    if args.run_tests and any(p['name']=='arktsx.cv' for p in inventory):
        prepare_cv_test_models(out)
    # Isolate application storage from the host account and other test runs.
    if args.run_tests:
        for variable,name in [('XDG_DATA_HOME','app-data'),('XDG_RUNTIME_DIR','run')]:
            path=out/name
            path.mkdir(mode=0o700,exist_ok=True)
            env[variable]=str(path)
    results=[]
    def save():
        (out/'results.json').write_text(json.dumps({'packages':len(inventory),'results':results,'ark_unchanged':None},indent=2)+'\n')
    if args.run_tests and not args.package:
        key='memo-binary'
        log=out/'logs'/(key+'.log')
        test_env=dict(env, LLVM_PROFILE_FILE=profile(key))
        script=pathlib.Path(__file__).with_name('test-memo-binary.py')
        cmd=[sys.executable,script,REPO/'.arkts_tool/package_config.json',ark_build]
        code=call(cmd,out,test_env,log,timeout=args.test_timeout)
        results.append({'package':'@koalaui/runtime','target':key,'status':'passed' if code==0 else 'failed',
                        'exit_code':code,'log':str(log.relative_to(out))});save()
    for pkg in inventory:
        directory=REPO/pkg['dir']; safe=re.sub(r'[^a-zA-Z0-9]','_',pkg['name'])
        artifact_dir=out/'artifacts'/safe;artifact_dir.mkdir(parents=True,exist_ok=True)
        if pkg['assets']:
            package_file=directory/'package.json'
            package_scripts=json.loads(package_file.read_text()).get('scripts',{}) if package_file.exists() else {}
            if 'res:fonts' in package_scripts:
                if build_step(['npm','run','res:fonts'],directory,env,out/'logs'/(safe+'-fonts.log')):
                    raise RuntimeError('Font resource preparation failed for '+pkg['name'])
            resource_cli=SDK/'arktsx/tools/resource-plugin/dist/cli.js'
            code=build_step(['node',resource_cli,'-i','assets','-o','lib/res','-l','default','--locales','default,en-US'],directory,env,out/'logs'/(safe+'-resources.log'))
            if code: results.append({'package':pkg['name'],'target':'resources','status':'failed','exit_code':code})
        for target in ([] if args.tests_only else pkg['targets']+pkg['extras']):
            is_test=target=='test'
            if is_test and not (args.tests or args.run_tests):continue
            key=safe+'-'+target
            log=out/'logs'/(key+'.log')
            env['LLVM_PROFILE_FILE']=profile(key)
            artifact=artifact_dir/(target+'.abc')
            start=time.monotonic()
            cmd=[SDK/'bin/arkts','build','--project',directory,'--target',target,'--platform','linux','--output',artifact,'--verbose']
            if is_test:cmd+=['--tag','headless']
            code=build_step(cmd,directory,env,log)
            if code==0 and (artifact is None or not artifact.is_file()): code=1
            result={'package':pkg['name'],'target':target,'status':'passed' if code==0 else 'failed','exit_code':code,'seconds':round(time.monotonic()-start,2),'log':str(log.relative_to(out))}
            if collect_profiles: result['profile_prefix']=key
            if code==0:result['artifact']=str(artifact.relative_to(out))
            results.append(result);save()
            print(result['status'].upper(),pkg['name'],target,flush=True)
        if args.native and pkg['native']:
            log=out/'logs'/(safe+'-native.log')
            env['LLVM_PROFILE_FILE']=profile(safe+'-native')
            code=build_step([SDK/'bin/arkui3','build','-p','linux'],directory,env,log)
            if code==0: bundle_native_modules(directory,env)
            results.append({'package':pkg['name'],'target':'native-linux','status':'passed' if code==0 else 'failed','exit_code':code,'log':str(log.relative_to(out))});save()
        if args.run_tests and 'test' in pkg['targets']:
            log=out/'logs'/(safe+'-run-tests.log')
            env['LLVM_PROFILE_FILE']=profile(safe+'-run-tests')
            test_env=env.copy()
            if pkg['name']=='arktsx.device':
                test_env['ARKTSX_DEVICE_SIMULATE']='1'
            if pkg['name']=='arktsx.http-client':
                # Its multiplatform target uses arkts run, as declared by run:test.
                test_cmd=[SDK/'bin/arkts','run','test/common/index.ets','--no-build','--tag','headless','--verbose']
            else:
                test_cmd=[SDK/'bin/arkui3','test','--project',directory,'--verbose']
            code=call(test_cmd,directory,test_env,log,timeout=args.test_timeout)
            results.append({'package':pkg['name'],'target':'run-tests','status':'passed' if code==0 else 'failed','exit_code':code,'log':str(log.relative_to(out))});save()
        if args.run_tests and pkg['name'] in ('arktsx.ui.test','arktsx.ui.test.headless'):
            # This fixture has one entry point with an environment-selected case.
            entry=directory/'lib/index.test.ets'
            cases=['all']
            if pkg['name']=='arktsx.ui.test.headless':
                cases=['button-clicks']+re.findall(r'testName === "([^"]+)"',entry.read_text())
            for index,case in enumerate(cases):
                key=safe+'-run-tests-'+case
                log=out/'logs'/(key+'.log')
                test_env=env.copy()
                test_env['KOALA_DLOPEN_ENABLED']='1'
                if case!='all': test_env['HEADLESS_TEST']=case
                test_env['LLVM_PROFILE_FILE']=profile(key)
                cmd=[SDK/'bin/arkts','run','lib/index.test.ets','--tag','headless','--verbose']
                if index>0:cmd+=['--no-build']
                code=call(cmd,directory,test_env,log,timeout=args.test_timeout)
                results.append({'package':pkg['name'],'target':'run-test-app','case':case,'status':'passed' if code==0 else 'failed','exit_code':code,'log':str(log.relative_to(out))});save()
    ark_after={name:hashlib.sha256((pathlib.Path(before['ark_build'])/name).read_bytes()).hexdigest() for name in ark_before}
    unchanged=ark_before==ark_after
    summary={'packages':len(inventory),'results':results,'ark_unchanged':unchanged,'ark_hashes':ark_after,'finished':datetime.datetime.now(datetime.timezone.utc).isoformat()}
    (out/'results.json').write_text(json.dumps(summary,indent=2)+'\n')
    failures=[r for r in results if r['status']!='passed']
    print(str(len(results)-len(failures))+'/'+str(len(results))+' passed; Ark unchanged: '+str(unchanged))
    sys.exit(1 if failures or not unchanged else 0)
if __name__=='__main__':main()
