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

enum Index { Zero = 0 }
class Lookup<K> { $_get(key: K): string { return "value"; } }

function differentEnumConversion(xs: FixedArray<int> | Lookup<Object>, i: Index) {
    return xs[/* @@ enum */i];
}

function differentNumericConversion(xs: FixedArray<int> | Lookup<double>, i: int) {
    return xs[/* @@ numeric */i];
}

/* @@@ enum Error Semantic error ESE0251: Cannot find index access method with the required signature. */
/* @@@ numeric Error Semantic error ESE0251: Cannot find index access method with the required signature. */
