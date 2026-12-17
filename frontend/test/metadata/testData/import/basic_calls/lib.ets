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

module my.component;

export function render(): int { return 12; }

export class MyClass {
    x: number = 11

    constructor() {}
    constructor(x: number) {}
    constructor(p1: number, p2: string, p3: string) {}

    foo(): int { return 3 }
    foo(x: string): string { return x }

    read(xs: [int]): int { return xs[0]; }
    read(xs: [int, string]): string { return xs[1]; }
    collect(...xs: [int, int]): [int, int] { return xs; }
    empty(...xs: []): int { return xs.length; }
    optional(value?: int): int { return value ?? 42; }
}

export enum Label { First = "first", Last = "last" }
export enum Offset: long { Start = 1234567890123 }
export function selectLabel(): Label { return Label.Last; }
