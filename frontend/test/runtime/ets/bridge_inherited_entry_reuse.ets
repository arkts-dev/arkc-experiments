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

class A {}
class B extends A {}
class C extends B {}
class OtherInput extends A {}
class DerivedInput extends B {}
interface Input<T> { read(value: T): int; }
interface Other<T> { read(value: T): int { return 22; } }
class Parent<T extends A> implements Input<T> { read(value: T): int { return 11; } }
class Combined extends Parent<A> implements Other<OtherInput> {}
class Refined extends Parent<A> implements Other<OtherInput> {
    read(value: A): int { return 33; }
}
class Applied extends Parent<B> implements Other<DerivedInput> {}
function throughApplied(value: Other<DerivedInput>): int { return value.read(new DerivedInput()); }
function throughOther(value: Other<OtherInput>): int { return value.read(new OtherInput()); }

interface ValueInput<T> { read(value: T): T; }
interface ValueOther<T, R> { read(value: T): R { throw new Error("unused default"); } }
class ValueParent<T extends A> implements ValueInput<T> { read(value: T): T { return value; } }
class ValueRefined extends ValueParent<A> implements ValueOther<OtherInput, B> {
    read(value: A): B { return new B(); }
}
class ValueMoreRefined extends ValueRefined {
    read(value: A): C { return new C(); }
}
function throughValueOther(value: ValueOther<OtherInput, B>): B { return value.read(new OtherInput()); }

function main() {
    // Parent already has the erased entry. Reuse it rather than emitting a
    // second adapter that conflicts with the unrelated interface's default.
    arktest.assertEQ(throughOther(new Combined()), 11);
    arktest.assertEQ(throughOther(new Refined()), 33);
    // The applied parameter is B, rather than Parent's bound A.
    arktest.assertEQ(throughApplied(new Applied()), 11);
    // The reused entry forwards virtually, including covariant overrides.
    arktest.assertTrue(throughValueOther(new ValueRefined()) instanceof B);
    arktest.assertTrue(throughValueOther(new ValueMoreRefined()) instanceof C);
}
