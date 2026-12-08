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

class Base<T> {
    read<U>(key: U, value: T) { return value; }
}
class Middle<T> extends Base<T> {}
class Inherited extends Middle<int> {}
class Override extends Inherited {
    override read<U>(key: U, value: int): int { return value + 1; }
}
class Other {
    read<U>(key: U, value: int): int { return value + 2; }
}

function read(reader: Inherited | Other): int {
    return reader.read("key", 10);
}

function main(): void {
    arktest.assertEQ(read(new Inherited()), 10);
    arktest.assertEQ(read(new Override()), 11);
    arktest.assertEQ(read(new Other()), 12);
}
