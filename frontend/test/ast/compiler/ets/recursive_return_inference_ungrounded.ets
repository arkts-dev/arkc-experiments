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

function /* @@ loop */loop() { return loop(); }

/* @@@ loop Error Semantic error ESE292623: Recursive function 'loop' requires an explicit return type. */

function /* @@ base */base(n: int) {
    if (n <= 0) { return 0; }
    return base(n - 1) + 1;
}

function /* @@ recurse */recurse(n: int) {
    if (n > 0) { return recurse(n - 1) + 1; }
    return 0;
}

/* @@@ base Error Semantic error ESE292623: Recursive function 'base' requires an explicit return type. */
/* @@@ recurse Error Semantic error ESE292623: Recursive function 'recurse' requires an explicit return type. */
