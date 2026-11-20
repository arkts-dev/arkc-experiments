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

let effects: int = 0;
function voidValue(): void { effects++; }
function undefinedValue(): undefined { effects++; return undefined; }
function sourceVoid(): int { return voidValue() as int; }
function sourceUndefined(): int { return undefinedValue() as int; }
function targetVoid(value: Any): void { return value as void; }
function targetUndefined(value: Any): undefined { return value as undefined; }
function main(): void {
    arktest.expectThrow(() => { sourceVoid(); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { sourceUndefined(); }, (error: Error) => error instanceof ClassCastError);
    arktest.assertEQ(effects, 2);
    arktest.expectThrow(() => { targetVoid(1); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { targetUndefined(1); }, (error: Error) => error instanceof ClassCastError);
    targetVoid(undefined);
    targetUndefined(undefined);
}
