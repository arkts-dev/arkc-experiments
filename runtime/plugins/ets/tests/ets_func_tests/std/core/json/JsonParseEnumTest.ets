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

import { Type } from "arkruntime";

enum EnumTestIntegar:double {
    e1 = 2.0,
    e2 = 1.23,
    e3 = 5.1,
}

enum EnumTestStr {
    s1 = 'abc',
    s2 = 'def',
}

class TestIntegar {
    t1:EnumTestIntegar = EnumTestIntegar.e1
    t2:EnumTestStr = EnumTestStr.s1
}

class TestStr {
    t1: TestIntegar = new TestIntegar()
    t2: EnumTestStr = EnumTestStr.s2    
}

function jsonParseEnumForClass(): void {
    let integarObj = new TestIntegar()
    let strObj = new TestStr()
    integarObj.t1 = EnumTestIntegar.e2
    integarObj.t2 = EnumTestStr.s2
    strObj.t1.t1 = EnumTestIntegar.e3
    let integarJson = JSON.stringify(integarObj)
    let strJson = JSON.stringify(strObj)
    let parsedIntegarObj = JSON.parse<TestIntegar>(integarJson, Type.from<TestIntegar>()) as TestIntegar
    let parsedStrObj = JSON.parse<TestStr>(strJson, Type.from<TestStr>()) as TestStr
    arktest.assertEQ(parsedIntegarObj.t1, EnumTestIntegar.e2)
    arktest.assertEQ(parsedIntegarObj.t2, EnumTestStr.s2)
    arktest.assertEQ(parsedStrObj.t1.t1, EnumTestIntegar.e3)
    arktest.assertEQ(parsedStrObj.t1.t2, EnumTestStr.s1)
    arktest.assertEQ(parsedStrObj.t2, EnumTestStr.s2)
}

function jsonParseForPureEnum(): void {
    let enumIntJson = JSON.stringify(EnumTestIntegar.e1)
    let enumStrJson = JSON.stringify(EnumTestStr.s1)
    let parsedEnumInt = JSON.parse<EnumTestIntegar>(enumIntJson, Type.from<EnumTestIntegar>()) as EnumTestIntegar
    let parsedEnumStr = JSON.parse<EnumTestStr>(enumStrJson, Type.from<EnumTestStr>()) as EnumTestStr
    arktest.assertEQ(parsedEnumInt, EnumTestIntegar.e1)
    arktest.assertEQ(parsedEnumStr, EnumTestStr.s1)
}

enum Wide: long { Low = 9007199254740992, High = 9007199254740993 }
enum Rounded: float { Value = 1.23f }

function jsonParseNumericPayload(): void {
    for (const entry of Wide.values()) {
        arktest.assertEQ(JSON.parse<Wide>(JSON.stringify(entry), Type.from<Wide>()), entry)
    }
    const text = JSON.stringify(Rounded.Value)
    arktest.assertEQ(JSON.parse<Rounded>(text, Type.from<Rounded>()), Rounded.Value)
    arktest.expectError(() => { JSON.parse<Wide>('1', Type.from<Wide>()) })
    arktest.expectError(() => { JSON.parse<EnumTestStr>('"missing"', Type.from<EnumTestStr>()) })
}

function main(): int {
    const suite = new arktest.ArkTestsuite('JSON.parse enum values')
    suite.addTest('JSON.parse for Class with Enum', jsonParseEnumForClass);
    suite.addTest('JSON.parse for pure Enum', jsonParseForPureEnum);

    suite.addTest('Numeric payload precision', jsonParseNumericPayload);
    return suite.run()
}
