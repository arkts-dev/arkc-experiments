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

enum Code { First = 1, Other = 1 }
enum Token { Empty = "" }

function check(code: Code, token: Token, other: Code, value: Any) {
    const numeric = /* @@ numeric */code === 1;
    const text = /* @@ text */"" != token;
    const possible = code == other;
    const erased = token === value;
    const payload = code.valueOf() == 1;
    // @SuppressWarnings("typeof-comparison")
    const tag = /* @@ tag */typeof token == "string";
    // @SuppressWarnings("constant-condition")
    const silent = 1 == code;
}

/* @@@ numeric Warning Warning W378312: This test is always false. */
/* @@@ text Warning Warning W378312: This test is always true. */
/* @@@ tag Warning Warning W378312: This test is always false. */
