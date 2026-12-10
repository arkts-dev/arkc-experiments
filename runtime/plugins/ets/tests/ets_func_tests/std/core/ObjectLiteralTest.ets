/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

class Obj {
    b: number = 4
    c: number = 5
    s: string = 'somestringTest'
}

function testRecordLiteral(): void {
    const obj = new Obj()
    const newObj: Record<string, Any> = { "b": obj.b, "c": obj.c, "s": obj.s }
    arktest.assertEQ(newObj.size, 3)
    arktest.assertEQ(newObj["b"], obj.b)
    arktest.assertEQ(newObj["c"], obj.c)
    arktest.assertEQ(newObj["s"], obj.s)

    arktest.assertEQ(Array.from(newObj.keys()).join("|"), "b|c|s")
}

function main(): int {
    const suite = new arktest.ArkTestsuite("Object literal of std.core.Record type tests")
    suite.addTest("Record literal contains declared values", testRecordLiteral)
    return suite.run()
}
