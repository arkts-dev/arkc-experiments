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

interface ArrayProtocol {
    consume(values: FixedArray<string | undefined>): int
    produce(): Object
}

class Implementation implements ArrayProtocol {
    consume(values: Object): int {
        return values instanceof FixedArray<string | undefined> ? 31 : 0;
    }
    produce(): FixedArray<string | undefined> { return ["a"]; }
}

function consume(x: ArrayProtocol, values: FixedArray<string | undefined>): int { return x.consume(values); }
function produce(x: ArrayProtocol): Object { return x.produce(); }

function main() {
    const x = new Implementation();
    arktest.assertEQ(consume(x, ["a"]), 31);
    const result = produce(x);
    arktest.assertTrue(result instanceof FixedArray<string | undefined>);
    if (result instanceof FixedArray<string | undefined>) { arktest.assertEQ(result[0], "a"); }
}
