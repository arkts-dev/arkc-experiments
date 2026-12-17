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

class Key {
    id: int;
    constructor(id: int) { this.id = id; }

    override equals(other: Any): boolean {
        return other instanceof Key && this.id == other.id;
    }

    override hashCode(): int { return this.id; }
}

function checkEqual(a: Object, b: Object): void {
    arktest.assertTrue(a.equals(b));
    arktest.assertTrue(b.equals(a));
    arktest.assertEQ(a.hashCode(), b.hashCode());
    arktest.assertFalse(a.equals(undefined));
    arktest.assertFalse(a.equals(null));
}

function main(): void {
    const obj = new Object();
    checkEqual(obj, obj);
    arktest.assertFalse(obj.equals(new Object()));
    const array: FixedArray<int> = [1];
    checkEqual(array, array);
    checkEqual(new Key(7), new Key(7));
    checkEqual(new StringBuilder("hello").toString(), "hello");
    checkEqual(123n, 123n);
    checkEqual(new Int(2000), new Int(2000));
    checkEqual(true, true);
    checkEqual(c'a', c'a');
    checkEqual(Double.NaN, Double.bitCastFromLong(0x7ff8000000000001));
    checkEqual(Float.NaN, Float.bitCastFromInt(0x7fc00001));
    arktest.assertFalse(new Int(1).equals(new Long(1)));
    arktest.assertFalse(new Double(-0.0).equals(0.0));
    arktest.assertFalse(new Float(-0.0f).equals(0.0f));
    arktest.assertTrue(new Double(-0.0).compareTo(0.0) < 0);
    arktest.assertTrue(new Float(-0.0f).compareTo(0.0f) < 0);
    arktest.assertEQ(Double.NaN.compareTo(Double.NaN), 0);
    arktest.assertTrue(Double.NaN.compareTo(Double.POSITIVE_INFINITY) > 0);
    arktest.assertEQ(Double.POSITIVE_INFINITY.compareTo(Double.POSITIVE_INFINITY), 0);
    arktest.assertTrue(new Double(0.0).compareTo(Double.MIN_VALUE) < 0);
}
