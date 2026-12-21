/**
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

module typed_assignment_conversions

enum Label { Name = "name" }

interface Layout {
    gap: double | undefined
    title: string | undefined
}

function layout(space: int, label: Label): Layout {
    return { gap: space, title: label }
}

function main(): void {
    const actual = layout(3, Label.Name)
    const gap = actual.gap
    arktest.assertTrue(gap instanceof double)
    arktest.assertEQ(gap, 3.0)
    arktest.assertEQ(actual.title, "name")
}
