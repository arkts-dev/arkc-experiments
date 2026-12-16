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

import { B, Parent, ReversedParent } from "@dep/parents";
import { Child, ReversedChild } from "@dep/children";
import { GenericChild, throughGenericParent } from "@dep/generic";

class DerivedB extends B {}
function throughReversedParent(value: ReversedParent<B>): string { return value.read(new B()); }
function throughParent(value: Parent<B>): string { return value.read(new B()); }
function main(): void {
    const generic = new GenericChild<DerivedB>();
    arktest.assertEQ(generic.read(new B()), "child");
    arktest.assertEQ(throughGenericParent<DerivedB>(generic), "second");
    const reversed = new ReversedChild();
    arktest.assertEQ(reversed.read(new B()), "child");
    arktest.assertEQ(throughReversedParent(reversed), "second");
    const child = new Child();
    arktest.assertEQ(child.read(new B()), "child");
    arktest.assertEQ(throughParent(child), "child");
}
