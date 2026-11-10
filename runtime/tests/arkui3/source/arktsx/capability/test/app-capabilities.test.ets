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

import { Assert, suite, test } from "@koalaui/harness"
import { ensureDirSync, writeFileSync } from "arktsx.io"
import { AppCapabilities, CapabilityRecord, ExtensionHost } from "../lib/index"

/**
 * What an app has taught itself, kept under a storage directory it names.
 *
 * The claim these tests hold the store to is the one the whole design rests on:
 * **a capability outlives the process that acquired it** — it is written down
 * before it is used, and the next launch gets it back with no model and no
 * compiler in the loop. The second `AppCapabilities` below *is* the second
 * launch; the only code between the two is a file read and a linker.
 *
 * The directory is the caller's, which is the point of it being a parameter —
 * so these run against a directory of their own rather than an app's, exactly
 * as an app would hand it `getStorageDirectory(appName)`. Installing is
 * idempotent — the same source hashes to the same record name — so re-running
 * these tests re-installs rather than accumulating.
 */

const APP = "AppCapabilitiesTest"

/** The root these tests keep their stores under. */
const TEST_ROOT = "/tmp/arktsx-capability-app"

/** The smallest source that is worth keeping: one function, no authority. */
const CLAMP = `module appclamp

fn clamp(x: i32, lo: i32, hi: i32) -> i32 {
  if x < lo { return lo }
  if x > hi { return hi }
  return x
}
`

/** A second, independent capability — so breaking one cannot hide the other. */
const TRIPLE = `module apptriple

fn triple(x: i32) -> i32 {
  return x * 3
}
`

/** A source with no functions at all: the compiler refuses it, so nothing is stored. */
const EMPTY = `module appempty
`

/**
 * One function taking every parameter kind the ABI has a spelling for. The
 * sampler picks its arguments from these declared types, and the interesting
 * ones are the non-`i32` branches: a `bool` is an `i32` at the ABI level (passed
 * 1, not a boxed `true`), a `string` crosses as `std.core.String`, and `f64` and
 * `i64` are the two widths `int` is not.
 */
const TYPED = `module apptyped

fn blend(ratio: f64, count: i64, label: string, flag: bool) -> i64 {
  return count
}
`

/** One app's store directory. Passed in, so no ambient context is needed. */
function capabilitiesDir(): string {
    return TEST_ROOT + "/" + APP
}

/**
 * A second, private store directory, for the tests that hand-write files a real
 * install would never produce. They get their own root so that nothing they
 * write can change what the tests above see.
 */
const FORMAT_APP = "AppCapabilitiesFormatTest"

function formatDir(): string {
    return TEST_ROOT + "/" + FORMAT_APP
}

function freshApp(directory: string): AppCapabilities {
    return new AppCapabilities(directory, ExtensionHost.sealed())
}

/** A named record's problem line, or empty when it is not listed. */
function problemOf(app: AppCapabilities, name: string): string {
    for (const record of app.records()) {
        if (record.name === name) {
            return record.problem
        }
    }
    return ""
}

function keyOfName(records: CapabilityRecord[], name: string): int {
    for (const record of records) {
        if (record.name === name) {
            return record.key
        }
    }
    return -1
}

export function main(): void {
    suite("app capabilities") {
        test("installing a source makes it a feature of the app") {
            const app = freshApp(capabilitiesDir())
            const record = app.install(CLAMP)

            Assert.equal(record.name, "appclamp")
            Assert.isTrue(record.available())
            Assert.equal(record.functions.length, 1)
            Assert.equal(record.functions[0], "clamp")
            Assert.isTrue(app.has("appclamp"))
            // The app can *call* it, which is the difference between a stored
            // artifact and a capability.
            Assert.equal(app.tryInvoke("appclamp"), "clamp(3, 3, 3) = 3")
        }

        test("a restart brings it back with no model and no compiler") {
            // The first "launch": install and walk away.
            const first = freshApp(capabilitiesDir())
            first.install(TRIPLE)
            Assert.equal(first.tryInvoke("apptriple"), "triple(3) = 9")

            // The second: nothing but the store and the bytecode beside it.
            const second = freshApp(capabilitiesDir())
            Assert.isTrue(second.has("apptriple"))
            let named = false
            for (const record of second.records()) {
                if (record.name === "apptriple") {
                    named = true
                    Assert.isTrue(record.available())
                }
            }
            Assert.isTrue(named)
            Assert.equal(second.tryInvoke("apptriple"), "triple(3) = 9")
        }

        test("a feature that will not load is reported, not dropped") {
            const app = freshApp(capabilitiesDir())
            app.install(CLAMP)
            // A bytecode file that is not bytecode. The source is still there, so
            // the app knows the feature exists and can say why it is unusable —
            // and the bytecode is refused before it is linked, not after: what is
            // on disk no longer matches the digest recorded beside the source.
            writeFileSync(app.directoryPath() + "/appclamp.abc", "not bytecode")

            const restarted = freshApp(capabilitiesDir())
            Assert.isFalse(restarted.has("appclamp"))
            let problem = ""
            for (const record of restarted.records()) {
                if (record.name === "appclamp") {
                    problem = record.problem
                }
            }
            Assert.isTrue(problem.length > 0)

            // And installing it again repairs it — the upgrade path is the same
            // operation as the install.
            restarted.install(CLAMP)
            Assert.equal(restarted.tryInvoke("appclamp"), "clamp(3, 3, 3) = 3")
        }

        test("bytecode that does not match its recorded digest is refused") {
            const directory = formatDir()
            const app = freshApp(directory)
            app.install(TRIPLE)
            // Replace the bytecode without replacing the digest: what a truncated
            // write, a partial copy or a swapped file looks like. The `.abc` is
            // linked, not compiled, so nothing else in the pipeline would notice.
            writeFileSync(directory + "/apptriple.abc", "not bytecode")

            const restarted = freshApp(directory)
            Assert.isFalse(restarted.has("apptriple"))
            Assert.isTrue(problemOf(restarted, "apptriple").length > 0)
        }

        test("bytecode with no recorded digest is refused rather than trusted") {
            const directory = formatDir()
            // A store written before digests existed, assembled by hand so that
            // nothing has recorded a digest for it.
            ensureDirSync(directory)
            writeFileSync(directory + "/appnodigest.cap", CLAMP)
            writeFileSync(directory + "/appnodigest.abc", "not bytecode")
            writeFileSync(directory + "/catalog.txt", "appnodigest\n")

            const app = freshApp(directory)
            Assert.isFalse(app.has("appnodigest"))
            Assert.isTrue(problemOf(app, "appnodigest").length > 0)
        }

        test("a source the compiler refuses is not written down") {
            const app = freshApp(capabilitiesDir())
            let refused = ""
            try {
                app.install(EMPTY)
            } catch (error) {
                refused = `${error}`
            }
            Assert.isTrue(refused.length > 0)
            Assert.isFalse(app.has("appempty"))
            for (const record of app.records()) {
                Assert.isTrue(record.name !== "appempty")
            }
        }

        test("a call is built from the declared parameter types") {
            const app = freshApp(capabilitiesDir())
            app.install(TYPED)
            // Every branch of the sampler at once: a double, a long, a string and
            // a boolean, each passed something its declared type accepts.
            Assert.equal(app.tryInvoke("apptyped"), "blend(2.5, 3, \"x\", true) = 3")
        }

        test("installing the same source twice is one feature, not two") {
            const app = freshApp(capabilitiesDir())
            const first = app.install(CLAMP)
            const second = app.install(CLAMP)
            // Idempotent by construction — the record name hashes the source — so
            // the second install must not link a second copy.
            Assert.equal(first.key, second.key)
            Assert.equal(first.name, second.name)
            let count = 0
            for (const record of app.records()) {
                if (record.name === "appclamp") {
                    count = count + 1
                }
            }
            Assert.equal(count, 1)
        }

        test("a feature's row key never moves when the list changes") {
            const app = freshApp(capabilitiesDir())
            const before = keyOfName(app.records(), "appclamp")
            app.install(TRIPLE)
            app.install(TYPED)
            // Rows are reconciled by key, so a surviving feature's key has to be
            // the same after the list around it grew.
            Assert.equal(keyOfName(app.records(), "appclamp"), before)
        }
    }
}
