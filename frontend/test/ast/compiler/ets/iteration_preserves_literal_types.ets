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

type Left = 'left';
type Right = 'right';

function iterate(values: Left[] | Right[]): void {
    for (const value of values) {}
}

function needsRight(value: Right): void {}

function main(): void {
    /* @@ call */needsRight(/* @@ argument */'left');
}

/* @@@ call Error Semantic error ESE0127: No matching call signature for needsRight("left") */
/* @@@ argument Error Semantic error ESE0046: Type '"left"' is not compatible with type '"right"' at index 1 */
