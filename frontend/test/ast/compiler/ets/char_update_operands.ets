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

function update(value: char, boxed: Char): void {
    ++/* @@ prefix */value;
    /* @@ postfix */value++;
    --/* @@ decrement */boxed;
    /* @@ boxed_postfix */boxed--;
}
function add(left: char, right: char): void {
    const sum = /* @@ addition */left + right;
}
function bounded<T extends char>(value: T): void {
    /* @@ generic */value++;
}

/* @@@ prefix Error Semantic error ESE0066: This operator requires a numeric operand. */
/* @@@ postfix Error Semantic error ESE0066: This operator requires a numeric operand. */
/* @@@ decrement Error Semantic error ESE0066: This operator requires a numeric operand. */
/* @@@ boxed_postfix Error Semantic error ESE0066: This operator requires a numeric operand. */
/* @@@ generic Error Semantic error ESE0066: This operator requires a numeric operand. */
/* @@@ addition Error Semantic error ESE0108: These operands cannot be added. */
