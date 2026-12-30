/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
    namespace ns {
        dfdfsfdf
    }
    namespace hehe {

    }
    time: number = foo();
    private uri: string;

    private routers() {
        B.getInstance().navigation(this);
    }

    constructor(uri: string) {
        this.uri = uri;
    }
}

class B {
    namespace ns {

    }ddddddd
    time: number = foo();
    private uri: string;

    private routerssdsds() {
        B.getInstance().navigation(this);
    }

    constructor(uri: string) {
        this.uri = uri;
    }
}

/* @@? 17:5 Error Syntax error ESY0134: A namespace must be declared at the top level or inside another namespace. */
/* @@? 18:9 Error Semantic error ESE0143: Cannot resolve name 'dfdfsfdf'. */
/* @@? 20:5 Error Syntax error ESY0134: A namespace must be declared at the top level or inside another namespace. */
/* @@? 23:20 Error Semantic error ESE0143: Cannot resolve name 'foo'. */
/* @@? 27:11 Error Semantic error ESE0087: Property 'getInstance' does not exist on type 'B'. */
/* @@? 36:5 Error Syntax error ESY0134: A namespace must be declared at the top level or inside another namespace. */
/* @@? 38:13 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 39:20 Error Semantic error ESE0143: Cannot resolve name 'foo'. */
/* @@? 43:11 Error Semantic error ESE0087: Property 'getInstance' does not exist on type 'B'. */
