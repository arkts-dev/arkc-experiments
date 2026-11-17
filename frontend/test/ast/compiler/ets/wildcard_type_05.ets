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

class C {}

interface  X<T extends C> {
    read(): T;
    write(P: T): void;
    prop: T;
}

function bar(obj: object) {
    if (obj instanceof X) {
        let read: C = obj.read();
        let property: C = obj.prop;
        obj.prop = /* @@ label */obj.read();
        obj.prop = /* @@ propertyWrite */obj.prop;
    }
}


/* @@@ label Error Semantic error ESE0318: Type 'C' cannot be assigned to type '*' */
/* @@@ propertyWrite Error Semantic error ESE0318: Type 'C' cannot be assigned to type '*' */
