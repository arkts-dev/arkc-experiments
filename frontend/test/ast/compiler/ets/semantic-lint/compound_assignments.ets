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

function narrow(i: int, n: long, f: float, d: double, b: byte): void {
    /* @@ truncate */i += d;
    /* @@ highBits */i *= n;
    /* @@ round */f -= d;
    /* @@ small */b += i;
    // @SuppressWarnings("narrowing-assignment")
    i -= d;
    n += i;
    d /= f;
}

/* @@@ truncate Warning Warning W502243: This compound assignment narrows the result from 'double' to 'int'. */
/* @@@ highBits Warning Warning W502243: This compound assignment narrows the result from 'long' to 'int'. */
/* @@@ round Warning Warning W502243: This compound assignment narrows the result from 'double' to 'float'. */
/* @@@ small Warning Warning W502243: This compound assignment narrows the result from 'int' to 'byte'. */
