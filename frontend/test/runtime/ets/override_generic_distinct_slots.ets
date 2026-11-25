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

class GenericBase { f<T extends Object>(x: T): int { return 11; } }
class OrdinaryChild extends GenericBase { f(x: int): int { return 22; } }

class OrdinaryBase { f(x: int): int { return 31; } }
class GenericChild extends OrdinaryBase { f<T extends Object>(x: T): int { return 42; } }
class GenericArityChild extends GenericBase { f<T, U>(x: int): int { return 53; } }

function viaGeneric(x: GenericBase): int { return x.f<string>("a"); }
function viaOrdinary(x: OrdinaryBase): int { return x.f(7); }

function main() {
    const ordinary = new OrdinaryChild();
    const generic = new GenericChild();
    arktest.assertEQ(viaGeneric(ordinary), 11);
    arktest.assertEQ(ordinary.f(7), 22);
    arktest.assertEQ(viaOrdinary(generic), 31);
    arktest.assertEQ(generic.f<string>("a"), 42);

    const differentArity = new GenericArityChild();
    arktest.assertEQ(viaGeneric(differentArity), 11);
    arktest.assertEQ(differentArity.f<string, int>(7), 53);
}
