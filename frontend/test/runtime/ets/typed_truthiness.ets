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

module typed_truthiness

enum Count { Zero = 0 }

function objectTest(value: Any): boolean { return value ? true : false; }
function wide(value: long): boolean { return value ? true : false; }
function single(value: float): boolean { return value ? true : false; }
function real(value: double): boolean { return value ? true : false; }

function main() {
    arktest.assertFalse(objectTest(undefined));
    arktest.assertFalse(objectTest(null));
    arktest.assertFalse(objectTest(false));
    arktest.assertFalse(objectTest(0));
    arktest.assertFalse(objectTest(""));
    arktest.assertTrue(objectTest("0"));
    arktest.assertTrue(objectTest(Count.Zero));
    arktest.assertTrue(wide(4294967296));
    arktest.assertFalse(wide(0));
    arktest.assertFalse(single(Float.NaN));
    arktest.assertTrue(single(-1.0f));
    arktest.assertFalse(real(Double.NaN));
    arktest.assertFalse(real(-0.0));
    arktest.assertTrue(real(-1.0));
}
