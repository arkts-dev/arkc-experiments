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
    foo() {}
}

interface B {
    foo?: () => void;
}

function foo1(x : A | B) {
    if (x.foo) {
        return;
    }
}


/* @@? 25:9 Error Semantic error ESE186623: Union member method reference is not supported now */
/* @@? 21:5 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
