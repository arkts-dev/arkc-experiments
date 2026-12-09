/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
    static overload $_invoke{ $_invoke1, $_invoke2 }
    static $_invoke1(a: number) {
        return "invoke1"
    }
    static $_invoke2(a: string) {
        return "invoke2"
    }
}

class B extends A {
    static overload $_invoke { $_invoke1, $_invoke2, $_invoke3 }
    static $_invoke3(a: boolean): string { return "invoke3"; }
}

function main(): void {
    arktest.assertEQ(A(123), "invoke1")
    arktest.assertEQ(A("abc"), "invoke2")
    arktest.assertEQ(B(123), "invoke1");
    arktest.assertEQ(B("abc"), "invoke2");
    arktest.assertEQ(B(true), "invoke3");
}
