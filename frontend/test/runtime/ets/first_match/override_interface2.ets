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

interface I {
    fooNoArguments(lambda: () => void): string
    foo(lambda: (p1: string, p2: number) => void): string
    fooNumberFirst(lambda: (p1: number, p2: string) => void): string
    fooThree(lambda: (p1: number, p2: string, p3: boolean) => void) :string

}

class Test implements I{
    fooNoArguments(lambda: () => void): string {
        return "invoke1";
    }
    foo(lambda: (p1: string, p2: number) => void): string {
        lambda("invoke2", 123456);
        return "invoke2";
    }
    fooNumberFirst(lambda: (p1: number, p2: string) => void): string {
        lambda(123456, "invoke3");
        return "invoke3";
    }
    fooThree(lambda: (p1: number, p2: string, p3: boolean) => void):string {
        lambda(123, "123", true);
        return "invoke4";
    }
}

function main() {
    let a: Test = new Test();
    arktest.assertEQ(a.fooNoArguments(() => { }), "invoke1");
    arktest.assertEQ(a.foo((p1: string, p2) => { }), "invoke2");
    arktest.assertEQ(a.fooNumberFirst((p1: number, p2) => { }), "invoke3");
    arktest.assertEQ(a.foo((p1, p2) => { }), "invoke2");
    arktest.assertEQ(a.fooThree((p1: number, p2, p3) => { }), "invoke4");
    arktest.assertEQ(a.fooThree((p1, p2, p3) => { }), "invoke4");
}
