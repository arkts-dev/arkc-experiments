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

enum Code { First = 10, Second = 1 }
enum Label { A = "z", B = "a" }

function order(a: Code, b: Code, s: Label, t: Label) {
    const less = /* @@ less */a < b;
    const greater = /* @@ greater */s > t;
    const left = /* @@ left */a <= 10;
    const right = /* @@ right */"a" >= t;
    const byNumber = a.valueOf() < b.valueOf();
    const byText = s.valueOf() > t.valueOf();
}

/* @@@ less Error Semantic error ESE0105: Operator '<' cannot be applied to types 'Code' and 'Code'. */
/* @@@ greater Error Semantic error ESE0105: Operator '>' cannot be applied to types 'Label' and 'Label'. */
/* @@@ left Error Semantic error ESE0105: Operator '<=' cannot be applied to types 'Code' and 'Int'. */
/* @@@ right Error Semantic error ESE0105: Operator '>=' cannot be applied to types 'String' and 'Label'. */

function generic<T extends Code>(left: T, right: T): boolean {
    return /* @@ bounded */left < right;
}

/* @@@ bounded Error Semantic error ESE0105: Operator '<' cannot be applied to types 'T' and 'T'. */
