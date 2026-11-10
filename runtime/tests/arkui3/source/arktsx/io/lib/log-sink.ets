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

import { LogSink, LogEvent, LOG_W } from "arktsx.log"
import { ensureDirSync } from "./fs"
import { DirectBuffer, encodeStringToDirectBuffer } from "./stream"
import { File, OpenFlags, FileMode } from "arktsx.libc"

/**
 * A LogSink that writes formatted log lines directly to a file.
 * Opens once on construction, writes each event on emit(), no buffering.
 *
 * Note: file writes happen inside the global Log mutex. On slow disks
 * this blocks all logging across all threads. Future: async dispatch.
 *
 * Usage:
 *   let sink = new FileLogSink("/var/log/app.log")
 *   Log.addSink(sink)
 */
export class FileLogSink implements LogSink {
  private file: File
  private buffer: DirectBuffer

  constructor(filePath: string) {
    let lastSep = filePath.lastIndexOf("/")
    if (lastSep > 0) {
      ensureDirSync(filePath.substring(0, lastSep))
    }
    this.file = File.open(
      filePath,
      OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_APPEND,
      FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH
    )
    // Reusable encode buffer — grows if a line exceeds it.
    this.buffer = new DirectBuffer(4096)
  }

  emit(event: LogEvent): void {
    let line = event.toString() + "\n"
    let maxBytes = line.length * 4
    if (maxBytes > this.buffer.length()) {
      this.buffer.close()
      this.buffer = new DirectBuffer(maxBytes)
    }
    let bytesWritten = encodeStringToDirectBuffer(line, this.buffer)
    if (bytesWritten > 0) {
      this.file.writePointer(this.buffer.address(), bytesWritten)
    }
  }

  flush(): void {
    // No buffering — writes are immediate.
  }
}
