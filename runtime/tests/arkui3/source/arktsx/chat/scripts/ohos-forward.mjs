#!/usr/bin/env node
/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
 * Ensure the USB reverse port forwards an OHOS app needs are in place.
 *
 * The device reaches the host only through `hdc rport`: the app's stored
 * `mcpProxy`/`graspProxy` are `127.0.0.1:<port>` on the *device*, which hdc maps
 * to the host's port. Those forwards do not survive everything — re-plugging the
 * cable, a device re-enumeration, an hdc server restart — and when one is missing
 * the app simply reports "Not connected" while everything on the host looks
 * healthy. Re-establish the forwards before launching the app.
 *
 * Idempotent: existing forwards are left alone.
 *
 *   node scripts/ohos-forward.mjs [port ...]      # 4001 4002 (+ any extra given)
 *   OHOS_FORWARD_PORTS=4000 node scripts/ohos-forward.mjs    # adds 4000
 */
import { execFileSync } from 'child_process';
import { existsSync, readdirSync } from 'fs';
import { homedir } from 'os';
import { join } from 'path';

/**
 * The ports the app cannot work without: grasp (4001) and smarty (4002).
 * Always forwarded, whatever else is asked for — an override that *replaced*
 * this set (e.g. `OHOS_FORWARD_PORTS=4000,4001`, for an extra service) left
 * smarty unreachable and the app reported "Not connected" with the host looking
 * perfectly healthy.
 */
const REQUIRED_PORTS = [4001, 4002];

/** hdc, from the environment, the PATH, or the usual SDK layouts. */
function findHdc() {
    if (process.env.HDC && existsSync(process.env.HDC)) return process.env.HDC;

    const candidates = [];
    const sdkRoot = process.env.OHOS_SDK_HOME || process.env.OHOS_SDK || join(homedir(), 'ohos-sdk');
    if (existsSync(sdkRoot)) {
        for (const version of readdirSync(sdkRoot)) {
            candidates.push(join(sdkRoot, version, 'toolchains', 'hdc'));
        }
    }
    for (const candidate of candidates) {
        if (existsSync(candidate)) return candidate;
    }
    return 'hdc';   // last resort: whatever is on PATH
}

function run(hdc, args) {
    return execFileSync(hdc, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
}

const hdc = findHdc();
const requested = (process.env.OHOS_FORWARD_PORTS
    ? process.env.OHOS_FORWARD_PORTS.split(',').map((p) => Number(p.trim()))
    : process.argv.slice(2).map(Number).filter((p) => p > 0)
).filter((p) => p > 0);
// The required ports come first and cannot be dropped; anything asked for is
// added to them, so a run for another service still leaves the app connected.
const wanted = [...new Set([...REQUIRED_PORTS, ...requested])];

let listed = '';
try {
    listed = run(hdc, ['fport', 'ls']);
} catch (error) {
    console.error(`ohos-forward: cannot run hdc (${hdc} fport ls): ${error.message}`);
    process.exit(1);
}

if (!listed.trim()) {
    console.error(`ohos-forward: no device connected (hdc ${hdc} reports no forwards)`);
    process.exit(1);
}

let added = 0;
for (const port of wanted) {
    const line = listed.split('\n').find((l) => l.includes(`tcp:${port} tcp:${port}`));
    if (line) {
        console.error(`ohos-forward: ${port} already forwarded`);
        continue;
    }
    try {
        run(hdc, ['rport', `tcp:${port}`, `tcp:${port}`]);
        console.error(`ohos-forward: ${port} forwarded${port === 4002 ? ' (smarty)' : port === 4001 ? ' (grasp)' : ''}`);
        added++;
    } catch (error) {
        console.error(`ohos-forward: could not forward ${port}: ${error.message.trim().split('\n')[0]}`);
        process.exitCode = 1;
    }
}

console.error(`ohos-forward: ${wanted.length} port(s) checked, ${added} added`);
