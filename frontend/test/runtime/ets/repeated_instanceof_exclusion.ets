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

class Base {}
class Child extends Base {}
function answer(x: Base) {
    if (x instanceof Child) { return "child"; }
    if (x instanceof Child) { return 1; }
    return "base";
}
function main() {
    const base: string = answer(new Base());
    const child: string = answer(new Child());
    arktest.assertEQ(base, "base");
    arktest.assertEQ(child, "child");
}
