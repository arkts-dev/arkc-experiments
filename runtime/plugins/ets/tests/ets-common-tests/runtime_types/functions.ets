/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { Function1, Function2 } from "arkruntime";

function xassert(a: Any, b: Any) { return arktest.assertEQ(a, b) }

function fakeLambdaInvoke(a: string, b: string | undefined): string {
    return a + (b === undefined ? 'u' : b);
}

class FakeLambdaObject implements Function1<Any, Any>, Function2<Any, Any, Any> {
    public constructor() { }

    public invoke(a: Any): Any {
        return fakeLambdaInvoke(a as string, undefined)
    }

    public unsafeCall(...r: FixedArray<Any>): Any {
        if (r.length == 0) { throw new RangeError("Missing argument"); }
        return this.invoke(r[0], r.length == 1 ? undefined : r[1])
    }

    public invoke(a: Any, b: Any): Any {
        return fakeLambdaInvoke(a as string, b as string | undefined)
    }

    public $_invoke(a: string, b: string | undefined): string {
        return fakeLambdaInvoke(a, b)
    }
}

function testF1(f: Function1<Any, Any>) {
    xassert(f.invoke('a'), 'au')
    xassert(f.unsafeCall('a'), 'au')
    xassert(f.unsafeCall('a', 'b'), 'ab')
    xassert(f.unsafeCall('a', 'b', 'c'), 'ab')
}

function testF2(f: Function2<Any, Any, Any>) {
    xassert(f.invoke('a', 'b'), 'ab')
    xassert(f.unsafeCall('a', 'b', 'c', 'd'), 'ab')
    xassert(f.unsafeCall('a'), 'au')
    xassert(f.unsafeCall('a', 'b'), 'ab')
    xassert(f.unsafeCall('a', 'b', 'c'), 'ab')
}

function main() {
    testF1(new FakeLambdaObject())
    testF2(new FakeLambdaObject())
}
