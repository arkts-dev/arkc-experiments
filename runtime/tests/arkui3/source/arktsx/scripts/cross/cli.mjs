/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import minimist from 'minimist';
import { generateCrossFile } from './index.mjs';
import {
    CrossError, PLATFORM_NAMES, platformArches, hostArch, ANDROID_API_DEFAULT,
    TOOLCHAINS, WINDOWS_TOOLCHAINS,
} from './targets.mjs';

/**
 * CLI entry point. Diagnostics go to stderr; the absolute path of the generated
 * file is the only thing printed to stdout, so callers can capture it:
 *
 *     CROSS_FILE=$(node scripts/generate-cross.mjs --platform ohos --output .)
 */
export function runCli(argv = process.argv.slice(2)) {
    const args = minimist(argv, {
        string: ['platform', 'arch', 'api', 'toolchain', 'output'],
        boolean: ['help'],
        alias: { h: 'help' },
    });

    if (args.help) {
        usage((text) => console.log(text));
        process.exit(0);
    }
    if (!args.platform) {
        usage();
        process.exit(1);
    }

    try {
        const file = generateCrossFile({
            platform: args.platform,
            arch: args.arch,
            api: args.api === undefined ? undefined : Number(args.api),
            toolchain: args.toolchain,
            output: args.output,
        });
        console.log(file.path);
    } catch (err) {
        if (!(err instanceof CrossError)) {
            throw err;
        }
        console.error(`ERROR: ${err.message}`);
        if (err.hint) {
            console.error(err.hint);
        }
        process.exit(1);
    }
}

/** Diagnostic copy of the usage text; `--help` prints it to stdout instead. */
function usage(log = console.error) {
    const arches = PLATFORM_NAMES
        .map((platform) => `                       ${platform.padEnd(22)} ${platformArches(platform).join(' | ')}`)
        .join('\n');

    log(`Usage: generate-cross.mjs --platform <name> [options]

Generates a meson machine file for one target and prints its path to stdout.

Options:
  --platform <name>    ${PLATFORM_NAMES.join(' | ')}
  --arch <arch>        per platform; linux defaults to this host's arch (${hostArch()}), the rest
                       to the first listed:
${arches}
  --api <level>        Android only: NDK API level (default ${ANDROID_API_DEFAULT})
  --toolchain <name>   darwin-* only: ${[...TOOLCHAINS].join(' | ')} (default auto — Apple clang on
                       macOS, osxcross elsewhere, and osxcross has no iOS wrappers)
                       windows only: ${[...WINDOWS_TOOLCHAINS].join(' | ')} (default auto = mingw,
                       which is what the compile:native:windows-x64 scripts pass to meson)
  --output <dir>       directory to write the file into (default: current directory)
  -h, --help           show this help

The generated file is a cross file, except for a linux target on this host's own
architecture, which gets a native file (pass it to meson as --native-file).

[host_machine] follows meson's names: darwin is the system for every Apple target
and the subsystem (macos | ios | ios-simulator) says which one. Other platforms
carry their system name as the subsystem, as meson's own detection does.

File names: android-arm64.ini, android-x64.ini, ohos-arm64.ini, ohos-arm32.ini,
linux-x64.ini, linux-arm64.ini, macos-arm64.ini, macos-x64.ini, ios-arm64.ini,
ios-simulator-arm64.ini, ios-simulator-x64.ini, wasm.ini, windows-x64.ini,
windows-clang-x64.ini.

Toolchain discovery:
  linux:   <triplet>-gcc on PATH, e.g. aarch64-linux-gnu-gcc
  android: NDK_HOME, ANDROID_NDK_ROOT, ANDROID_NDK, or <ANDROID_HOME>/ndk/<version>
  ohos:    OHOS_NDK, else the SDK pinned by oh-tool (.ohconf.json)
  darwin:  <osxcross>/target/bin on PATH (or OSXCROSS_BIN), or Apple clang on macOS
  wasm:    emcc/em++/emar on PATH, or EMSDK on Windows
  windows: x86_64-w64-mingw32-gcc on PATH (mingw), or WINCRT_HOME for the CRT and
           LLVM_HOME or PATH for the driver (clang-cl)

Exits non-zero with nothing on stdout when the toolchain cannot be found.`);
}
