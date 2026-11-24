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

final class FlowLocale { text(): string { return "locale"; } }
function chooseLocale(value: string | FlowLocale | ReadonlyArray<string | FlowLocale> | undefined): string[] {
    if (value === undefined) { return []; }
    if (value instanceof string) {
        return [value];
    } else if (value instanceof FlowLocale) {
        return [value.text()];
    }
    return ["array"];
}
function main(): void {
    arktest.assertEQ(chooseLocale("text")[0], "text");
    arktest.assertEQ(chooseLocale(new FlowLocale())[0], "locale");
    let array: ReadonlyArray<string | FlowLocale> = ["text"];
    arktest.assertEQ(chooseLocale(array)[0], "array");
    arktest.assertEQ(chooseLocale(undefined).length, 0);
}
