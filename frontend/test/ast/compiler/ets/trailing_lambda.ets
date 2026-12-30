/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

interface A<T> {}

class Obb {
    public static foos<T = undefined>(a : A<T>) : A<T> {
        return a;
    }
    public static collect(entries: Iterable<[string, Any]>): void {}
}
Obb.foos(){}


const obb = new Obb();
obb.collect() {}

/* @@? 24:11 Error Semantic error ESE0046: Argument 1 has type '(() => undefined)'. Expected 'A<undefined>'. */
/* @@? 28:15 Error Semantic error ESE0046: Argument 1 has type '(() => undefined)'. Expected 'Iterable<[String, Any]>'. */
/* @@? 28:5 Error Semantic error ESE0207: 'collect' is a static member of 'Obb'. */
