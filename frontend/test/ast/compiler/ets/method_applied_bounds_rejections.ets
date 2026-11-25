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

interface Tagged<K, V> {}
class IntTag implements Tagged<int, IntTag> {}
class Applied<T> {
    take<U extends T>(value: U): U { return value; }
    recursive<U extends Tagged<T, U>>(value: U): U { return value; }
}
function wrongText(value: Applied<string>): int {
    return /* @@ text */value.take<int>(1);
}
function wrongInt(value: Applied<int>): string {
    return /* @@ integer */value.take<string>("wrong");
}
function wrongRecursive(value: Applied<string>, tag: IntTag): IntTag {
    return /* @@ recursive */value.recursive<IntTag>(tag);
}
class CannotWeaken<T> {
    wrong<U extends T>(value: T): U { return /* @@ weaken */value; }
}

/* @@@ text Error Semantic error ESE0127: No matching call signature for take(Int) */
/* @@@ text Error Semantic error ESE0228: Type argument 'Int' should be a subtype of 'String' constraint */
/* @@@ integer Error Semantic error ESE0127: No matching call signature for take("wrong") */
/* @@@ integer Error Semantic error ESE0228: Type argument 'String' should be a subtype of 'Int' constraint */
/* @@@ recursive Error Semantic error ESE0127: No matching call signature for recursive(IntTag) */
/* @@@ recursive Error Semantic error ESE0228: Type argument 'IntTag' should be a subtype of 'Tagged<String,IntTag>' constraint */
/* @@@ weaken Error Semantic error ESE0091: Type 'T' is not compatible with the enclosing method's return type 'U' */
