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

type Choice = "one" | "two";

function reads(s: string): void {
    if (s === "stop") { return; }
    let copy = s;
    const before: int = /* @@ before */copy;
    copy = "stop";
    const after: int = /* @@ after */copy;
}

function declared(s: string): void {
    let v: Choice = "one";
    v = /* @@ explicit */s;
}

function generic<T extends string>(s: T): T {
    if (s === "one") { return s; }
    let copy = s;
    copy = /* @@ generic */"another";
    return copy;
}

function copyUnion(input: Choice, flag: boolean): void {
    const saved: Choice = input;
    let direct = input;
    let throughConst = saved;
    let throughConditional = flag ? input : input;
    direct = /* @@ direct */"other";
    throughConst = /* @@ through_const */"other";
    throughConditional = /* @@ through_conditional */"other";
}

function copySingleton(input: Choice): void {
    if (input === "one") {
        const saved = input;
        let copy = saved;
        copy = /* @@ singleton */"two";
    }
}

function main() {}

/* @@@ before Error Semantic error ESE0318: Type '(String - "stop")' cannot be assigned to type 'Int' */
/* @@@ after Error Semantic error ESE0318: Type '"stop"' cannot be assigned to type 'Int' */
/* @@@ explicit Error Semantic error ESE0318: Type 'String' cannot be assigned to type '"one"|"two"' */
/* @@@ generic Error Semantic error ESE0318: Type '"another"' cannot be assigned to type '(T - "one")' */
/* @@@ direct Error Semantic error ESE0318: Type '"other"' cannot be assigned to type '"one"|"two"' */
/* @@@ through_const Error Semantic error ESE0318: Type '"other"' cannot be assigned to type '"one"|"two"' */
/* @@@ through_conditional Error Semantic error ESE0318: Type '"other"' cannot be assigned to type '"one"|"two"' */
/* @@@ singleton Error Semantic error ESE0318: Type '"two"' cannot be assigned to type '"one"' */
