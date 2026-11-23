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

class FluentBase {
    self(): this { return this; }
}
class FluentDerived extends FluentBase { value: int = 7; }
function direct<T extends FluentBase>(value: T): T { return value.self(); }
function inferred<T extends FluentBase>(value: T): T {
    const original = value.self();
    return original;
}
function optional<T extends FluentBase>(value: T | undefined): T | undefined {
    if (value !== undefined) { return value.self(); }
    return undefined;
}
function reference<T extends FluentBase>(value: T): () => T { return value.self; }
const derived = new FluentDerived();
arktest.assertEQ(direct(derived), derived);
arktest.assertEQ(inferred(derived), derived);
arktest.assertEQ(optional(derived), derived);
arktest.assertEQ(optional<FluentDerived>(undefined), undefined);
arktest.assertEQ(direct(derived).value, 7);
arktest.assertEQ(reference(derived)(), derived);
arktest.assertEQ(reference(derived)().value, 7);
