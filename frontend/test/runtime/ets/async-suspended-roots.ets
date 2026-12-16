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

import { GC } from "arkruntime";

class Item {
    value: int = 3;
}

async function sum(xs: Object[], ready: Promise<void>): Promise<int> {
    let count = 0;
    for (const x of xs) {
        if (x instanceof Item) {
            await ready;
            count += x.value;
        }
    }
    return count;
}

async function main(): Promise<void> {
    const ready = new PromiseWithResolvers<void>();
    const result = sum([new Item(), new Object(), new Item()], ready.promise);
    // Collect while the loop keeps both an instance and its class descriptor live.
    GC.waitForFinishGC(GC.startGC(GC.Cause.FULL, GC.IN_PLACE_MODE));
    ready.resolve(undefined);
    arktest.assertEQ(await result, 6);
}
