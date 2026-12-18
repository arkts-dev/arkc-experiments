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

module invocation_interface_cast;

function call(f: () => string): string {
    return f();
}

function expectBadCallback(value: Any): void {
    try {
        call(value as (() => string));
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}

function main(): void {
    arktest.assertEQ(call(() => "ok"), "ok");
    expectBadCallback(undefined);
    expectBadCallback((s: string) => s);
    // The function has the expected arity. Only the result check can fail.
    expectBadCallback(() => 42);
}
