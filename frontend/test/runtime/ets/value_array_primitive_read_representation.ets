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


function read(values: ValueArray<Float>): Float { return values[0]; }
function boxed(values: ValueArray<Float>): Object { return values[0]; }
function main(): void {
    let values: ValueArray<Float> = [1.25f, 2.5f];
    arktest.assertEQ(read(values), 1.25f);
    arktest.assertTrue(boxed(values) instanceof Float);
}
