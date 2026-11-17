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

class ReadonlyNestedRest<T> {
    values: ReadonlyArray<ReadonlyArray<T>>;
    constructor(...values: readonly Array<Array<T>>) { this.values = values; }
}
let empty = new ReadonlyNestedRest<int>();
arktest.assertEQ(empty.values.length, 0);
let words = new ReadonlyNestedRest<string>(["first", "second"]);
arktest.assertEQ(words.values.length, 1);
arktest.assertEQ(words.values[0][0], "first");
