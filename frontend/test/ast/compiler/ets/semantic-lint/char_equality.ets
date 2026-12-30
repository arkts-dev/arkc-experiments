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

function compare(c: char, n: int, x: Any) {
    const direct = /* @@ direct */c == n;
    const reversed = /* @@ reversed */n !== c;
    const literal = /* @@ literal */c'a' === 97;
    const possible = c == x;
    // @SuppressWarnings("constant-condition")
    const silent = n == c;
}

/* @@@ direct Warning Warning W378312: This condition is always false. */
/* @@@ reversed Warning Warning W378312: This condition is always true. */
/* @@@ literal Warning Warning W378312: This condition is always false. */
