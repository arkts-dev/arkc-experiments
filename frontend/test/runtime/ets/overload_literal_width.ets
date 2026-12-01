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

function classify(value: short, tag: string): string {
    return "short overload";
}
function classify(value: Object, tag: int): string {
    return value instanceof Int ? "int" : "other";
}
function main(): void {
    arktest.assertEQ(classify(7, "ok"), "short overload");
    arktest.assertEQ(classify(7, 0), "int");
}
