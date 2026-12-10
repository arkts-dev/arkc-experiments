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

class Indexed<T> {
    calls: int = 0;

    readSpecific(key: T): int { return 1; }
    readGeneral(key: Object): int { return 2; }
    overload $_get { readSpecific, readGeneral }

    writeSpecific(key: T, value: int): void { this.calls = value; }
    writeGeneral(key: Object, value: int): void { this.calls = value + 10; }
    writeRest(...values: FixedArray<int>): void { this.calls = values.length; }
    overload $_set { writeRest, writeSpecific, writeGeneral }
}

function main(): void {
    const indexer = new Indexed<string>();
    arktest.assertEQ(indexer["key"], 1);
    arktest.assertEQ(indexer[new Object()], 2);
    indexer["key"] = 3;
    arktest.assertEQ(indexer.calls, 3);
    indexer[new Object()] = 4;
    arktest.assertEQ(indexer.calls, 14);
    indexer.writeRest(1, 2);
    arktest.assertEQ(indexer.calls, 2);
}
