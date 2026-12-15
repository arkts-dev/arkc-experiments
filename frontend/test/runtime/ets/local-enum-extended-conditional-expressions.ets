/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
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

enum Color { Red, Green, Blue = 0}

function main(): void {
    arktest.assertTrue(Color.Red ? true : false)
    arktest.assertTrue(Color.Green ? true : false)
    arktest.assertFalse(!Color.Green)
    arktest.assertTrue(Color.Blue ? true : false)
    let visits = 0
    while (Color.Red) { visits++; break }
    while (Color.Green) { visits++; break }
    while (Color.Blue) { visits++; break }
    arktest.assertEQ(visits, 3)
    let i = 0
    do { i++; if (i == 2) break } while (Color.Red)
    arktest.assertEQ(i, 2)
    i = 0
    do { i++; if (i == 2) break } while (Color.Green)
    arktest.assertEQ(i, 2)
    i = 0
    do { i++; if (i == 2) break } while (Color.Blue)
    arktest.assertEQ(i, 2)
    visits = 0
    for (; Color.Red;) { visits++; break }
    for (; Color.Green;) { visits++; break }
    for (; Color.Blue;) { visits++; break }
    arktest.assertEQ(visits, 3)
    if (Color.Red) { visits++ }
    if (Color.Green) { visits++ }
    if (Color.Blue) { visits++ }
    arktest.assertEQ(visits, 6)
}
