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

class C {
    foo(a: number): string {
        return "invoke1";
    }
}

class D extends C {
    fooNumber(a: number): string {
        return "invoke2";
    }
    foo(a: string): string {
        return "invoke3"
    }
}

function main() {
    let test = new D();
    arktest.assertEQ(test.foo(123), "invoke1")
    arktest.assertEQ(test.foo("abc"), "invoke3")
    arktest.assertEQ(test.fooNumber(123), "invoke2")
    arktest.assertEQ(test.foo(123), "invoke1")
    arktest.assertEQ(test.foo("123"), "invoke3")
}
