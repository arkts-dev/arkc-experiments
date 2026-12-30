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

module iterator_names;

class Symbol {}

interface Words {
    [Symbol.iterator](): Iterator<string>
}

class Letters implements Words {
    [Symbol.iterator](): Iterator<string> {
        const words: string[] = ["a", "b"]
        return words.$_iterator()
    }
}

function main() {
    const letters: Words = new Letters()
    let text = ""
    for (const word of letters) {
        text += word
    }
    arktest.assertEQ(text, "ab")
}
