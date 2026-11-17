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

enum Multiple { A = 'a', B = 'b' }
enum Single { A = 'a' }

function enumValue(value: Multiple): 'a' {
    return /* @@ value */value;
}

function enumMember(): 'a' {
    return /* @@ member */Multiple.A;
}

function singleMember(): 'a' {
    return /* @@ single */Single.A;
}

function main(): void {}

/* @@@ value Error Semantic error ESE0091: Type 'Multiple' is not compatible with the enclosing method's return type '"a"' */
/* @@@ member Error Semantic error ESE0091: Type 'Multiple' is not compatible with the enclosing method's return type '"a"' */
/* @@@ single Error Semantic error ESE0091: Type 'Single' is not compatible with the enclosing method's return type '"a"' */
