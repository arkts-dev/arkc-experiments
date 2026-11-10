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

import { AudioPlayer, playStream } from "arktsx.audio"
import { FileStream, ReaderByteStream } from "arktsx.io"
import { Process } from "arktsx.io"
import { OpenFlags } from "arktsx.libc"
import { HttpClient } from "arktsx.http-client"

function listDevices(): void {
    const count = AudioPlayer.getDeviceCount()
    console.log(`Playback devices: ${count}`)
    for (let i = 0; i < count; i++) {
        console.log(`  [${i}] ${AudioPlayer.getDeviceName(i)}`)
    }
}

function isHttpUrl(path: string): boolean {
    return path.startsWith("http://") || path.startsWith("https://")
}

async function playFile(path: string, client: HttpClient): Promise<void> {
    console.log(`\n--- Playing: ${path} ---`)
    const stream = isHttpUrl(path)
        ? new ReaderByteStream((await client.GetBinary(path)).reader)
        : FileStream.open(path, OpenFlags.O_RDONLY)
    await playStream(stream, path)
}

export async function main(): Promise<void> {
    console.log("=== ArkTS Audio Player ===")
    listDevices()

    const argv = Process.current().getArgv()
    const client = new HttpClient()
    try {
        if (argv.length > 0) {
            for (let i = 0; i < argv.length; i++) {
                await playFile(argv[i], client)
            }
        } else {
            await playFile("/tmp/test.mp3", client)
        }
    } finally {
        client.shutdown()
    }
}
