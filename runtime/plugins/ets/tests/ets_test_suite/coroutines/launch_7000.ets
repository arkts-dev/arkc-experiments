/*
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

import { launch } from "std/concurrency"

async function main(): Promise<void> {
    // The final job slot is for the suspended main function.
    const gate = new PromiseWithResolvers<void>();
    const jobs = new Array<Promise<void>>();
    for (let i = 0; i < 6999; ++i) {
        jobs.push(launch(() => {
            // @SuppressWarnings("await-sync")
            gate.promise.awaitSync();
        }));
    }
    gate.resolve(undefined);
    for (const job of jobs) {
        await job;
    }
}
