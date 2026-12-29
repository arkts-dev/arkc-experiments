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

class Base {
    private foo(x: string) {}
    protected foo(x: number) {}
    public foo(x: boolean) {}



    bar(){
        this.foo("abc");
        this.foo(1);
        this.foo(true);
    }
}

class Sub extends Base {
    bar() {
        this.foo(/* @@ label1 */"abc");
        this.foo(1);
        this.foo(true);
    }
}

function main() {
    let a = new Base();
    /* @@ label2 */a.foo("abc");
    /* @@ label3 */a.foo(1);
    a.foo(true);
}

/* @@@ label1 Error Semantic error ESE0046: Type 'String' is not compatible with type 'Boolean' at index 1 */
/* @@? 40:26 Error Semantic error ESE0046: Type 'String' is not compatible with type 'Boolean' at index 1 */
/* @@? 41:26 Error Semantic error ESE0046: Type 'Int' is not compatible with type 'Boolean' at index 1 */
