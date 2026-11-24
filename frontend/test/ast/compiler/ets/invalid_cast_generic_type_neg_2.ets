/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

function foo<X extends short, Y extends short>(/* @@ label1 */v: X = /* @@ label2 */1 as (X | Y)){}

/* @@? 16:63 Error Semantic error ESE0318: Type 'X|Y' cannot be assigned to type 'X' */
// A Short passes the carrier check. The erased check cannot establish either binder.
function checkedCarrier<X extends short, Y extends short>(value: Short): X | Y {
    return /* @@ erased */value as (X | Y);
}
/* @@@ erased Warning Warning W369037: Unchecked cast from 'Short' to 'X|Y'. */
