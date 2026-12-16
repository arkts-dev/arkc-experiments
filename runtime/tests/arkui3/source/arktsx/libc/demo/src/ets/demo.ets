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

import { Libc, File, Stdio, Dir, FileStat } from "arktsx.libc"

export function main(): void {
    console.log("libc demo started")

    // Demonstrate error handling
    console.log("Current errno:", Libc.errno())
    console.log("Error message for errno 2:", Libc.strerror(2))

    // Demonstrate process API
    console.log("Process ID:", Libc.getpid())
    let path = Libc.getenv("PATH")
    console.log("PATH environment variable length:", path.length)
    if (path.length > 0) {
        let preview = path.length > 100 ? path.substring(0, 100) : path
        console.log("PATH preview:", preview)
    }
    let missing = Libc.getenv("NONEXISTENT_ENV_VAR_DEMO")
    console.log("Missing env var length:", missing.length)

    // Demonstrate file reading
    let file = File.open("demo/src/ets/demo.ets", 0, 0) // O_RDONLY
    if (file.getFd() != -1) {
        let buffer = new ArrayBuffer(1024)
        let bytesRead = file.read(buffer, 1024)
        console.log(`Read ${bytesRead} bytes from demo file`)
        // Print first 50 characters
        let preview = ""
        const limit = bytesRead < 50 ? bytesRead.toInt() : 50
        for (let i = 0; i < limit; i++) {
            preview += String.fromCharCode(new Uint8Array(buffer)[i].toInt())
        }
        console.log("Preview:", preview)
        // Demonstrate new DataClass-based stat() method
        console.log("Testing new FileStat DataClass API:")
        let stat = file.stat()
        if (stat.ino > 0) {
            console.log(`  File size: ${stat.size} bytes`)
            console.log(`  Modified: ${new Date(stat.mtime * 1000)}`)
            console.log(`  Permissions: 0o${stat.mode.toString(8)}`)
            console.log(`  Owner: ${stat.uid}:${stat.gid}`)
            console.log(`  Inode: ${stat.ino}, Device: ${stat.dev}`)
        } else {
            console.log("  stat() failed (returned zeros)")
        }
        file.close()
    } else {
        console.log("Failed to open demo file")
    }

    // Demonstrate stdio
    let stream = Stdio.fopen("demo/src/ets/demo.ets", "r")
    // @SuppressWarnings("implicit-truthiness")
    if (stream) {
        let buffer = new ArrayBuffer(100)
        let items = stream.fread(buffer, 1, 100)
        console.log(`Stdio read ${items} items`)
        stream.fclose()
    }

    // Demonstrate directory listing
    let dir = Dir.opendir(".")
    // @SuppressWarnings("implicit-truthiness")
    if (dir) {
        console.log("Directory entries:")
        let count = 0
        while (true) {
            let entry = dir.readdir()
            if (entry.length == 0) break
            console.log("  ", entry)
            count++
            if (count > 5) break // limit output
        }
        dir.closedir()
    }

    console.log("libc demo completed")
}
