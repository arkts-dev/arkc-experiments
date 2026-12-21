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

module object_literal_accessors

class PrivateSetter {
    private set value(n: int) {}
    public get value(): int { return 7; }
}

class GetterOnly {
    get value(): int { return 7; }
}

function create(): void {
    const first: PrivateSetter = { value: 7 };
    const second: GetterOnly = { value: 7 };
}

class Rest<T> {
    constructor(...args: FixedArray<T>) {}
}

function unresolved<T>(): Rest<T> {
    return {};
}

/* @@? 28:36 Error Semantic error ESE0139: Signature value(n: Int): undefined is not visible here. */
/* @@? 29:34 Error Semantic error ESE4002: Cannot assign to a readonly field value */
/* @@? 37:12 Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
