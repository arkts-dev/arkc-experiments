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


class EscapeMap extends Map<string, int> {
    saved: ((value: int, key: string, map: Map<string, int>) => void) | undefined = undefined

    override forEach(callbackfn: (value: int, key: string, map: Map<string, int>) => void): void {
        this.saved = callbackfn
        callbackfn(19, "now", this)
    }

    fire(): void {
        const callback = this.saved!
        callback(27, "late", this)
    }
}

function asMap(value: EscapeMap): Map<string, int> {
    return value
}

function main(): void {
    const source = new EscapeMap()
    source.set("sample", 1)
    const result: Map<string, int> = {"before": 9, ...asMap(source), "after": 11}
    arktest.assertEQ(result.get("now"), 19)
    arktest.assertEQ(result.get("sample"), undefined)
    arktest.assertEQ(result.get("late"), undefined)
    source.fire()
    arktest.assertEQ(result.get("late"), 27)
}
