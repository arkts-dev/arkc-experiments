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

namespace Names {
    export type Id<X> = X
    export type Nest = Names.Id<Names.Nest[]> | int
    export type Other = int | Array<Names.Other>
}

function main(): void {
    let n: Names.Nest[] = [1]
    let m: Array<Names.Other> = [2]
    let nested: Names.Nest[] = [n]
    let other: Names.Other[] = [m]
    arktest.assertEQ((nested[0] as Names.Nest[])[0] as int, 1)
    arktest.assertEQ((other[0] as Names.Other[])[0] as int, 2)
}
