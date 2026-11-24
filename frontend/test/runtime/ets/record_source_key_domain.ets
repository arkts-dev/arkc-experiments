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
    let open: Record<string | "missing" | "kept", Int> = {
        "kept": 1,
        "arbitrary": 2,
    };
    arktest.assertEQ(open["kept"], 1);
    arktest.assertEQ(open["arbitrary"], 2);
    arktest.assertEQ(open["missing"], undefined);
    let reversed: Record<"missing" | string, Int> = {};
    arktest.assertEQ(reversed["missing"], undefined);
    let finite: Record<"left" | "right", Int> = { "left": 3, "right": 4 };
    arktest.assertEQ(finite["left"], 3);
    arktest.assertEQ(finite["right"], 4);
}
