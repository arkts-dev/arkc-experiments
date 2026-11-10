'use strict';

const fs = require('fs');
const path = require('path');

/**
 * Resolve the ArkUI3 SDK root directory.
 *
 * Lookup order:
 *   1. ARKUI3_SDK_ROOT environment variable.
 *   2. Parent (`..`) of the directory of the first `arkui3` executable
 *      found on PATH (expects the `<SDK_ROOT>/bin/arkui3` layout).
 *   3. Throw.
 */
function resolveSdkRoot() {
    if (process.env.ARKUI3_SDK_ROOT) {
        return path.resolve(process.env.ARKUI3_SDK_ROOT);
    }

    const arkui3 = findOnPath('arkui3');
    if (arkui3) {
        return path.resolve(path.dirname(arkui3), '..');
    }

    throw new Error(
        'Could not locate the ArkUI3 SDK: set ARKUI3_SDK_ROOT or ensure the ' +
        '`arkui3` executable is reachable via PATH.'
    );
}

/**
 * First PATH entry that contains an executable named `name`, or null.
 * On Windows, PATHEXT extensions are tried in order.
 */
function findOnPath(name) {
    const sep = process.platform === 'win32' ? ';' : ':';
    const exts = process.platform === 'win32'
        ? (process.env.PATHEXT || '.EXE').split(sep)
        : [''];
    const dirs = (process.env.PATH || '').split(sep);
    for (const dir of dirs) {
        if (!dir) continue;
        for (const ext of exts) {
            const candidate = path.join(dir, name + ext);
            try {
                if (fs.statSync(candidate).isFile()) return candidate;
            } catch {
                /* missing entry — keep scanning */
            }
        }
    }
    return null;
}

const sdkRoot = resolveSdkRoot();

// ohos-plugin may live at the SDK root (mirroring android-plugin) or nested
// under arktsx/sdk (the in-tree source layout). Use the first that exists.
const ohosPlugin = path.join(sdkRoot, 'node_modules/@arkts/ohos-plugin');

if (!fs.existsSync(ohosPlugin)) {
    throw new Error(
        `ArkUI3 ohos-plugin not found under SDK root "${sdkRoot}"`
    );
}

module.exports = require(ohosPlugin);
