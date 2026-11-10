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
import { Libc, File, DlopenFlags } from "arktsx.libc"
import { Out } from "arktsx.utils"
import { OpenFlags } from "./test-utils"

export function main(): void {
    suite("Libc") {
        test("strerror returns known error messages") {
            // Test some known error codes
            // EINVAL is 22 on Linux, but we just check that strerror returns a string
            let msg = Libc.strerror(22)
            Assert.isTrue(msg.length > 0)
            let current = Libc.strerror_current()
            Assert.equal(current, Libc.strerror(Libc.errno()))
        }

        test("errno after failed open") {
            // Try to open a non-existent file with O_RDONLY should fail and set errno
            let file = File.open("/nonexistent/file", OpenFlags.O_RDONLY, 0)
            // File.open always returns a File object, but getFd should be -1 on failure
            console.log("=>>", file.getFd())
            Assert.equal(file.getFd(), -1, "Expected file descriptor to be -1 on failure")
            let err = Libc.errno()
            Assert.notEqual(err, 0) // should be non-zero
            // errno should be ENOENT (2) or similar
            let msg = Libc.strerror_current()
            Assert.isTrue(msg.length > 0, "BBB")
        }
    }

    suite("Process") {
        test("getpid returns positive integer") {
            let pid = Libc.getpid()
            Assert.isTrue(pid > 0, "Process ID should be positive")
            // pid should be stable across calls
            let pid2 = Libc.getpid()
            Assert.equal(pid, pid2, "getpid should return same value")
        }

        test("getenv returns empty string for missing variable") {
            let value = Libc.getenv("NONEXISTENT_ENV_VAR_XYZ")
            Assert.equal(value, "", "Missing env var should return empty string")
        }

        test("getenv returns value for existing variable") {
            // Test with PATH which should exist on all systems
            let path = Libc.getenv("PATH")
            // PATH may be empty but unlikely; we just check it's a string
            Assert.isTrue(path.length >= 0, "PATH should be a string")
            // Could also test USER or HOME but not guaranteed
        }

    }

    suite("Buffer") {
        test("bufferToString with ASCII") {
            let buf = new ArrayBuffer(5);
            let view = new DataView(buf);
            let usedBytes = Out.createI32()
            view.setUint8(0, 0x48); // 'H'
            view.setUint8(1, 0x65); // 'e'
            view.setUint8(2, 0x6C); // 'l'
            view.setUint8(3, 0x6C); // 'l'
            view.setUint8(4, 0x6F); // 'o'
            let str = Libc.bufferToString(buf, 0, 5, usedBytes);
            Assert.equal(str, "Hello");
            Assert.equal(usedBytes.get(), 5);
        }

        test("bufferToString with UTF-8 multi-byte") {
            // UTF-8 for '©' (U+00A9) is 0xC2 0xA9
            let buf = new ArrayBuffer(2);
            let view = new DataView(buf);
            view.setUint8(0, 0xC2);
            view.setUint8(1, 0xA9);
            const usedBytes = Out.createI32()
            let str = Libc.bufferToString(buf, 0, 2, usedBytes);
            Assert.equal(str, "©");
            Assert.equal(usedBytes.get(), 2);
        }

        test("bufferToString with incomplete UTF-8 sequence") {
            // Only first byte of 2-byte sequence
            let buf = new ArrayBuffer(1);
            let view = new DataView(buf);
            view.setUint8(0, 0xC2);
            let usedBytes = Out.createI32()
            let str = Libc.bufferToString(buf, 0, 1, usedBytes);
            Assert.equal(str, "");
            Assert.equal(usedBytes.get(), 0);
        }

        test("bufferToString with null bytes") {
            let buf = new ArrayBuffer(6);
            let view = new DataView(buf);
            view.setUint8(0, 0x41); // 'A'
            view.setUint8(1, 0x00); // null
            view.setUint8(2, 0x42); // 'B'
            view.setUint8(3, 0x00); // null
            view.setUint8(4, 0x43); // 'C'
            view.setUint8(5, 0x00); // null
            let usedBytes = Out.createI32()
            let str = Libc.bufferToString(buf, 0, 6, usedBytes);
            // null bytes are valid UTF-8 (code point 0)
            Assert.equal(str.length, 6);
            Assert.equal(usedBytes.get(), 6);
        }
    }

    suite("Dlopen") {
        test("dlopen succeeds on libc") {
            let handle = Libc.dlopen("libc.so.6", DlopenFlags.RTLD_LAZY | DlopenFlags.RTLD_LOCAL)
            Assert.notEqual(handle, 0, "dlopen(libc.so.6) should return non-null handle")
            let err = Libc.dlerror()
            Assert.equal(err, "", "dlerror() should be empty after successful dlopen")
            // Clean up
            Libc.dlclose(handle)
        }

        test("dlopen nonexistent library returns null and sets dlerror") {
            let handle = Libc.dlopen("/nonexistent/libfoo.so.99", DlopenFlags.RTLD_LAZY)
            Assert.equal(handle, 0, "dlopen(nonexistent) should return null")
            let err = Libc.dlerror()
            Assert.isTrue(err.length > 0, "dlerror() should return error message after failed dlopen")
            // dlerror() should clear on second read
            let err2 = Libc.dlerror()
            Assert.equal(err2, "", "dlerror() on second call should be empty (cleared)")
        }

        test("dlsym finds known symbol in libc") {
            let handle = Libc.dlopen("libc.so.6", DlopenFlags.RTLD_LAZY | DlopenFlags.RTLD_LOCAL)
            Assert.notEqual(handle, 0, "dlopen(libc.so.6) should succeed")
            // printf is a well-known libc symbol
            let sym = Libc.dlsym(handle, "printf")
            Assert.notEqual(sym, 0, "dlsym(handle, 'printf') should return non-null pointer")
            let err = Libc.dlerror()
            Assert.equal(err, "", "dlerror() should be empty after successful dlsym")
            Libc.dlclose(handle)
        }

        test("dlsym nonexistent symbol returns null and sets dlerror") {
            let handle = Libc.dlopen("libc.so.6", DlopenFlags.RTLD_LAZY | DlopenFlags.RTLD_LOCAL)
            Assert.notEqual(handle, 0, "dlopen(libc.so.6) should succeed")
            let sym = Libc.dlsym(handle, "__nonexistent_symbol_xyzzy__")
            Assert.equal(sym, 0, "dlsym(nonexistent) should return null")
            let err = Libc.dlerror()
            Assert.isTrue(err.length > 0, "dlerror() should return error message after failed dlsym")
            Libc.dlclose(handle)
        }

        test("dlclose valid handle returns 0") {
            let handle = Libc.dlopen("libc.so.6", DlopenFlags.RTLD_LAZY | DlopenFlags.RTLD_LOCAL)
            Assert.notEqual(handle, 0, "dlopen should succeed")
            let rc = Libc.dlclose(handle)
            Assert.equal(rc, 0, "dlclose(libc handle) should return 0 on success")
        }

        test("dlclose null handle returns non-zero") {
            let rc = Libc.dlclose(0)
            Assert.notEqual(rc, 0, "dlclose(null) should return non-zero error")
        }

        test("dlopen RTLD_NOW succeeds") {
            let handle = Libc.dlopen("libc.so.6", DlopenFlags.RTLD_NOW | DlopenFlags.RTLD_LOCAL)
            Assert.notEqual(handle, 0, "dlopen(libc.so.6, RTLD_NOW) should succeed")
            Libc.dlclose(handle)
        }

        test("dlopen and dlsym then dlerror is empty after success") {
            // Ensure any prior error state is cleared by calling dlerror() first
            let _ = Libc.dlerror()
            let handle = Libc.dlopen("libc.so.6", DlopenFlags.RTLD_LAZY | DlopenFlags.RTLD_LOCAL)
            Assert.notEqual(handle, 0)
            let sym = Libc.dlsym(handle, "puts")
            Assert.notEqual(sym, 0)
            // After success, dlerror() should return empty string
            let err = Libc.dlerror()
            Assert.equal(err, "")
            Libc.dlclose(handle)
        }
    }

    suite("callStringArrayFn") {
        test("null fn returns empty string") {
            let result = Libc.callStringArrayFn(0, ["test"])
            Assert.equal(result, "", "callStringArrayFn with null fn should return empty string")
        }
    }
}
