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

final class One {
    readonly kind: string = "one";
    readonly text: string | undefined = undefined;
    value(): int { return 1; }
}
final class Two { readonly kind: string = "two"; }

function field(x: One): string {
    if (x.text !== undefined) { return /* @@ field */x.text; }
    return "";
}
function receiver(x: One | Two): int {
    const one = x.kind === "one";
    if (one) { return x.value(); }
    return 0;
}
function called(x: string | undefined): string {
    const set = (): void => { x = "ok"; };
    set();
    return /* @@ called */x;
}
function uncalled(x: string | undefined): string {
    const clear = (): void => { x = undefined; };
    if (x !== undefined) { return /* @@ uncalled */x; }
    return "";
}

function throughOptionalReceiver(x: One | undefined): string {
    if (x?.text !== undefined) {
        x.value();
        return /* @@ reread */x.text;
    }
    return "";
}

function afterAssertion(x: One): string {
    x.text!;
    return /* @@ asserted */x.text;
}

/* @@@ field Error Semantic error ESE0091: Type 'String|undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ reread Error Semantic error ESE0091: Type 'String|undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ asserted Error Semantic error ESE0091: Type 'String|undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ called Error Semantic error ESE0091: Type 'String|undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ uncalled Error Semantic error ESE0091: Type 'String|undefined' is not compatible with the enclosing method's return type 'String' */
/* @@? 29:25 Error Semantic error ESE0087: Property 'value' does not exist on type 'Two' */

function replacedAfterSelection(x: string | undefined, flag: boolean): string {
    const saved = (flag ? x : undefined) === "yes";
    if (flag) { x = undefined; }
    if (saved) { return /* @@ replaced */x; }
    return "";
}

/* @@@ replaced Error Semantic error ESE0091: Type 'undefined' is not compatible with the enclosing method's return type 'String' */

function missing(): undefined { return undefined; }

function replacedAfterComparison(x: string | undefined): string {
    const present = x !== missing();
    x = undefined;
    if (present) { return /* @@ replacedAfterComparison */x; }
    return "";
}

/* @@@ replacedAfterComparison Error Semantic error ESE0091: Type 'undefined' is not compatible with the enclosing method's return type 'String' */
