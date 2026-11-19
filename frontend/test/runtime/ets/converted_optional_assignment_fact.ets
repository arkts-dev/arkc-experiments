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


function fill(index?: long): long {
    if (index === undefined) { index = [1, 2].length; }
    let result: long = index;
    return result;
}
function initialize(value: int): long {
    let widened: long | undefined = value;
    return widened;
}
function main(): void {
    arktest.assertEQ(fill(), 2);
    arktest.assertEQ(fill(5), 5);
    arktest.assertEQ(initialize(7), 7);
}
