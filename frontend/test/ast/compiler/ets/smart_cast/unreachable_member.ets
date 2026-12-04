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

/* @@# SkipWarnings=true */

class Leaf {}

function statement(leaf: Leaf): int {
    if (false) {
        return leaf.missing();
    }
    return 7;
}

function conditional(leaf: Leaf): int {
    return false ? leaf.missing() : 7;
}

/* @@? 22:21 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */
/* @@? 28:25 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */
