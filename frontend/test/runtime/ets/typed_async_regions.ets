/**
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

module typed_async_regions

let trace: int = 0;
function mark(step: int): int {
    trace = trace * 10 + step;
    return trace;
}
function completion(step: int): Promise<int> {
    return Promise.resolve<int>(mark(step));
}
function touch(): void { mark(8); }

async function consume(fail: boolean): Promise<int> {
    try {
        const first = await completion(1);
        if (fail) { throw new RangeError("caught"); }
        return first;
    } catch (e) {
        arktest.assertEQ(e.message, "caught");
        return completion(2);
    } finally {
        await completion(3);
    }
}

async function rejects(): Promise<void> {
    await completion(4);
    throw new Error("rejected");
}

async function noValue(): Promise<void> {
    await touch();
}
async function explicitVoid(): Promise<void> {
    if (trace != 0) { return; }
}

async function main(): Promise<void> {
    arktest.assertEQ(await consume(false), 1);
    arktest.assertEQ(trace, 13);
    trace = 0;
    arktest.assertEQ(await consume(true), 12);
    arktest.assertEQ(trace, 123);
    try {
        await rejects();
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ(e.message, "rejected");
    }
    arktest.assertEQ(trace, 1234);
    await noValue();
    await explicitVoid();
    arktest.assertEQ(trace, 12348);
}
