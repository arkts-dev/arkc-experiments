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

class SplicedStrings extends Array<string> {
    override toSpliced(start: int, count: int, ...items: FixedArray<string>): Array<string> {
        return ["override", items[0]];
    }
}

class SplicedAny extends Array<Any> {
    override toSpliced(start: int, count: int, ...items: FixedArray<Any>): Array<Any> {
        return ["override", items[0]];
    }
}

function checkSpliceWithoutItems<T>(xs: Array<T>): void {
    arktest.assertEQ(xs.toSpliced(-1).join(","), "first");
    arktest.assertEQ(xs.toSpliced(1, undefined).join(","), "first");
    arktest.assertEQ(xs.toSpliced().join(","), "first,last");
    arktest.assertEQ(xs.join(","), "first,last");
}

function main(): void {
    const strings: Array<string> = new SplicedStrings();
    strings.push("first", "last");
    checkSpliceWithoutItems(strings);
    arktest.assertEQ(strings.toSpliced(1, 1, "new").join(","), "override,new");

    const anyValues: Array<Any> = new SplicedAny();
    anyValues.push("first", "last");
    checkSpliceWithoutItems(anyValues);
    arktest.assertEQ(anyValues.toSpliced(1, 1, "new").join(","), "override,new");
}
