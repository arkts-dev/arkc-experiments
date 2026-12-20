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
    url='https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/cv-models/1.1.0/'+archive_name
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

def sdk_cache_error(package, message):
    return RuntimeError(f'{message}. Move the cached package directory {package} aside '
                        'and rerun ./apps.sh to reinstall the pinned package.')


def prepare_sdk_source_compatibility(env,out):
    version = '1.5.0-dev.78036-10034'
    patches = [
        ('compat', 'src/arkts/utils.ts', [
            # The cache can already contain runtime imports and line suppressions.
            ('koalaui-compat-launch.patch',
             '9ac1c0659bc91860229e0fd2ae157f0e28a2a2b2093c5f32e4798e10185afbec',
             'fb0387925fb1b0aebf4bcde4154892fead8ed791d3107847baa5b7d2f00178ee'),
            ('koalaui-compat-launch.patch',
             '7218213d52d04a9476820843245a993fa0992cd712e26b414db5dc89da655d98',
             '4813149e8f1b4ae71212defae9802523d6f9f7ebcb69e629cb9ea584e0561655'),
            ('koalaui-compat-launch.patch',
             'ef00d46857ef8d9b1c5f03ed9c3a7411790efe93fdc498eeead2e054f2a40a5f',
             '939cbf5cb565ae10d0fa3ec40aae00d9b3ed8546d00ebd2bf156fb1352e465ce'),
        ]),
        ('compat', 'src/arkts/observable.ts', [
            ('koalaui-compat-wildcard-array.patch',
             '470c4ba0aebb5d1c6b5c4667b5f8cbb4a160aa0efc06647dfd66c30313e6294a',
             '238eb5f9c3552e5cad37fd644ff472af285adf330a27703f60fbc26efd01b60c'),
            ('koalaui-compat-collect-result.patch',
             '238eb5f9c3552e5cad37fd644ff472af285adf330a27703f60fbc26efd01b60c',
             '54fb8f2cb899f2316212337ee593b9b63c17a3e4743c1dc9d0f636b2b6bc0545'),
        ]),
        ('interop', 'src/arkts/callback.ts', [
            ('koalaui-interop-concurrent-callbacks.patch',
             '087525a74a26e9b9980257dd25595274d9f53b126158d629a8e1638640d390e2',
             '428a20a3fabcc0cc79a4d69157a2764beae8424b3da13d5c9d2a341fa4a30358'),
        ]),
        ('interop', 'src/arkts/SerializerBase.ts', [
            ('koalaui-interop-serializer-array.patch',
             'b84d53bdafab7356f65e45166e55aa8aed972dcda7112ab839fbde7b294b6877',
             '0200339a589bc08fb9936cad22681b0a8c2650efc550a05aa0b08c2472da294f'),
        ]),
        ('interop', 'src/arkts/InteropNativeModule.ts', [
            ('koalaui-interop-ani-annotations.patch',
             'fdbe38295be0b0944c22bb67733c23776e6ff25dec8aa413c77e7bcfaaee8b95',
             '9f85b7ab2d530068f375ec11f5467216f7bd15f2ddd5cd3e0a7ab50fe7e12a7e'),
        ]),
        ('runtime', 'src/common/Observable.ets', [
            ('koalaui-runtime-collect-result.patch',
             'cf4d896953c32b82afed8239422e64395bcca2d99f508b21cf8bfbc76221e064',
             'fab457a57fdd3a5c4b9fe0aed9cbcb5e50431b83cbe24b5575a85bb939307e62'),
        ]),
        ('compat', 'src/arkts/strings.ts', [
            ('koalaui-compat-decoder-integer-bytes.patch',
             '130c2fee87754f5e4ce1ef3a07468bfe427a8879f2c31b280c11f26133da3215',
             'b26de029c8d035f23761de19f68d7b74ccf394eead747b4d0874d1ead8c2261b'),
        ]),
        ('common', 'src/sha1.ts', [
            ('koalaui-common-sha1-integer-words.patch',
             'd44d7041de2826e89167e2293cc730a82a7f6d89dfb2d174f8de4c39b8c5f5af',
             '0d20a8ab2fb503b744b25bd428bb418c2c4cda7c4da26b0ed3729719649ac878'),
        ]),
        ('runtime', 'src/manager.ets', [
            ('koalaui-runtime-manager-import.patch',
             'b897b3ca218db9705fea4bad85cca34f60c065c02e3d2c5d78e098145a9d02f2',
             '7e0b9735fd2e598f65b6b836b321d6fea2a981d31c9e3207dc75a5215cc53db6'),
            ('koalaui-runtime-worker-state.patch',
             '7e0b9735fd2e598f65b6b836b321d6fea2a981d31c9e3207dc75a5215cc53db6',
             'c86caafd6d42a8726a47fce5a4e21e8be09a1229d4c106d2436c4e801a84dde1'),
        ]),
        ('runtime', 'src/animation/Easing.ets', [
            ('koalaui-runtime-easing-fallback-type.patch',
             'd4eb6ece0d30be2a6c0b97395f9b21f0dc97091c82eb7c174446eb4dc17a6d0e',
             '83ae211dd6269b774bb3a6fb1501dd235e59e3b78ba53c7be6acebebe8f645d1'),
        ]),
    ]
    # The pinned SDK predates explicit runtime imports. Keep these edits confined
    # to its cached sources and check every file before applying a package patch.
    runtime_patches = [
        ('runtime', 'koalaui-runtime-animation-options.patch', [
            ('src/animation/TimeAnimation.ets',
             'c3b999772d2fe92be90e62620ffe1415df7d3c2670ad3f9aaaf9966e0a92ec8a',
             '6ef4d6bf9d761cb69d7409c235638969f2a071d666d87cd657334e97b0916f74'),
            ('src/memo/animation.ets',
             'd34426d318c64cd179d0cc136f86789de237709ed15d979a26ddd411b6e0127a',
             '8bee354380cef89d822e929368c4a1dc40581a747071e01e17b8992733bd6099'),
            ('src/index.ets',
             'f429334ee72a541ba77a7d9e664551df9c30f8f0081ffe39e651dbf734a22d85',
             'd9728bf67253bea2c0cc7de17d7776af0f17f16cd593710ba65bc98057adb537'),
        ]),
        ('compat', 'koalaui-compat-arkruntime.patch', [
            ('src/arkts/observable.ts',
             '54fb8f2cb899f2316212337ee593b9b63c17a3e4743c1dc9d0f636b2b6bc0545',
             '348632023a7590f6f0330184d30f08885be4497770aa4d5763f8aa5e47d8e7fe'),
            ('src/arkts/ts-reflection.ts',
             '15360e5151318b58c6887a8cd7c57c1a16510220278360578e8fdcce7a0db19e',
             'b2329123eb4a90aa4ce7948d9080f762ac02bee9bdd364cbc2b1a120d1b60009'),
            ('src/arkts/utils.ts',
             '939cbf5cb565ae10d0fa3ec40aae00d9b3ed8546d00ebd2bf156fb1352e465ce',
             'fb0387925fb1b0aebf4bcde4154892fead8ed791d3107847baa5b7d2f00178ee'),
        ]),
        ('interop', 'koalaui-interop-arkruntime.patch', [
            ('src/arkts/DeserializerBase.ts',
             '7bd819080934219d1eeb38839a963e47cfedf286d72ee0f87fb8625e51f4013a',
             'cc6f653c1bdf235c31cbac208fcd9a8c2887b83dffbc03929f122f070ae1b228'),
            ('src/arkts/NativeBuffer.ts',
             '0ea3e0697e4496686d0b2395fbaf5e471127d7edf4e0dd03f0f5bdca0425bfc3',
             '94e04b8fc49ef316a3fa39701f18b75dec8e1968e4d50231802a126eb2e20afe'),
            ('src/arkts/SerializerBase.ts',
             '0200339a589bc08fb9936cad22681b0a8c2650efc550a05aa0b08c2472da294f',
             '0408eeb9c3ca410a9b88e4da87089fd353c88681859e17b43ee61b858472fed6'),
            ('src/arkts/loadLibraries.ts',
             'c0347c6bbe63ad2e65da4ab8788ce4272383d9b7ae2461e7df6547b1db12dc66',
             '4b7ea83d425b74f767220eb359c5f6a7e9d2da3af8541ee0aced5f078cf8ffff'),
        ]),
        ('runtime', 'koalaui-runtime-arkruntime.patch', [
            ('src/common/MarkableQueue.ets',
             'a92e8fc249db77f4eed960c42b1a8657774fa1db2208b2555aef4f1849bf72db',
             '17f4d31d80783199bec0439113bfe7078f814facf2e98ab1bdbd4a64df84340b'),
            ('src/core/State.ets',
             '52c8ed7b05ba988a7c9e4eba558605ba092d942d11325156acc56c80a8680d1f',
             'f5fb0679f9d350e649e3b036c61baf9259df994449c2d3050d70f9b4b0722c24'),
            ('src/memo/node.ets',
             'a8fc575de95dadaa2c78988cd32b42585acf822be1eb8ed37a2ff132f8a21b4f',
             '62490032fcc45cfdad6f598f14a7423c1866b539a99d71095a9e2d874c78ee7f'),
            ('src/tree/IncrementalNode.ets',
             '902bd3b9c26fb71429bbe03f07a41214a0e70f94ff9b685df0264d232a73d302',
             'e334566c954699170c7c504e0dfce7800278f71865458c5d9da35710d13dfa9e'),
            ('src/tree/TreeNode.ets',
             'b8d464a51edbd8ffebc14c71772a641a2de3fa202027f4809d71c2ed6dc477d8',
             '7bc0d589ccc414bdaae5c643a1acabb137b8da8099abf524bb7ba51860d2bb71'),
        ]),
    ]
    patch_dir = pathlib.Path(__file__).resolve().parent / 'patches'
    suppressions = json.loads((patch_dir / 'koalaui-warning-suppressions.json').read_text())
    # Apply signature changes after the line-based suppression patches.
    stdlib_patches = {
        ('compat', 'src/arkts/observable.ts'): [
            ('koalaui-compat-stdlib.patch',
             'ff658e3b006fc846731b774a6a326c941e3003d6b1e30c9db8bc9c64b174fff5'),
            ('koalaui-compat-concat.patch',
             '146715fdf861285cd2bd3b7201b1c5245545d4e6a80f1f4645ae0b8b538cca0c'),
        ],
        ('common', 'src/sha1.ts'): [
            ('koalaui-common-stdlib.patch',
             '37602ef5a1cabeded8b28cc1ed2efebf2cd550d62e13d0fa8c6a372f2b60b0c1'),
        ],
    }

    def apply_patch(package, patch_name):
        patch = patch_dir/patch_name
        if call(['patch', '--batch', '--forward', '--fuzz=0', '-p1', '--input', patch], package, env,
                out/'logs'/f'sdk-{patch.stem}.log'):
            raise RuntimeError(f'Failed to apply {patch_name} to {package}')

    def checksum(source):
        return hashlib.sha256(source.read_bytes()).hexdigest()

    def patch_file(package, file, patch_name, expected):
        apply_patch(package, patch_name)
        if checksum(package/file) != expected:
            raise RuntimeError(f'Patched SDK source checksum mismatch: {package/file}')
        return expected

    def suppressed_hashes(name, file):
        yield suppressions.get(name, {}).get(file, {}).get('after')
        for _, after in stdlib_patches.get((name, file), ()):
            yield after

    report = []
    for name, file, edits in patches:
        package = ROOT/'build/arkts-cache/@koalaui'/name/version
        source = package/file
        actual = checksum(source)
        for patch_name, before, after in edits:
            if actual != before:
                continue
            actual = patch_file(package, file, patch_name, after)
        migrated = next((adapted for package_name, _, files in runtime_patches if package_name == name
                         for path, _, adapted in files if path == file), None)
        if actual not in (edits[-1][2], migrated) and actual not in suppressed_hashes(name, file):
            raise sdk_cache_error(package, f'Unexpected SDK source checksum for {source}')
        report.append({'package': f'@koalaui/{name}', 'version': version, 'file': file,
                       'original_sha256': edits[0][1], 'adapted_sha256': actual})
    for name, patch_name, edits in runtime_patches:
        package = ROOT/'build/arkts-cache/@koalaui'/name/version
        def hashes():
            return [checksum(package/file) for file, _, _ in edits]

        before = [original for _, original, _ in edits]
        if hashes() == before:
            apply_patch(package, patch_name)
        for (file, original, adapted), actual in zip(edits, hashes(), strict=True):
            if actual != adapted and actual not in suppressed_hashes(name, file):
                raise sdk_cache_error(package, f'Unexpected SDK source checksum for {package / file}')
            report.append({'package': f'@koalaui/{name}', 'version': version, 'file': file,
                           'original_sha256': original, 'adapted_sha256': actual})
    # These line directives are layered on the exact compatibility-patched sources.
    for name, files in suppressions.items():
        package = ROOT/'build/arkts-cache/@koalaui'/name/version
        pending = []
        for file, expected in files.items():
            source = package/file
            actual = checksum(source)
            if actual == expected['before']:
                pending.append(file)
            elif actual not in suppressed_hashes(name, file):
                raise sdk_cache_error(package, f'Unexpected SDK source checksum for {source}')
        if pending:
            if len(pending) != len(files):
                raise sdk_cache_error(package, 'The SDK package has partially applied warning suppressions')
            apply_patch(package, f'koalaui-{name}-warning-suppressions.patch')
        for file, expected in files.items():
            source = package/file
            target = expected['after']
            actual = checksum(source)
            for patch_name, after in stdlib_patches.get((name, file), ()):
                if actual == target:
                    actual = patch_file(package, file, patch_name, after)
                target = after
            if actual != target:
                raise RuntimeError(f'Unexpected patched SDK source: {source}')
            report.append({'package': f'@koalaui/{name}', 'version': version, 'file': file,
                           'original_sha256': expected['before'], 'adapted_sha256': target})
    (out/'sdk-source-compatibility.json').write_text(json.dumps(report, indent=2)+'\n')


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
    env=os.environ.copy()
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
    prepare_sdk_source_compatibility(env,out)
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
