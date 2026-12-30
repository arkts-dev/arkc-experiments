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

class Reader {
    read(value: int[]): int { return 11; }
    read(...value: string[]): string { return "second"; }
}
class StaticReader {
    static read(...value: string[]): string { return "first"; }
    static read(value: int[]): int { return 22; }
}
interface Entry {
    read(value: int[]): Object;
    read(...value: string[]): string;
}
class GenericReader {
    read<T>(value: T[]): Object { return value; }
    read(...value: string[]): void {}
}
class ThrowingReader {
    read(value: int[]): never { throw new Error(); }
    read(...value: string[]): string { return "second"; }
}

/* @@? 18:5 Error Semantic error ESE0131: Another overload of 'read' has the same runtime parameter types. */
/* @@? 22:12 Error Semantic error ESE0131: Another overload of 'read' has the same runtime parameter types. */
/* @@? 26:5 Error Semantic error ESE0131: Another overload of 'read' has the same runtime parameter types. */
/* @@? 30:5 Error Semantic error ESE0131: Another overload of 'read' has the same runtime parameter types. */
/* @@? 34:5 Error Semantic error ESE0131: Another overload of 'read' has the same runtime parameter types. */
