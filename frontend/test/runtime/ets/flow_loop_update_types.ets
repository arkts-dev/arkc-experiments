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

function widths(limit: int): void {
    let b: byte | undefined = 127;
    let s: short | undefined = 32767;
    let i: int | undefined = 1;
    let l: long | undefined = 1;
    let f: float | undefined = 1;
    let d: double | undefined = 1;
    let bi: bigint | undefined = 1n;
    while (limit-- > 0) {
        arktest.assertEQ(Byte.toInt(++b), -128);
        arktest.assertEQ(Byte.toInt(--b), 127);
        arktest.assertEQ(Short.toInt(++s), -32768);
        arktest.assertEQ(Short.toInt(--s), 32767);
        arktest.assertEQ(++i, 2);
        arktest.assertEQ(i--, 2);
        arktest.assertEQ(++l, 2);
        arktest.assertEQ(l--, 2);
        arktest.assertEQ(++f, 2);
        arktest.assertEQ(f--, 2);
        arktest.assertEQ(++d, 2);
        arktest.assertEQ(d--, 2);
        arktest.assertEQ(++bi, 2n);
        arktest.assertEQ(bi--, 2n);
    }
    arktest.assertEQ(Byte.toInt(b), 127);
    arktest.assertEQ(Short.toInt(s), 32767);
    arktest.assertEQ(i, 1);
    arktest.assertEQ(l, 1);
    arktest.assertEQ(f, 1);
    arktest.assertEQ(d, 1);
    arktest.assertEQ(bi, 1n);
}
function main(): void {
    widths(0);
    widths(2);
}
