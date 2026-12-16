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

interface MethodProtocolFirst { read(index: int): string }
interface MethodProtocolSecond { read(index: int): string }
class MethodProtocolBoth implements MethodProtocolFirst, MethodProtocolSecond { read(index: int): string { return "ok"; } }
function left(value: MethodProtocolFirst): string {
    if (value instanceof MethodProtocolSecond) { const bound = value.read; return bound(0); }
    return "other";
}
function right(value: MethodProtocolSecond): string {
    if (value instanceof MethodProtocolFirst) { const bound = value.read; return bound(0); }
    return "other";
}
interface ContractWideInput { read(index: Object): string }
interface ContractNarrowInput { read(index: string): Object }
class ContractVarianceBoth implements ContractWideInput, ContractNarrowInput {
    read(index: string): Object { return new Object(); }
    read(index: Object): string { return "variance"; }
}
function wideFirst(value: ContractWideInput): string {
    if (value instanceof ContractNarrowInput) { const bound = value.read; return bound("v"); }
    return "other";
}
function narrowFirst(value: ContractNarrowInput): string {
    if (value instanceof ContractWideInput) { const bound = value.read; return bound("v"); }
    return "other";
}
function main() {
    arktest.assertEQ(wideFirst(new ContractVarianceBoth()), "variance");
    arktest.assertEQ(narrowFirst(new ContractVarianceBoth()), "variance");
    arktest.assertEQ(left(new MethodProtocolBoth()), "ok");
    arktest.assertEQ(right(new MethodProtocolBoth()), "ok");
}
