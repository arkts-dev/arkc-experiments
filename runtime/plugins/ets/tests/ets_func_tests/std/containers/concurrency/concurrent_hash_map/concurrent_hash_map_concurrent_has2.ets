/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { Coroutine } from "arkruntime";

type CHMap = containers.ConcurrentHashMap<int, int>;

async function awaitAll <T> (arr: Array<Promise<T>>): Promise<Array<T>> {
	let res: T[] = [];
	for (let i = 0; i < arr.length; ++ i)
		res.push((await arr[i]) as T);
	return res;
}

function assertEQAll(array: FixedArray<int>, value: int): void {
	for (let i=0; i < array.length; ++ i)
		arktest.assertEQ(array[i], value)
}

async function testConcurrentHas2(): Promise<void> {
	const JOB_COUNT = 7;
	const SET_COUNT = 70;

	let map = new CHMap();
	let hasJobs: Promise<void>[] = [];

	let makeHasF = (shouldBe: boolean) => () => {
		for (let i = 0; i < SET_COUNT; ++ i) {
			while (map.has(i) != shouldBe) {
				Coroutine.Schedule();
			}
		}
	}

	for (let i = 0; i < JOB_COUNT; ++ i)
		hasJobs.push(launch(makeHasF(false)));
	await awaitAll(hasJobs);

	hasJobs = [];
	for (let i = 0; i < JOB_COUNT; ++ i)
		hasJobs.push(launch(makeHasF(true)));
	for (let i = 0; i < JOB_COUNT * SET_COUNT; ++ i)
		map.set(i, i);
	await awaitAll(hasJobs);

	hasJobs = [];
	for (let i = 0; i < JOB_COUNT; ++ i)
		hasJobs.push(launch(makeHasF(false)));
	for (let i = 0; i < JOB_COUNT * SET_COUNT; ++ i)
		map.delete(i);
	await awaitAll(hasJobs);
}

function main(): int {
    let CHMTestSuitecase  = new arktest.ArkTestsuite("ConcurrentHashMapTest")
	CHMTestSuitecase.addAsyncTest("testConcurrentHas2", async () => { await testConcurrentHas2(); });

    return CHMTestSuitecase.run();
}
