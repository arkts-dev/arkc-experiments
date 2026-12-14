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

enum MyEnum {
    a = 1,
}

function foo(a: int): string {
    return "invoke1"
}

function foo(a: MyEnum): string {
    return "invoke2"
}

function enumFirst(a: MyEnum): string { return "invoke2"; }
function enumFirst(a: int): string { return "invoke1"; }

function main() {
    arktest.assertEQ(foo(MyEnum.a), "invoke1")
    arktest.assertEQ(enumFirst(MyEnum.a), "invoke2")
}
