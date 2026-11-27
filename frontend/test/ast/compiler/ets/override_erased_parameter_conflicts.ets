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

// Mutable tuple applications have different source parameter contracts even
// though their runtime tuple class is the same.
class TupleParent {
    read(value: [Object, int]): int { return 11; }
}
class TupleChild extends TupleParent {
    read/* @@ tuple */(value: [string, int]): int { return 22; }
}

// String literals erase to String. Narrowing an inherited input contract does
// not establish a source override.
class StringParent {
    read(value: string): int { return 11; }
}
class LiteralChild extends StringParent {
    read/* @@ literal */(value: "some str"): int { return 22; }
}

// Both symbolic parameters erase to the same bound; satisfying their bounds
// does not make T and U interchangeable in the generic declaration.
class GenericParent<T, U> {
    protected read(value: T): int { return 11; }
}
class GenericChild<T, U> extends GenericParent<T, U> {
    protected read/* @@ generic */(value: U): int { return 22; }
}

/* @@@ tuple Error Semantic error ESE293850: Method 'read' in 'TupleChild' conflicts with an inherited method at runtime. */
/* @@@ literal Error Semantic error ESE293850: Method 'read' in 'LiteralChild' conflicts with an inherited method at runtime. */
/* @@@ generic Error Semantic error ESE293850: Method 'read' in 'GenericChild<T,U>' conflicts with an inherited method at runtime. */
