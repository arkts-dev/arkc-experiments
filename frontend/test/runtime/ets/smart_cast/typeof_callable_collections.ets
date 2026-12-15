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

class Labels extends Array<string> implements Function {
    unsafeCall(...args: FixedArray<Any>): Any { return args.length; }
}

class Pair implements Tuple, Function {
    readonly length: int = 2;
    unsafeGet(index: int): Any { return index === 0 ? "a" : "b"; }
    unsafeCall(...args: FixedArray<Any>): Any { return args.length; }
}

function fromArray(xs: Array<string>): Function | undefined {
    if (typeof xs === "function") { return xs; }
    return undefined;
}

function fromPair(xs: Tuple): Function | undefined {
    const callable = "function" === typeof xs;
    if (callable) { return xs; }
    return undefined;
}

function main() {
    const labels = new Labels();
    const pair = new Pair();
    arktest.assertTrue(fromArray(labels) === labels);
    arktest.assertTrue(fromPair(pair) === pair);
    arktest.assertTrue(fromArray(["a"]) === undefined);
    arktest.assertTrue(fromPair(["a", "b"] as [string, string]) === undefined);
}
