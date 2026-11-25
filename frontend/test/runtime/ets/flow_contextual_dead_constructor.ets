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

class A {
    read(): string { return "a"; }
    static read(): string { return "static a"; }
}
class B extends A {
    read(): string { return "b"; }
    static read(): string { return "static b"; }
}
function call(action: () => void): void { action(); }

function main(): void {
    call(() => {
        let condition = true;
        arktest.assertEQ((condition ? new A() : new B()).read(), "a");
    });
    call(() => {
        let condition = false;
        arktest.assertEQ((condition ? new A() : new B()).read(), "b");
    });
}
