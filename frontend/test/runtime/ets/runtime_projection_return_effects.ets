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
function produceVoid(): void { effects++; }
function produceUndefined(): undefined { effects++; return undefined; }
function boxedVoid(): undefined { return produceVoid(); }
function unboxedUndefined(): void { return produceUndefined(); }
function invoke<T>(callback: () => T): T { return callback(); }
function consume(value: undefined): void { arktest.assertEQ(value, undefined); }
type Stop = never;
function aliasNeverReturns(): Stop { effects++; throw new Error("expected alias"); }
function neverReturns(): never { effects++; throw new Error("expected"); }
class ReachableResult {
    run(): undefined { effects += 100; return undefined; }
}
class NonreturningResult extends ReachableResult {
    override run(): never { effects++; throw new Error("virtual never"); }
}
function main(): void {
    consume(boxedVoid());
    unboxedUndefined();
    consume(invoke<undefined>(() => boxedVoid()));
    arktest.assertEQ(effects, 3);
    try { neverReturns(); } catch (_) { effects++; }
    arktest.assertEQ(effects, 5);
    try { aliasNeverReturns(); } catch (_) { effects++; }
    arktest.assertEQ(effects, 7);
    let virtual: ReachableResult = new NonreturningResult();
    try { consume(virtual.run()); } catch (_) { effects++; }
    arktest.assertEQ(effects, 9);
}
