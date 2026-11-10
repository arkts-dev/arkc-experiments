/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

import fs from 'fs';
import path from 'path';
import { execSync } from 'child_process';
import minimist from 'minimist';
import { fileURLToPath } from 'node:url';
import { stageOssNotices } from '../../../scripts/oss-notices.mjs';

// Upload via a curl config file (credentials never on the command line),
// mirroring third-party/ncnn/upload.mjs. Replaces the removed
// generic_package_upload_openlab() helper from tools/storage/openlab.
function uploadToKoalaRepo(zipPath, version, rateLimit) {
    const repo = process.env.KOALA_REPO || 'https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/';
    const url = `${repo}curl-bin/${version}/${path.basename(zipPath)}`;
    const configPath = path.join(path.dirname(zipPath), `curl-upload-${Date.now()}.conf`);
    const configLines = [
        '--silent', '--show-error', '--fail',
        '--retry 5', '--retry-all-errors', '--retry-delay 5',
        '--max-time 900',
        '--request PUT',
        '--header Content-Type: application/zip',
    ];
    if (rateLimit) configLines.push(`--limit-rate ${rateLimit}`);
    if (process.env.NEXUS_NPM_PASS) {
        configLines.push(`--header Authorization: Basic ${process.env.NEXUS_NPM_PASS}`);
    } else if (process.env.OPENLAB_USERNAME && process.env.OPENLAB_PASSWORD) {
        configLines.push(`--user ${process.env.OPENLAB_USERNAME}:${process.env.OPENLAB_PASSWORD}`);
    } else {
        console.error('Missing credentials: set OPENLAB_USERNAME/OPENLAB_PASSWORD or NEXUS_NPM_PASS');
        process.exit(1);
    }
    configLines.push(`--upload-file ${zipPath}`, `--url ${url}`);
    fs.writeFileSync(configPath, configLines.join('\n') + '\n', { mode: 0o600 });
    // The config holds raw credentials — always remove it, even when curl
    // throws (transient --fail, network drop, --max-time timeout).
    try {
        execSync(`curl --config "${configPath}"`, { stdio: 'inherit' });
    } finally {
        fs.rmSync(configPath, { force: true });
    }
    return url;
}

// Cross-platform recursive copy
function copyRecursiveSync(src, dest) {
    const stats = fs.statSync(src);
    if (stats.isDirectory()) {
        fs.mkdirSync(dest, { recursive: true });
        const items = fs.readdirSync(src);
        for (const item of items) {
            copyRecursiveSync(path.join(src, item), path.join(dest, item));
        }
    } else {
        fs.copyFileSync(src, dest);
    }
}

const args = minimist(process.argv.slice(2), {
    string: ['platform', 'arch', 'build-type', 'version', 'limit-rate'],
    boolean: ['upload', 'dry-run', 'help'],
    alias: {
        p: 'platform',
        a: 'arch',
        b: 'build-type',
        v: 'version',
        u: 'upload',
        n: 'dry-run',
        h: 'help',
        r: 'limit-rate'
    },
    default: {
        platform: 'ios',
        arch: 'arm64',
        'build-type': 'release',
        version: '8.8.0',
        upload: false,
        'dry-run': false,
        help: false,
        // Nexus upload is DPI-throttled; cap the rate so bursts don't get reset.
        'limit-rate': '50K'
    }
});

if (args.help) {
    console.log(`Usage: node package.mjs [OPTIONS]
Options:
  -p, --platform <platform>    Target platform: ios, android, linux, windows, macos, or ohos (default: ios)
  -a, --arch <arch>            Architecture: arm64, arm64-simulator, etc. (default: arm64)
  -b, --build-type <type>      Build type: release or debug (default: release)
  -v, --version <version>      Curl version (default: 8.8.0)
  -u, --upload                 Upload the zip to GitLab package registry
  -n, --dry-run                Do not create or upload zip, just show actions
  -r, --limit-rate <rate>      Curl upload rate limit (e.g. 50K); 0 disables (default: 50K)
  -h, --help                   Show this help`);
    process.exit(0);
}

const platform = args.platform;
const arch = args.arch;
const buildType = args['build-type'];
const version = args.version;
const doUpload = args.upload;
const dryRun = args['dry-run'];
const rateLimit = args['limit-rate'] && args['limit-rate'] !== '0' ? args['limit-rate'] : null;

// Validate platform
if (!['ios', 'android', 'windows', 'ohos', 'linux', 'macos'].includes(platform)) {
    console.error(`Error: Unsupported platform '${platform}'. Supported: ios, android, windows, linux, ohos, macos`);
    process.exit(1);
}

const buildName = `${buildType}-${platform}-${arch}`;
const zipFileName = `curl-${version}-${platform}-${buildType}-${arch}.zip`;

// Path to prebuilt directory
const prebuiltRoot = path.resolve('./prebuilt');
const archDir = path.join(prebuiltRoot, platform, arch);

if (!fs.existsSync(archDir)) {
    console.error(`Error: Prebuilt directory not found: ${archDir}`);
    console.error('Please run the corresponding build script first.');
    process.exit(1);
}

// Temporary directory for zip creation
const tempDir = path.join(prebuiltRoot, 'temp', buildName);
const tempArchDir = path.join(tempDir, arch);

console.log(`Packaging ${platform}/${arch} (${buildType})...`);
console.log(`  Source: ${archDir}`);
console.log(`  Zip: ${zipFileName}`);

if (dryRun) {
    console.log('Dry run: would create zip and' + (doUpload ? ' upload' : ''));
    process.exit(0);
}

// Create temporary directory and copy contents
try {
    // Clean up existing temp dir
    if (fs.existsSync(tempDir)) {
        fs.rmSync(tempDir, { recursive: true, force: true });
    }
    fs.mkdirSync(tempArchDir, { recursive: true });

    // Copy all files from archDir to tempArchDir preserving structure
    console.log(`  Copying files to temporary directory...`);
    copyRecursiveSync(archDir, tempArchDir);

    // Stage third-party origin/license docs (curl COPYING, OpenSSL LICENSE, notices)
    stageOssNotices({
        artifact: 'curl-bin',
        stageDir: tempArchDir,
        rootDir: fileURLToPath(new URL('../../..', import.meta.url)),
    });

    // Create zip from tempDir (so that the zip contains the arch directory at root)
    console.log(`  Creating zip archive...`);
    const zipPath = path.join(prebuiltRoot, zipFileName);
    execSync(`cd "${tempDir}" && zip -r "${zipPath}" .`, { stdio: 'inherit' });

    console.log(`  Zip created: ${zipPath}`);

    if (doUpload) {
        console.log(`  Uploading to OpenLab package registry${rateLimit ? ` (rate limit ${rateLimit}/s)` : ''}...`);
        try {
            const url = uploadToKoalaRepo(zipPath, version, rateLimit);
            console.log(`  Upload successful: ${url}`);
        } catch (err) {
            console.error(`  Upload failed: ${err.message}`);
            process.exit(1);
        }
    }

    // Cleanup temp directory
    fs.rmSync(tempDir, { recursive: true, force: true });
    console.log('Done.');
} catch (err) {
    console.error(`Error: ${err.message}`);
    process.exit(1);
}