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
    const source: int[] = [1, 2, 3];
    let calls: int = 0;
    const words: string[] = source.map<string>((value: int) => {
        calls++;
        source.length = 1;
        return value.toString();
    });

    arktest.assertEQ(words[0], "1");
    // Every published element must have been produced by the callback.
    arktest.assertEQ(words.length, calls);
    for (const word of words) {
        arktest.assertEQ(word.length, 1);
    }
}
