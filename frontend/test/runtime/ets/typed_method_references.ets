/**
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

module typed_method_references

function id<T>(value: T): T { return value; }

class Base {
    label(): string { return "base"; }
}
class Derived extends Base {
    override label(): string { return "derived"; }
    direct(): () => string { return super.label; }
}
let evaluations = 0;
function receive(value: Derived): Derived { evaluations++; return value; }

function main(): void {
    const identity = id<string>;
    arktest.assertEQ(identity("ok"), "ok");
    const value = new Derived();
    const ref = receive(value).label;
    arktest.assertEQ(ref(), "derived");
    arktest.assertEQ(ref(), "derived");
    arktest.assertEQ(evaluations, 1);
    const direct = value.direct();
    arktest.assertEQ(direct(), "base");
    arktest.assertFalse(ref === direct);
}
