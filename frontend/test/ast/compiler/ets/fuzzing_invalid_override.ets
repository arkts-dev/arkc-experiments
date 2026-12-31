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

interface ReadonlyHashMap<K, V> extends Iterable<[K, V]> {
    forEach(callbackFn: (value: V, key: K, map: ReadonlyHashMap<K, V>) => void): void;
}

export default class HashMap<K, V> implements ReadonlyHashMap<K, V> {
    forEach(this.type === XmlDynamicType.START_AND_ATTRIBUTES): void {
        this.buckets.forEach((value: V, key: K) => {
            callbackFn(value, key, this);
        });
    }
}


/* @@? 20:22 Error Semantic error ESE0190: 'HashMap' must implement abstract method 'forEach(callbackFn: ((p1: V, p2: K, p3: ReadonlyHashMap<K,V>) => undefined)): undefined' from 'ReadonlyHashMap'. */
/* @@? 20:47 Error Semantic error ESE1236581: An exported declaration refers to the unexported type 'ReadonlyHashMap' declared at fuzzing_invalid_override.ets:16:11. */
/* @@? 21:5 Error Semantic error ESE71336: Exported function 'forEach' requires a type annotation. */
/* @@? 21:12 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 21:17 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 21:17 Error Syntax error ESY0099: The 'this' parameter requires an explicit type. */
/* @@? 21:17 Error Syntax error ESY0227: Unexpected token '.'. */
/* @@? 21:22 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 21:23 Error Syntax error ESY0227: Unexpected token '==='. */
/* @@? 21:41 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 21:41 Error Syntax error ESY0227: Unexpected token '.'. */
/* @@? 21:62 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 21:62 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 21:63 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 21:69 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 21:70 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 22:9 Error Syntax error ESY0227: Unexpected token 'this'. */
/* @@? 22:13 Error Syntax error ESY0227: Unexpected token '.'. */
/* @@? 22:21 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 22:21 Error Syntax error ESY0227: Unexpected token '.'. */
/* @@? 22:22 Error Semantic error ESE71336: Exported function 'forEach' requires a type annotation. */
/* @@? 22:30 Error Syntax error ESY0112: Expected an identifier. */
/* @@? 22:30 Error Syntax error ESY103145: Call signatures are not supported in object types. */
/* @@? 22:30 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 22:30 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 22:49 Error Syntax error ESY0227: Unexpected token '=>'. */
/* @@? 22:52 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 23:13 Error Semantic error ESE71336: Exported function 'callbackFn' requires a type annotation. */
/* @@? 23:23 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 23:29 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 23:34 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 23:40 Error Syntax error ESY0099: The 'this' parameter requires an explicit type. */
/* @@? 24:10 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 25:5 Error Syntax error ESY0227: Unexpected token '}'. */
/* @@? 26:1 Error Syntax error ESY0227: Unexpected token '}'. */
