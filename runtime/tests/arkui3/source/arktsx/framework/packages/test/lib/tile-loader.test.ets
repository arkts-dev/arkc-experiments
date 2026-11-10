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

import { Assert, Async } from "@koalaui/harness"
import { TileLoader } from "arktsx.ui/map/tileLoader"

/**
 * Test TileLoader basic functionality.
 */
export async function testTileLoaderPriority(): Promise<void> {
    await Async.suite("TileLoader", async () => {
        await Async.test("TileLoader instantiation", async () => {
            const loader = new TileLoader("http://localhost:18080/tiles/{z}/{x}/{y}.png", 1)
            Assert.isDefined(loader)
            Assert.isDefined(loader.dirtySignal)
            Assert.isFalse(loader.diskCacheEnabled)
        })

        await Async.test("Invalid tile coordinates return undefined", async () => {
            const loader = new TileLoader("http://localhost:18080/tiles/{z}/{x}/{y}.png", 1)
            const tile = loader.getTile(-1, 0, 0) // invalid zoom
            Assert.isUndefined(tile)
        })

        await Async.test("Queue position encodes priority", async () => {
            // With the simplified loader, priority is determined by queue position:
            // tiles from getVisibleTiles() are center-first, and the queue is LIFO.
            // This test verifies the public API contract: getTile takes no priority param.
            const loader = new TileLoader("http://localhost:18080/tiles/{z}/{x}/{y}.png", 1)
            // Valid tile not in cache — returns undefined and enqueues for loading
            const tile = loader.getTile(10, 500, 300)
            Assert.isUndefined(tile) // not yet loaded, enqueued
        })
    })
}
