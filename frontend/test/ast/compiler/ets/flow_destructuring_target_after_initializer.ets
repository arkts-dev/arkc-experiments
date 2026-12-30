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

class Cell { value: int = 0; }
function elements(): [int] { return [1]; }

function replacedReceiver(): void {
    let target: Cell | undefined = new Cell();
    [/* @@ replaced_receiver */target.value] = (target = undefined) === undefined ? elements() : elements();
}

/* @@@ replaced_receiver Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function replacedLiteralReceiver(): void {
    let target: Cell | undefined = new Cell();
    let saved: Cell | undefined;
    [/* @@ replaced_literal_receiver */target.value, saved] = [1, target = undefined];
}

class CallbackCell {
    step: (n: int) => int = (n: int) => n;
}

function missingParameterAnnotation(): void {
    let target: CallbackCell | undefined = undefined;
    let saved: CallbackCell | undefined;
    [target.step, saved] = [(/* @@ implicit_parameter */n) => n + 1, target = new CallbackCell()];
}

/* @@@ replaced_literal_receiver Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ implicit_parameter Error Semantic error ESE0132: Cannot infer the type of parameter 'n'. */
