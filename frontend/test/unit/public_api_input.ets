/**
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

function main() { let value: int = 1; }

function lengthOf(x: string | null): int | undefined { return x?.length; }
function absent(x: null): undefined { return x?.absentMember; }

function stringify(value: Object): string { return String(value); }

function redundantCast(value: string): string { return value as string; }

function invoke(name: string, callback: () => void): void { callback(); }

function capture(value: string): void {
    invoke("test") { stringify(value); }
}

function pick(first: int, second: int): int {
    const saved = second;
    return first;
}
