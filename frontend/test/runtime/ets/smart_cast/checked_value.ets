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

class Parent {}
class Child extends Parent { value(): int { return 2; } }

function present(x: string | undefined): string {
    x!;
    return x;
}

function childValue(x: Parent): int {
    const checked = x as Child;
    return x.value();
}

function classify(x: string): int { return 1; }
function classify(x: Any): int { return 2; }

function afterStringCast(x: Object): int {
    const asserted = x as string;
    const text: string = x;
    return classify(text);
}

function afterFinalizerCast(x: Object): int {
    try {
        arktest.assertTrue(true);
    } finally {
        x as string;
    }
    const text: string = x;
    return classify(text);
}

function afterFailure(x: Parent): Parent {
    try { x as Child; } catch (e) { return x; }
    return x;
}

function main() {
    arktest.assertEQ(present("text"), "text");
    arktest.assertEQ(childValue(new Child()), 2);
    let rejected = false;
    try { childValue(new Parent()); } catch (e) { rejected = e instanceof ClassCastError; }
    arktest.assertTrue(rejected);
    arktest.assertEQ(afterStringCast("no"), 1);
    arktest.assertEQ(afterFinalizerCast("no"), 1);
    const original = new Parent();
    arktest.assertTrue(afterFailure(original) === original);
    rejected = false;
    try { present(undefined); } catch (e) { rejected = true; }
    arktest.assertTrue(rejected);
}
