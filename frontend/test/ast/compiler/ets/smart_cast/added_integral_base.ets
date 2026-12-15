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

import { Entry, UpdatedEntry } from "./library_types";

function value(x: Entry | int): int {
    if (x instanceof Integral) { return /* @@ value */x; }
    return 0;
}

function valueUpdated(x: UpdatedEntry | int): int {
    if (x instanceof Integral) { return /* @@ updated */x; }
    return 0;
}

function membership(x: Entry): Integral | undefined {
    if (x instanceof Integral) { return x; }
    return undefined;
}

/* @@@ value Error Semantic error ESE0091: Type '(Entry & Integral)|Int' is not compatible with the enclosing method's return type 'Int' */
/* @@@ updated Error Semantic error ESE0091: Type 'UpdatedEntry|Int' is not compatible with the enclosing method's return type 'Int' */
