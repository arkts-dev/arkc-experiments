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

function acceptsNull(value: Object): boolean { return false; }
function acceptsNull(value: Any): boolean { return value === null; }

async function observe(input: Object): Promise<boolean> {
    const value = await input;
    return acceptsNull(value);
}

function throughParameter<T extends Object>(value: Awaited<T>): Awaited<Object> {
    return value;
}

function throughPromise<T>(value: Awaited<Promise<T>>): Awaited<Object> {
    return value;
}

function missing(): Awaited<Object> { return null; }
function absent(): Awaited<Object> { return undefined; }
function text(): Awaited<Object> { return "word"; }
function top(value: Any): Awaited<Any> { return value; }
function toAwaitedObject(value: Any): Awaited<Object> { return top(value); }
function fromAwaitedObject(value: Awaited<Object>): Any { return value; }

function objectOr<T extends Object>(value: Awaited<T>, other: Object): Object {
    if (value instanceof Object) { return value; }
    return other;
}

async function main(): Promise<void> {
    const promise = Promise.resolve<null>(null);
    arktest.assertTrue((await promise) === null);
    arktest.assertTrue(await observe(promise));
    arktest.assertFalse(await observe(new Object()));
    arktest.assertTrue(throughParameter<Promise<null>>(null) === null);
    arktest.assertTrue(throughParameter<Promise<undefined>>(undefined) === undefined);
    arktest.assertEQ(throughParameter<Promise<string>>("word"), "word");
    arktest.assertTrue(throughPromise<null>(null) === missing());
    arktest.assertTrue(throughPromise<undefined>(undefined) === absent());
    arktest.assertEQ(throughPromise<string>("word"), text());
    const other = new Object();
    arktest.assertTrue(fromAwaitedObject(toAwaitedObject(other)) === other);
    arktest.assertTrue(fromAwaitedObject(toAwaitedObject(promise)) === promise);
    arktest.assertTrue(objectOr<Promise<null>>(null, other) === other);
    arktest.assertEQ(objectOr<string>("word", other), "word");
}
