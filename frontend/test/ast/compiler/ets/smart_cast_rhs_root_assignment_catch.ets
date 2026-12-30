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

function main(): void {
    let value: string | null = 'before';
    let sink: string | null = null;
    try {
        sink = (value = null);
        throw new Error('after assignment');
    } catch (error) {
        // The assignment at the RHS root invalidates the pre-try narrowing.
        console.log(/* @@ nullable */value.length);
    }
}

/* @@@ nullable Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
