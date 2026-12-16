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

interface Root<T> { read(value: T): int; }
interface LeftReader extends Root<string> { read(value: string): int { return 1; } }
interface RightReader extends Root<string> { read(value: string): int { return 2; } }
class Reader implements LeftReader, RightReader { read(value: string): int { return 3; } }

function read(x: Root<string>): int { return x.read("x"); }
function main() { arktest.assertEQ(read(new Reader()), 3); }
