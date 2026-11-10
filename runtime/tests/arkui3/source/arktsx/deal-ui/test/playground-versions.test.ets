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
import { getStorageDirectory } from "arktsx.ui"
import { Checkpoint, PlaygroundVersions, sourceProblem } from "../lib/index"

/**
 * The app morphs itself on request, so the thing that has to be true is that it
 * can always get back. These tests are about that: what a checkpoint keeps, that
 * rollback and roll-forward are free, that a build which cannot render never
 * becomes the app, and that none of it depends on the process that made it.
 */

const APP = "PlaygroundVersionsTest"

const SCREEN_A = `state {
  count = 0
}

update Bump {
  count = count + 1
}

view A(): View {
  Text(value: "first")
}
`

const SCREEN_B = `view B(): View {
  Text(value: "second")
}
`

/** A file that parses as text but declares nothing to render. */
const NO_VIEWS = `state {
  count = 0
}
`

function versionsDir(): string {
    return getStorageDirectory(APP) + "/playground"
}

export function main(): void {
    suite("playground versions") {
        test("a checkpoint keeps the prompt, the source and why it was kept") {
            const versions = new PlaygroundVersions(APP)
            const before = versions.count()
            const checkpoint = versions.save("make it count things", SCREEN_A, "1 view(s), 1 action(s): 1 compiled, 0 interpreted")
            Assert.equal(checkpoint.version, before + 1)
            Assert.equal(checkpoint.prompt, "make it count things")
            Assert.isTrue(checkpoint.source.includes("update Bump"))
            Assert.isTrue(checkpoint.status.includes("1 compiled"))
            Assert.isTrue(checkpoint.usable())
            Assert.equal(versions.at(checkpoint.version)!.source, SCREEN_A)
        }

        test("rollback moves to the version before, and forward again is free") {
            const versions = new PlaygroundVersions(APP)
            const a = versions.save("first shape", SCREEN_A, "ok")
            const b = versions.save("second shape", SCREEN_B, "ok")
            Assert.equal(versions.previous(b.version)!.version, a.version)
            Assert.equal(versions.next(a.version)!.version, b.version)
            // Nothing was deleted by moving: both are still there.
            Assert.equal(versions.at(a.version)!.source, SCREEN_A)
            Assert.equal(versions.at(b.version)!.source, SCREEN_B)
        }

        test("the ends of the history say so rather than jumping") {
            const versions = new PlaygroundVersions(APP)
            const first = versions.usable()[versions.usable().length - 1]
            Assert.isTrue(versions.previous(first.version) === undefined)
            const newest = versions.latest()!
            Assert.isTrue(versions.next(newest.version) === undefined)
        }

        test("a build that cannot render is recorded rejected, and is not navigable") {
            const versions = new PlaygroundVersions(APP)
            const good = versions.save("a shape that works", SCREEN_B, "ok")
            const rejected = versions.save("a shape that does not", NO_VIEWS, "rejected: no views")
            Assert.isFalse(rejected.usable())
            const usable = versions.usable()
            let containsRejected = false
            for (const checkpoint of usable) {
                if (checkpoint.version === rejected.version) containsRejected = true
            }
            Assert.isFalse(containsRejected)
            // Rolling back from the newest usable version still reaches the good one.
            Assert.equal(versions.latest()!.version >= good.version, true)
            Assert.isTrue(versions.previous(good.version) !== undefined || versions.usable().length === 1)
        }

        test("the parser is the oracle: a file with nothing to render is a rejection") {
            Assert.equal(sourceProblem(SCREEN_A), "")
            Assert.equal(sourceProblem(NO_VIEWS), "the file declares no views")
            Assert.isTrue(sourceProblem("view Broken(: View {").length > 0)
            Assert.equal(sourceProblem("   "), "the model returned nothing")
        }

        test("checkpoints outlive the process that made them") {
            const versions = new PlaygroundVersions(APP)
            const saved = versions.save("remember me", SCREEN_A, "ok")
            // A second reader of the same directory — what the next launch does.
            const reopened = new PlaygroundVersions(APP)
            const found = reopened.at(saved.version)
            Assert.isTrue(found !== undefined)
            Assert.equal(found!.source, SCREEN_A)
            Assert.equal(found!.prompt, "remember me")
            Assert.equal(found!.status, "ok")
        }

        test("a prompt with newlines survives the round trip") {
            const versions = new PlaygroundVersions(APP)
            const awkward = "do this\nand then\n  that\\too"
            const saved = versions.save(awkward, SCREEN_B, "ok\nsecond line")
            const reopened = new PlaygroundVersions(APP)
            const found = reopened.at(saved.version)!
            Assert.equal(found.prompt, awkward)
            Assert.equal(found.status, "ok\nsecond line")
        }

        test("the store is where the app says it is") {
            Assert.isTrue(versionsDir().endsWith("/playground"))
            Assert.isTrue(new PlaygroundVersions(APP).directoryPath() === versionsDir())
        }
    }
}
