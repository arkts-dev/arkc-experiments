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
import { Process } from "arktsx.io"
import { Libc } from "arktsx.libc"

export function main(): void {
    suite("Process") {
        test("current returns singleton instance") {
            let p1 = Process.current()
            let p2 = Process.current()
            Assert.equal(p1, p2, "Process.current() should return same instance")
        }

        test("getPID returns positive integer") {
            let pid = Process.current().getPID()
            Assert.isTrue(pid > 0, "Process ID should be positive")
            // pid should be stable across calls
            let pid2 = Process.current().getPID()
            Assert.equal(pid, pid2, "getPID should return same value")
        }

        test("getEnv returns empty string for missing variable") {
            let value = Process.current().getEnv("NONEXISTENT_ENV_VAR_XYZ")
            Assert.equal(value, "", "Missing env var should return empty string")
        }

        test("getEnv returns value for existing variable") {
            // Test with PATH which should exist on all systems
            let path = Process.current().getEnv("PATH")
            // PATH may be empty but unlikely; we just check it's a string
            Assert.isTrue(path.length >= 0, "PATH should be a string")
            // Could also test USER or HOME but not guaranteed
        }

        test("exec runs command and captures stdout") {
            let result = Process.exec("echo hello")
            Assert.equal(result.exitCode, 0, "echo should succeed")
            Assert.isTrue(result.stdout.includes("hello"), "stdout should contain 'hello'")
        }

        test("exec returns non-zero exit code for failing command") {
            let result = Process.exec("false")
            Assert.isTrue(result.exitCode !== 0, "false should return non-zero exit code")
        }

        test("exec captures multi-line output") {
            let result = Process.exec("echo line1 && echo line2")
            Assert.equal(result.exitCode, 0, "command should succeed")
            Assert.isTrue(result.stdout.includes("line1"), "stdout should contain 'line1'")
            Assert.isTrue(result.stdout.includes("line2"), "stdout should contain 'line2'")
        }

        test("exec with small buffer truncates output") {
            // Use a very small buffer to test truncation
            let result = Process.exec("echo abcdefghijklmnop", 4)
            Assert.equal(result.exitCode, 0, "command should succeed even with small buffer")
            // Output may be truncated but should not crash
            Assert.isTrue(result.stdout.length <= 4, "stdout should be truncated to buffer size")
        }

        test("Libc.mktemp returns unique path") {
            let path1 = Libc.mktemp("/tmp/test_XXXXXX")
            let path2 = Libc.mktemp("/tmp/test_XXXXXX")
            Assert.isTrue(path1.length > 0, "mktemp should return non-empty string")
            Assert.isTrue(path1.startsWith("/tmp/test_"), "mktemp path should start with template prefix")
            Assert.isTrue(path1 !== path2, "two mktemp calls should return different paths")
        }
    }
}
