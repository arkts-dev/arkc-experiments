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

final class One { readonly tag: "one" = "one"; }
final class Two { readonly tag: "two" = "two"; }

function tag(x: One | Two): "one" | "two" { return x.tag; }

final class Count {
    count: int = 0;
    get item(): int { return ++this.count; }
}
final class Fraction { get item(): double { return 0.5; } }

function item(x: Count | Fraction): int | double { return x.item; }

function main() {
    arktest.assertEQ(tag(new One()), "one");
    arktest.assertEQ(tag(new Two()), "two");
    const c = new Count();
    arktest.assertTrue(item(c) instanceof Int);
    arktest.assertEQ(c.count, 1);
    arktest.assertEQ(item(new Fraction()), 0.5);
}
