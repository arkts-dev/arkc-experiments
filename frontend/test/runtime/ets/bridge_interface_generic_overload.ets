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

class A {}
class B extends A {}
class Other extends A {}
interface Base {
    read(value: B): string { return "B"; }
}
interface I extends Base {
    read<T extends A>(value: T): string { return "T"; }
}
class Reader implements I {}
function throughBase(value: Base): string { return value.read(new B()); }
function main(): void {
    const reader = new Reader();
    arktest.assertEQ(throughBase(reader), "B");
    arktest.assertEQ(reader.read<Other>(new Other()), "T");
    arktest.assertEQ(reader.read<B>(new B()), "T");
}
