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

class RelationPredicateLeft {}
class RelationPredicateRight {}
let relationPredicateEffects: int = 0;
function relationPredicateValue(value: Object | null): Object | null {
    relationPredicateEffects++;
    return value;
}
function relationPredicateTest(value: Object | null | undefined): boolean {
    return value instanceof RelationPredicateLeft;
}
function relationPredicateEquality(left: Object | null | undefined, right: Object | null | undefined): boolean {
    return left === right;
}
function relationPredicateOr(value: Object | null): Object {
    return (relationPredicateValue(value) || relationPredicateValue(new RelationPredicateRight()))!;
}
function relationPredicateAnd(value: Object | null): Object | null {
    return relationPredicateValue(value) && relationPredicateValue(new RelationPredicateRight());
}
function main(): void {
    const left = new RelationPredicateLeft();
    arktest.assertTrue(relationPredicateTest(left));
    arktest.assertFalse(relationPredicateTest(null));
    arktest.assertFalse(relationPredicateTest(undefined));
    arktest.assertFalse(relationPredicateEquality(null, undefined));
    arktest.assertTrue(relationPredicateEquality(left, left));
    arktest.assertFalse(relationPredicateEquality(left, new RelationPredicateRight()));
    relationPredicateEffects = 0;
    arktest.assertEQ(relationPredicateOr(left), left);
    arktest.assertEQ(relationPredicateEffects, 1);
    relationPredicateEffects = 0;
    arktest.assertTrue(relationPredicateOr(null) instanceof RelationPredicateRight);
    arktest.assertEQ(relationPredicateEffects, 2);
    relationPredicateEffects = 0;
    arktest.assertEQ(relationPredicateAnd(null), null);
    arktest.assertEQ(relationPredicateEffects, 1);
}
