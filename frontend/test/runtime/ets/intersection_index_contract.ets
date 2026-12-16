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

interface IndexProtocolFirst { $_get(index: int): string }
interface IndexProtocolSecond { $_get(index: int): string }
class IndexProtocolBoth implements IndexProtocolFirst, IndexProtocolSecond { $_get(index: int): string { return "ok"; } }
function left(value: IndexProtocolFirst): string {
    if (value instanceof IndexProtocolSecond) { return value[0]; }
    return "other";
}
function right(value: IndexProtocolSecond): string {
    if (value instanceof IndexProtocolFirst) { return value[0]; }
    return "other";
}
interface ContractWideInput { $_get(index: Object): string }
interface ContractNarrowInput { $_get(index: string): Object }
class ContractVarianceBoth implements ContractWideInput, ContractNarrowInput {
    $_get(index: string): Object { return new Object(); }
    $_get(index: Object): string { return "variance"; }
}
function wideFirst(value: ContractWideInput): string {
    if (value instanceof ContractNarrowInput) { return value["v"]; }
    return "other";
}
function narrowFirst(value: ContractNarrowInput): string {
    if (value instanceof ContractWideInput) { return value["v"]; }
    return "other";
}
function main() {
    arktest.assertEQ(wideFirst(new ContractVarianceBoth()), "variance");
    arktest.assertEQ(narrowFirst(new ContractVarianceBoth()), "variance");
    arktest.assertEQ(left(new IndexProtocolBoth()), "ok");
    arktest.assertEQ(right(new IndexProtocolBoth()), "ok");
}
