#!/usr/bin/env node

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

/**
 * stage-packages.mjs — copy a package's host prebuilt libraries into the flat
 * `arktsx/.packages/` directory the test and headless runners preload from.
 *
 *     node ../scripts/stage-packages.mjs .
 *
 * Called by every native package's `copy` script, so the packages do not have
 * to know how a host target id is spelled or that build-native installs to
 * `prebuilts/<target>/` rather than `build/`. Only the libraries the package's
 * `hook/build.yml` declares for this host — linux-x64, darwin-macos-arm64,
 * windows-x64 — are copied; cross artifacts are not (they cannot be loaded
 * here), and neither is anything the hook does not promise.
 *
 * Graphics is the one exception: its desktop builds install both the normal
 * module and a headless variant (see its meson.build), and the runners need
 * the headless one — `prebuilts/<target>/headless/libGraphicsNativeModule.so`
 * is what `copy` stages, never the root one. The hook declares both, so the
 * source directory selects between them.
 *
 * `.packages` is flat and shared by every package, so a filename has one
 * owner: `.stage-packages.json` records which package staged each library and
 * a second package claiming the same name is refused instead of silently
 * shadowing the first.
 *
 * Files are copied rather than symlinked so that removing a package's build
 * directory cannot leave a runner holding a dangling link.
 */

import fs from 'node:fs';
import path from 'node:path';

import { hostPlatform, hostArch, idFor } from './generate-cross.mjs';

/** The one package that stages a variant instead of its installed root. */
const HEADLESS_GRAPHICS = { package: 'graphics', subdir: 'headless' };

/** Owner manifest inside `.packages`, so collisions survive across runs. */
const MANIFEST = '.stage-packages.json';

function fail(message) {
    console.error(`ERROR: ${message}`);
    process.exit(1);
}

/**
 * The library paths the package's hook declares, read without a YAML parser:
 * every declaration is a `path:` line (see hook/build.yml). Reading the file
 * rather than staging whatever sits in the directory keeps `.packages` to
 * exactly the assets the package promises.
 */
function declaredLibraries(projectDir) {
    const hookFile = path.join(projectDir, 'hook', 'build.yml');
    if (!fs.existsSync(hookFile)) {
        fail(`${path.basename(projectDir)}: no hook/build.yml — native packages declare their prebuilts there`);
    }
    const declared = fs.readFileSync(hookFile, 'utf8')
        .split('\n')
        .map((line) => /^\s*path:\s*(\S+)\s*$/.exec(line))
        .filter((match) => match !== null)
        .map((match) => match[1]);
    if (declared.length === 0) {
        fail(`${path.basename(projectDir)}: hook/build.yml declares no code_assets paths`);
    }
    return declared;
}

function readManifest(manifestFile) {
    try {
        return JSON.parse(fs.readFileSync(manifestFile, 'utf8'));
    } catch {
        return {};
    }
}

function main() {
    const project = process.argv[2];
    if (!project) {
        fail('no package directory given. Usage: stage-packages.mjs <package dir>');
    }
    const projectDir = path.resolve(project);
    if (!fs.existsSync(projectDir) || !fs.statSync(projectDir).isDirectory()) {
        fail(`no such package directory: ${projectDir}`);
    }

    const platform = hostPlatform();
    const arch = hostArch();
    if (!platform || !arch) {
        fail(`unsupported host ${process.platform}/${process.arch}; nothing can be staged.`);
    }
    const target = idFor({ platform, arch });

    const packageName = path.basename(projectDir);
    const subdir = packageName === HEADLESS_GRAPHICS.package ? HEADLESS_GRAPHICS.subdir : '';
    const sourceDir = path.join(projectDir, 'prebuilts', target, subdir);
    if (!fs.existsSync(sourceDir)) {
        fail(`${packageName}: no ${target} prebuilts at ${path.relative(process.cwd(), sourceDir) || sourceDir} — `
            + `build them first: npm run compile:native -C arktsx/${packageName}`);
    }

    // Only the hook's declarations whose install directory is the one this run
    // stages from: on graphics that is the headless variant, never the root.
    const libraries = [...new Set(declaredLibraries(projectDir)
        .map((relative) => path.resolve(projectDir, relative))
        .filter((absolute) => path.dirname(absolute) === sourceDir)
        .map((absolute) => path.basename(absolute)))];
    if (libraries.length === 0) {
        fail(`${packageName}: hook/build.yml declares no library under `
            + `${path.relative(process.cwd(), sourceDir) || sourceDir}`);
    }

    // Every package lives directly under arktsx/, whose .packages is the flat
    // directory the runners preload from.
    const packagesDir = path.resolve(projectDir, '..', '.packages');
    fs.mkdirSync(packagesDir, { recursive: true });
    const manifestFile = path.join(packagesDir, MANIFEST);
    const manifest = readManifest(manifestFile);
    // A file that is gone (package dropped the asset, `clean` removed it) no
    // longer owns its name.
    for (const name of Object.keys(manifest)) {
        if (!fs.existsSync(path.join(packagesDir, name))) {
            delete manifest[name];
        }
    }

    for (const name of libraries) {
        const source = path.join(sourceDir, name);
        if (!fs.existsSync(source)) {
            fail(`${packageName}: hook/build.yml declares ${name}, but there is no `
                + `${path.relative(process.cwd(), source)} — build it first: `
                + `npm run compile:native -C arktsx/${packageName}`);
        }
        const owner = manifest[name];
        if (owner !== undefined && owner !== packageName) {
            fail(`collision: ${name} is already staged by ${owner}; two packages cannot `
                + `claim one module name in arktsx/.packages`);
        }
        const destination = path.join(packagesDir, name);
        // Unlink first: writing through a symlink left by an earlier `lnr`
        // would land on its target instead of replacing the entry.
        fs.rmSync(destination, { force: true });
        fs.copyFileSync(source, destination);
        manifest[name] = packageName;
        console.log(`  ${name} -> ${path.relative(process.cwd(), destination)}`);
    }
    fs.writeFileSync(manifestFile, `${JSON.stringify(manifest, null, 2)}\n`);
    console.log(`Staged ${libraries.length} library(ies) for ${target} into arktsx/.packages`);
}

main();
