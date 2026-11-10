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

import { Assert, suite, test } from "@koalaui/harness"
import { FileLogSink } from "arktsx.io"
import { LogLevel, LogEvent } from "arktsx.log"
import { existsSync, readFileSync } from "arktsx.io"
import { File, OpenFlags } from "arktsx.libc"

export function main(): void {
    let testPath = "test/resources/log-sink-test.log"

    // Clean up from previous runs.
    if (existsSync(testPath)) {
        File.open(testPath, OpenFlags.O_WRONLY | OpenFlags.O_TRUNC, 0o644).close()
    }

    suite("FileLogSink") {
        test("writes events to file") {
            let sink = new FileLogSink(testPath)
            sink.emit(new LogEvent(LogLevel.INFO, "Test", "hello file", "f", 1, 1000, 0))

            Assert.isTrue(existsSync(testPath), "File should exist after emit")
            let content = readFileSync(testPath)
            Assert.isTrue(content.includes("hello file"), "Should contain the log message")
            Assert.isTrue(content.includes("Test"), "Should contain the tag")
        }

        test("appends multiple events") {
            let sink = new FileLogSink(testPath)
            sink.emit(new LogEvent(LogLevel.INFO, "T", "first", "f", 1, 1000, 0))
            sink.emit(new LogEvent(LogLevel.WARN, "T", "second", "f", 2, 2000, 0))

            let content = readFileSync(testPath)
            Assert.isTrue(content.includes("first"), "Should contain first message")
            Assert.isTrue(content.includes("second"), "Should contain second message")
        }

        test("creates parent directories") {
            let nestedPath = "test/resources/nested/sub/log.log"
            let sink = new FileLogSink(nestedPath)
            sink.emit(new LogEvent(LogLevel.INFO, "T", "nested", "f", 1, 1000, 0))

            Assert.isTrue(existsSync(nestedPath), "File should exist in nested directory")
        }
    }
}
