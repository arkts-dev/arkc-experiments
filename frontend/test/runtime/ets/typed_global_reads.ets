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

/*---
files: ['./typed_globals/provider.ets', './typed_globals/reexports.ets']
---*/

module typed_global_reads

import {
    content as importedGetter, sourceValue as importedValue, missing, Registry, initializationCount, getterCount,
} from './typed_globals/reexports';

const value = 99;

function readOwn(): int { return value; }
function readLocal(importedValue: int): int { return importedValue; }
function readImported(): int { return importedValue; }
function readAccessor(): int { return importedGetter; }
function discardAccessor(): void { importedGetter; }
function qualifiedAccessor(): int { return Registry.snapshot; }
function write(value: int): int { return Registry.last = value; }
function discardMissing(): void { missing; }

function main(): void {
    arktest.assertEQ(readOwn(), 99);
    arktest.assertEQ(readLocal(13), 13);
    arktest.assertEQ(readImported(), 17);
    arktest.assertEQ(readImported(), 17);
    arktest.assertEQ(initializationCount(), 2);
    arktest.assertEQ(getterCount(), 0);
    arktest.assertEQ(readAccessor(), 18);
    discardAccessor();
    arktest.assertEQ(qualifiedAccessor(), 20);
    arktest.assertEQ(getterCount(), 3);
    arktest.assertEQ(write(37), 37);
    arktest.assertEQ(Registry.last, 37);
    discardMissing();
    arktest.assertEQ(initializationCount(), 2);
}
