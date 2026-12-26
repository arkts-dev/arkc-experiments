/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

interface Visible {
    readonly value: int
}

class Storage {
    protected value: int = 1
}

class Reader extends Storage implements Visible {}

function readBase(base: Storage): int {
    return base.value
}

function writeDerived(derived: Reader): void {
    derived.value = 2
}

/* @@? 27:17 Error Semantic error ESE0293: Property value is not visible here. */
/* @@? 31:13 Error Semantic error ESE0209: Cannot assign to this property because it is readonly. */
