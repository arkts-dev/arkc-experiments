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

final class FinalValue {}
class OtherValue {}
class BaseValue {}
class ChildValue extends BaseValue {}
let reads: int = 0;
function text(): string { reads++; return "value"; }
function fresh(): FinalValue { reads++; return new FinalValue(); }
function failing(): FinalValue { reads++; throw new Error("expected"); }
function invalidCastSource(): BaseValue { reads++; return new BaseValue(); }
function main(): void {
    arktest.assertTrue(text() instanceof string | int);
    arktest.assertEQ(reads, 1);
    arktest.assertFalse(fresh() instanceof OtherValue);
    arktest.assertEQ(reads, 2);
    let caught = false;
    try { const result = failing() instanceof OtherValue; }
    catch (error) { caught = true; arktest.assertTrue(error instanceof Error); }
    arktest.assertTrue(caught);
    arktest.assertEQ(reads, 3);
    caught = false;
    try { const result = (invalidCastSource() as ChildValue) instanceof OtherValue; }
    catch (error) { caught = true; arktest.assertTrue(error instanceof ClassCastError); }
    arktest.assertTrue(caught);
    arktest.assertEQ(reads, 4);
}
