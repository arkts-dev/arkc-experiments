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
    foo(v: string): void {}
    foo(v: int): void {}
}

class B {
    foo(v: string): void {}
    foo(v: int): void {}
}

function foo(x: A|B) {
    x.foo("123")
}

/* @@? 27:5 Warning Warning W6529: Narrow the union receiver before calling this method. */
