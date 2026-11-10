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

import { AudioClient } from "arktsx.audio-client"
import { HttpClient } from "arktsx.http-client"
import { Process } from "arktsx.io"

export async function main(): Promise<void> {
    const argv = Process.current().getArgv()
    const arg = argv.length > 0 ? argv[0] : "/tmp/test.mp3"
    const isUrl = arg.startsWith("http://") || arg.startsWith("https://")

    const client = new AudioClient(isUrl ? new HttpClient() : undefined)
    client.onPositionChange = (pos: number): void => {
        const dur = client.duration > 0 ? client.duration.toFixed(1) : "?"
        console.log(`  ${pos.toFixed(1)}s / ${dur}s`)
    }

    await client.play(arg)
    client.close()
}
