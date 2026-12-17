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

function main(): void {
    let open: Map<string, Int> = {
        "kept": 1,
        "arbitrary": 2,
    };
    arktest.assertEQ(open.get("kept"), 1);
    arktest.assertEQ(open.get("arbitrary"), 2);
    arktest.assertEQ(open.get("missing"), undefined);
    let reversed: Map<string, Int> = {};
    arktest.assertEQ(reversed.get("missing"), undefined);
    let finite: Map<string, Int> = { "left": 3, "right": 4 };
    arktest.assertEQ(finite.get("left"), 3);
    arktest.assertEQ(finite.get("right"), 4);
}
