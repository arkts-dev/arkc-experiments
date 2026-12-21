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

// Both parameter forms emit one Array slot, but their source input contracts differ.
class FixedParent { read(value: int[]): int { return 11; } }
class RestChild extends FixedParent {
    /* @@ fixed_to_rest */read(...value: string[]): int { return value[0].length; }
}
class RestParent { read(...value: int[]): int { return 11; } }
class FixedChild extends RestParent {
    /* @@ rest_to_fixed */read(value: string[]): int { return value[0].length; }
}
// Equal element types do not establish a source override between a fixed
// array parameter and a rest parameter. Their different call contracts still
// occupy the same runtime slot, so silently replacing the inherited body is
// wrong even when the replacement happens to accept its array elements.
class SameElementRestChild extends FixedParent {
    /* @@ same_element_rest */read(...value: int[]): int { return value[0] + 20; }
}
class SameElementFixedChild extends RestParent {
    /* @@ same_element_fixed */read(value: int[]): int { return value.length + 30; }
}
class PrefixParent { read(prefix: int, value: int[]): int { return 11; } }
class PrefixChild extends PrefixParent {
    /* @@ prefix */read(prefix: int, ...value: string[]): int { return value[0].length; }
}
class GenericParent<T> { read(value: T[]): int { return 11; } }
class AppliedChild extends GenericParent<int> {
    /* @@ applied */read(...value: string[]): int { return value[0].length; }
}
// A tuple rest also occupies one slot: Tuple2, not two positional VM parameters.
class TupleParent { read(value: [int, string]): int { return 11; } }
class TupleChild extends TupleParent {
    /* @@ tuple */read(...value: [string, int]): int { return value[0].length; }
}

/* @@@ fixed_to_rest Error Semantic error ESE293850: Method 'read' in 'RestChild' conflicts with an inherited method at runtime. */
/* @@@ rest_to_fixed Error Semantic error ESE293850: Method 'read' in 'FixedChild' conflicts with an inherited method at runtime. */
/* @@@ same_element_rest Error Semantic error ESE293850: Method 'read' in 'SameElementRestChild' conflicts with an inherited method at runtime. */
/* @@@ same_element_fixed Error Semantic error ESE293850: Method 'read' in 'SameElementFixedChild' conflicts with an inherited method at runtime. */
/* @@@ prefix Error Semantic error ESE293850: Method 'read' in 'PrefixChild' conflicts with an inherited method at runtime. */
/* @@@ applied Error Semantic error ESE293850: Method 'read' in 'AppliedChild' conflicts with an inherited method at runtime. */
/* @@@ tuple Error Semantic error ESE293850: Method 'read' in 'TupleChild' conflicts with an inherited method at runtime. */
