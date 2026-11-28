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

interface Base<T extends Object> {
    process(value: T): T;
}
interface Middle<T extends string | boolean | bigint> extends Base<T> {
    process(value: T): T { return value; }
}
class Bottom implements Middle<bigint> {
    process(value: bigint): bigint { return value + value; }
}

function general(value: Any): Base<Object> {
    // Deliberately bypass the source specialization to exercise runtime guards.
    // @SuppressWarnings("W369037")
    return value as Base<Object>;
}

function rejects(value: Base<Object>, input: Object): void {
    arktest.expectThrow(() => { value.process(input); },
                       (error: Error) => error instanceof ClassCastError);
}

function main(): void {
    const value = general(new Bottom());
    arktest.assertEQ(value.process(100n), 200n);
    rejects(value, 1);       // Outside the intermediate erased union.
    rejects(value, "wrong"); // Inside that union, outside the specialization.
    rejects(value, true);
}
