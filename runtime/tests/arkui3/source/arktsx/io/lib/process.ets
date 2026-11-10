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

import { Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import { DirectBuffer } from "./stream"

export interface ExecResult {
    /** Captured stdout output from the command. */
    stdout: string
    /** Process exit code (0 = success). */
    exitCode: int
}

/*
Singleton providing access to the current process environment.

Use [Process.current()] to get the instance, then call [getEnv] to read
environment variables or [getPID] for the process ID. For launching
sub-processes, use [Process.exec] and [Process.spawn].

```ets
const graspProxy = Process.current().getEnv("GRASP_PROXY")
if (graspProxy.length > 0) {
  options.graspUrl = graspProxy
}
```

See also: [Libc], [ExecResult]
*/
export class Process {
    private static instance: Process | undefined = undefined

    static current(): Process {
        let instance = Process.instance
        if (instance === undefined) {
            instance = new Process()
            Process.instance = instance
        }
        return instance
    }

    private constructor() {
        // private constructor for singleton
    }

    getEnv(name: String): String {
        return Libc.getenv(name)
    }

    getPID(): int {
        return Libc.getpid()
    }

    getArgv(): String[] {
        // Emulated for now.
        const argv = Libc.getenv("ARKTSX_ARGUMENTS")
        if (argv.length > 0) {
            return argv.split(' ')
        }
        return []
    }

    /**
     * Execute a command via the system shell, capturing stdout.
     * @param command Shell command to execute
     * @param bufSize Optional buffer size for stdout capture (default 1MB)
     * @returns ExecResult with captured stdout and exit code
     */
    static exec(command: string, bufSize: int = 1024 * 1024): ExecResult {
        const buf = new DirectBuffer(bufSize)
        const written = new OutI32()
        const code = Libc.exec(command, buf.address(), bufSize, written)
        let output = ""
        const bytesWritten = written.get()
        if (bytesWritten > 0) {
            const used = new OutI32()
            output = buf.decodeToString(0, bytesWritten, used)
        }
        buf.close()
        const result: ExecResult = { stdout: output, exitCode: code }
        return result
    }

    /**
     * Execute a command via system() — no pipe, no stdout capture.
     * Use for background commands (ending with &) where popen's pipe would block.
     * @param command Shell command to execute
     * @returns Exit status from system()
     */
    static spawn(command: string): int {
        return Libc.spawn(command)
    }
}

export function usleep(us: int): void {
    Libc.usleep(us)
}
