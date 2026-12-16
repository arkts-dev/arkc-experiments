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

interface GenericEntry<T> { read(value: T): Object }
interface StringEntry { read(value: string): Object }
class Reader implements GenericEntry<string>, StringEntry {
    read(value: string): string { return value; }
}

function generic(x: GenericEntry<string>): Object { return x.read("generic"); }
function direct(x: StringEntry): Object { return x.read("direct"); }
function main() {
    arktest.assertEQ(generic(new Reader()), "generic");
    arktest.assertEQ(direct(new Reader()), "direct");
}
