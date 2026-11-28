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

class FixedParent { read(value: int[]): int { return value[0]; } }
class FixedChild extends FixedParent {
    override read(value: int[]): int { return value[0] + 1; }
}
class RestParent { read(...value: int[]): int { return value.length; } }
class RestChild extends RestParent {
    override read(...value: int[]): int { return value.length + 10; }
}
function fixed(value: FixedParent): int { return value.read([7]); }
function rest(value: RestParent): int { return value.read(1, 2, 3); }

// The second overload has a scalar prefix AND a rest slot, so its emitted
// parameter list has two slots and cannot collide with the one-slot overload.
class DistinctArity {
    read(value: int[]): int { return value[0]; }
    read(prefix: int, ...value: string[]): int { return prefix + value.length; }
}
// Different tuple arities have different runtime tuple classes. Both overloads
// must survive emission even though each parameter list occupies one slot.
class DistinctTuples {
    read(value: [int, string]): int { return 2; }
    read(...value: [int, string, boolean]): int { return 3; }
}
// A nullable boxed parameter uses a reference slot. The ordinary numeric
// parameter uses a scalar slot even though both source types box to Double.
class NullableParameter {
    read(value: double | undefined): int { return value == undefined ? 0 : 1; }
    read(value: double): int { return 2; }
}
// The reverse declaration order makes the scalar overload reachable as well.
class PrimitiveFirst {
    read(value: double): int { return 2; }
    read(value: double | undefined): int { return value == undefined ? 0 : 1; }
}
function nullable(value: NullableParameter, input: double | undefined): int { return value.read(input); }
function primitive(value: PrimitiveFirst, input: double): int { return value.read(input); }
function nullableSecond(value: PrimitiveFirst, input: double | undefined): int { return value.read(input); }
function main(): void {
    arktest.assertEQ(fixed(new FixedChild()), 8);
    arktest.assertEQ(rest(new RestChild()), 13);
    const arity = new DistinctArity();
    arktest.assertEQ(arity.read([7]), 7);
    arktest.assertEQ(arity.read(3, "a", "b"), 5);
    const tuples = new DistinctTuples();
    arktest.assertEQ(tuples.read([1, "a"]), 2);
    arktest.assertEQ(tuples.read(1, "a", true), 3);
    const parameters = new NullableParameter();
    arktest.assertEQ(nullable(parameters, undefined), 0);
    arktest.assertEQ(nullable(parameters, 1.0), 1);
    const reverse = new PrimitiveFirst();
    arktest.assertEQ(primitive(reverse, 1.0), 2);
    arktest.assertEQ(nullableSecond(reverse, undefined), 0);
    arktest.assertEQ(nullableSecond(reverse, 1.0), 1);
}
