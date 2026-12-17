/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

type MapType = Map<Numeric, string>

function getMap(): MapType {
    let map: MapType = new MapType
    map.set(7.0, "A")
    return map
}

function testMapHas() {
    let map: MapType = getMap()
    // NOTE(dkofanov): #28334 irtoc intrinsic broken for integers other than 'int'
    // arktest.assertTrue(map.has((7).toByte()), "map.has((7).toByte())")
    arktest.assertTrue(map.has(7.0), "map.has(7.0)")
}

function testMapGet() {
    let map: MapType = getMap()
    // NOTE(dkofanov): #28334 irtoc intrinsic broken for integers other than 'int'
    // arktest.assertTrue(map.get((7).toByte()) == "A", "map.get((7).toByte())")
    arktest.assertTrue(map.get(7.0) == "A", "map.get(7.0)")
}

function testMapDelete() {
    // NOTE(dkofanov): #28334 irtoc intrinsic broken for integers other than 'int'
    // let map_1: MapType = getMap()
    // map_1.delete((7).toByte())
    // arktest.assertTrue(map_1.size == 0, "map.delete((7).toByte())")

    let map_2: MapType = getMap()
    map_2.delete(7.0)
    arktest.assertTrue(map_2.size == 0, "map.delete(7.0)")
}

type SetType = Set<Numeric>

function getSet(): SetType {
    let set: SetType = new SetType
    set.add(7.0)
    return set
}

function testSetHas() {
    let set: SetType = getSet()
    // NOTE(dkofanov): #28334 irtoc intrinsic broken for integers other than 'int'
    // arktest.assertTrue(set.has((7).toByte()), "set.has((7).toByte())")
    arktest.assertTrue(set.has(7.0), "set.has(7.0)")
}

function testSetDelete() {
    // NOTE(dkofanov): #28334 irtoc intrinsic broken for integers other than 'int'
    // let set_1: SetType = getSet()
    // set_1.delete((7).toByte())
    // arktest.assertTrue(set_1.size == 0, "set.delete((7).toByte())")

    let set_2: SetType = getSet()
    set_2.delete(7.0)
    arktest.assertTrue(set_2.size == 0, "set.delete(7.0)")
}

class A<T> {
    f: T
    constructor(p: T) {
        this.f = p
    }
    put(p: T) {
        this.f = p
    }
}

class B<T> extends A<T> {
    constructor(p: T) {
        super(p)
    }
    meth(): T {
        return this.f
    }
}

function testMapLiteral() {
    let b: B<Map<Numeric, string>> = new B<Map<Numeric, string>>({
        12345.0: "1 2 3 4 5",
        67890.0: "6 7 8 9 0",
    });
    arktest.assertEQ(b.meth().get(67890), "6 7 8 9 0")
}

function main() {
    let testSuite = new arktest.ArkTestsuite("Map/Set 7/7.0");
    testSuite.addTest("Map test has", testMapHas);
    testSuite.addTest("Map test get", testMapGet);
    testSuite.addTest("Map test delete", testMapDelete);
    testSuite.addTest("Set test has", testSetHas);
    testSuite.addTest("Set test delete", testSetDelete);
    testSuite.addTest("Map literal", testMapLiteral);
    return testSuite.run()
}
