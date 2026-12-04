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

function afterMiss<T extends long | float>(x: T, y: string | double | undefined): string | undefined {
    if (x !== y) { return /* @@ different */y; }
    return undefined;
}

/* @@@ different Error Semantic error ESE0091: Type 'String|Double|undefined' is not compatible with the enclosing method's return type 'String|undefined' */
