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

class Parent { score(): int { return 1; } }

class Child extends Parent {
    override score(): int { return 2; }
    parentScore(): () => int { return super.score; }
    otherSite(): () => int { return super.score; }
}

class Inherited extends Parent {
    parentScore(): () => int { return super.score; }
}

class GenericParent<T> {
    id(value: T): T { return value; }
}

class GenericChild<T> extends GenericParent<T> {
    override id(value: T): T { throw new Error("virtual override"); }
    bound(): (x: T) => T { return super.id; }
    nested(): () => (x: T) => T { return () => super.id; }
}

function main(): void {
    const generic = new GenericChild<string>();
    const direct = generic.bound();
    const nested = generic.nested()();
    arktest.assertEQ(direct("a"), "a");
    arktest.assertEQ(nested("b"), "b");
    arktest.assertTrue(direct === nested);

    const child = new Child();
    const first = child.parentScore();
    const second = child.parentScore();
    const other = new Child().parentScore();
    arktest.assertEQ(first(), 1);
    arktest.assertEQ(second(), 1);
    arktest.assertTrue(first === second);
    arktest.assertTrue(first === child.otherSite());
    const inherited = new Inherited();
    arktest.assertTrue(inherited.parentScore() === inherited.score);
    arktest.assertFalse(first === other);
    arktest.assertFalse(first === child.score);
}
