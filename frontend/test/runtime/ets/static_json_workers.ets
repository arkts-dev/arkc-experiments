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
import { CoroutineExtras } from "arkruntime/debug";

class Payload {
    value: int = 42;
    missing: string | null = null;
}

function checkJson(): void {
    const payload: Any = new Payload();
    const fast = JSON.stringify(payload);
    const slow = JSON.stringify(payload, (key: string, value: Any): Any => value);
    arktest.assertEQ(fast, slow);
    const parsed = JSON.parseJsonElement(fast);
    arktest.assertEQ(parsed.getElement("value").asInteger(), 42);
    arktest.assertEQ(parsed.getElement("missing").jsonType, jsonx.JsonType.JsonNull);
    arktest.assertEQ(JSON.stringifyJsonElement(parsed), fast);
}

function samePayload(value: Payload, delta: int): Payload {
    value.value += delta;
    return value;
}

async function checkWorker(): Promise<void> {
    const worker = new EAWorker("static-worker");
    const payload = new Payload();
    worker.start();
    try {
        const result = await worker.run<Payload>(samePayload, payload, 1);
        arktest.assertTrue(result === payload);
        arktest.assertEQ(payload.value, 43);
    } finally {
        await worker.join();
    }
}

async function checkTaskpool(): Promise<void> {
    const payload = new Payload();
    try {
        const result = await taskpool.execute(samePayload, payload, 2);
        arktest.assertTrue(result === payload);
        arktest.assertEQ(payload.value, 44);
    } finally {
        CoroutineExtras.stopTaskpool();
    }
}

async function main(): Promise<int> {
    const suite = new arktest.ArkTestsuite("static JSON and workers");
    suite.addTest("JSON managed and fast paths", checkJson);
    suite.addAsyncTest("worker arguments and join", checkWorker);
    suite.addAsyncTest("taskpool arguments", checkTaskpool);
    return await suite.runAsync();
}
