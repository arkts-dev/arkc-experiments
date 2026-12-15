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

enum Tone { Low = "low", High = "high" }

function match(x: Tone | boolean | string, name: string): string | undefined {
    if (x == name) { return x; }
    return undefined;
}

function main() {
    arktest.assertEQ(match("high", "high"), "high");
    arktest.assertTrue(match(Tone.High, "high") === undefined);
    arktest.assertTrue(match(Tone.High, "low") === undefined);
    arktest.assertTrue(match(true, "true") === undefined);
}
