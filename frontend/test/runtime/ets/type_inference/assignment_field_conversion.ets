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

class Reading {
    value: double = 0.0;
    set sample(v: double) { this.value = v; }
}

function materialize(r: Reading, i: int): boolean {
    const value: Object = (r.value = i);
    return value instanceof double;
}

function readBack(r: Reading, i: int): boolean {
    r.value = i;
    const value: Object = r.value;
    return value instanceof double;
}

function throughSetter(r: Reading, i: int): Object { return r.sample = i; }
function throughIndex(xs: FixedArray<double>, i: int): Object { return xs[0] = i; }
function throughIndexMethod(xs: Array<double>, i: int): Object { return xs[0] = i; }

function main() {
    const r = new Reading();
    arktest.assertTrue(readBack(r, 7));
    arktest.assertEQ(r.value, 7.0);
    arktest.assertTrue(materialize(r, 8));
    arktest.assertEQ(r.value, 8.0);
    arktest.assertTrue(throughSetter(r, 9) instanceof double);
    arktest.assertEQ(r.value, 9.0);
    const fixed: FixedArray<double> = [0.0];
    arktest.assertTrue(throughIndex(fixed, 10) instanceof double);
    arktest.assertEQ(fixed[0], 10.0);
    const array: Array<double> = [0.0];
    arktest.assertTrue(throughIndexMethod(array, 11) instanceof double);
    arktest.assertEQ(array[0], 11.0);
}
