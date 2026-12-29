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

// @SuppressWarnings("duplicate-import")
import { A, A } from "./import_export/eitest_export_A_1"

function first(): void {}
function second(): void {}
export { first, first as another };
// @SuppressWarnings("duplicate-export")
export { second as left, second as left, second as right };

class Example {
    read(): int { return 1; }
    // @SuppressWarnings("receiver-in-field-initializer")
    callback: () => int = this.read;
}

function finish(): int {
    try { return 1; }
    // @SuppressWarnings("non-completing-finally")
    finally { return 2; }
}

function visit(value: boolean): void {
    // @SuppressWarnings("non-exhaustive-switch")
    switch (value) { case true: return; }
}

function unwrap(value: string): string {
    // @SuppressWarnings("redundant-non-null-assertion")
    const text = value!;
    // @SuppressWarnings("nullish-coalescing-always-left")
    return text ?? "";
}
