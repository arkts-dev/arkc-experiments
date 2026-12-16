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

interface Style { gap?: number }
class Theme { readonly gap: int = 10 }

function style(compact: boolean, theme: Theme): Style {
    return { gap: compact ? 6 : theme.gap };
}

function nested(first: boolean, second: boolean, n: int, x: double): double | undefined {
    return first ? (second ? n : x) : undefined;
}

function accept(value: double | string): Object {
    return value;
}

function check(flag: boolean, n: int, x: double): void {
    const gap = style(flag, new Theme()).gap;
    arktest.assertTrue(gap instanceof Double);
    arktest.assertEQ(gap, flag ? 6.0 : 10.0);
    arktest.assertEQ(accept(flag ? n : "text") instanceof Double, flag);
    const widened: double | undefined = flag ? n : x;
    arktest.assertTrue(widened instanceof Double);
    const unchanged: double | int | undefined = flag ? n : x;
    arktest.assertEQ(unchanged instanceof Int, flag);
}

function main(): void {
    check(true, 7, 1.5);
    check(false, 7, 1.5);
    arktest.assertEQ(nested(true, true, 7, 1.5), 7.0);
    arktest.assertEQ(nested(true, false, 7, 1.5), 1.5);
    arktest.assertEQ(nested(false, true, 7, 1.5), undefined);
}
