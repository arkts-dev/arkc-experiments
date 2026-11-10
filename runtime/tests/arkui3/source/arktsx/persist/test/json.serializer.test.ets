/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { assert, suite, test } from '@koalaui/harness'
import { JsonConverter, JsonSerializer, Serializer } from 'arktsx.persist'

export const JSON_SERIALIZER_TEST: string = 'json.serializer.test.ets'

function testArray<T>(serializer: Serializer<Array<T>>, ...value: T[]) {
    const serialized = serializer.serialize(value)
    const deserialized = serializer.deserialize(serialized)
    assert.deepEqual(deserialized, value)
    assert.notEqual(deserialized, value)
}

function testMap<K, V>(serializer: Serializer<Map<K, V>>, value: Map<K, V>) {
    const serialized = serializer.serialize(value)
    const deserialized = serializer.deserialize(serialized)
    assert.equal(deserialized.size, value.size)
    assert.notEqual(deserialized, value)
    value.forEach((v: V, k: K) => {
        assert.isTrue(deserialized.has(k))
        assert.equal(deserialized.get(k), v)
    })
}

function testOne<T>(serializer: Serializer<T>, value: T) {
    const serialized = serializer.serialize(value)
    const deserialized = serializer.deserialize(serialized)
    assert.equal(deserialized, value)
}

function testAll<T>(serializer: Serializer<T>, ...values: T[]) {
    for (const value of values) {
        testOne(serializer, value)
    }
}

export function main(): void {
    suite('JsonSerializer') {

        suite('string') {

            test('asString should serialize string values') {
                testAll(JsonSerializer.asString, '', 'simple', 'with spaces', 'with "double quotes"', 'with \'single quotes\'', 'unicode \u4e2d\u6587')
            }

            test('asStringEx should serialize undefined too') {
                testAll(JsonSerializer.asStringEx, '', undefined, 'simple', 'with spaces', 'with "double quotes"', 'with \'single quotes\'', 'unicode \u4e2d\u6587')
            }
        }

        suite('number') {

            test('asNumber should serialize number values') {
                testAll(JsonSerializer.asNumber, 0, 1, -1, 0.5, 3.14159, 1e10, -1e-10)
            }

            test('asNumberEx should serialize undefined too') {
                testAll(JsonSerializer.asNumberEx, 0, undefined, 1, -1, 0.5, 3.14159, 1e10, -1e-10)
            }

            test('asNumber should serialize NaN via null') {
                const serializer = JsonSerializer.asNumber
                const serialized = serializer.serialize(NaN)
                const deserialized = serializer.deserialize(serialized)
                assert.notEqual(deserialized, deserialized) // because NaN != NaN
                if (!isNaN(deserialized)) assert.fail(`actual '${deserialized}' is not NaN unexpectedly`)
            }

            test.expectFailure('JSON spec: need extension!', 'serialize positive infinity') {
                testOne(JsonSerializer.asNumber, Number.POSITIVE_INFINITY)
            }

            test.expectFailure('JSON spec: need extension!', 'serialize negative infinity') {
                testOne(JsonSerializer.asNumber, Number.NEGATIVE_INFINITY)
            }
        }

        suite('double') {

            test('asDouble should serialize double values') {
                testAll(JsonSerializer.asDouble, Double.MIN_VALUE, Double.MIN_SAFE_INTEGER, 0, Double.DELTA, Double.MAX_SAFE_INTEGER, Double.MAX_VALUE)
            }

            test('asDoubleEx should serialize undefined too') {
                testAll(JsonSerializer.asDoubleEx, Double.MIN_VALUE, Double.MIN_SAFE_INTEGER, 0, undefined, Double.DELTA, Double.MAX_SAFE_INTEGER, Double.MAX_VALUE)
            }
        }

        suite('float') {

            test('asFloat should serialize float values') {
                testAll(JsonSerializer.asFloat, Float.MIN_VALUE, 0, Float.DELTA, Float.MAX_SAFE_INTEGER, Float.MAX_VALUE)
            }

            test('asFloatEx should serialize undefined too') {
                testAll(JsonSerializer.asFloatEx, Float.MIN_VALUE, 0, undefined, Float.DELTA, Float.MAX_SAFE_INTEGER, Float.MAX_VALUE)
            }
        }

        suite('long') {

            test('asLong should serialize long values') {
                testAll(JsonSerializer.asLong, Long.MIN_VALUE, 0, Long.MAX_VALUE)
            }

            test('asLongEx should serialize undefined too') {
                testAll(JsonSerializer.asLongEx, Long.MIN_VALUE, 0, undefined, Long.MAX_VALUE)
            }
        }

        suite('int') {

            test('asInt should serialize int values') {
                testAll(JsonSerializer.asInt, Int.MIN_VALUE, 0, Int.MAX_VALUE)
            }

            test('asIntEx should serialize undefined too') {
                testAll(JsonSerializer.asIntEx, Int.MIN_VALUE, 0, undefined, Int.MAX_VALUE)
            }
        }

        suite('short') {

            test('asShort should serialize short values') {
                testAll(JsonSerializer.asShort, Short.MIN_VALUE, 0, Short.MAX_VALUE)
            }

            test('asShortEx should serialize undefined too') {
                testAll(JsonSerializer.asShortEx, Short.MIN_VALUE, 0, undefined, Short.MAX_VALUE)
            }
        }

        suite('byte') {

            test('asByte should serialize byte values') {
                testAll(JsonSerializer.asByte, Byte.MIN_VALUE, 0, Byte.MAX_VALUE)
            }

            test('asByteEx should serialize undefined too') {
                testAll(JsonSerializer.asByteEx, Byte.MIN_VALUE, 0, undefined, Byte.MAX_VALUE)
            }
        }

        suite('char') {

            test('asChar should serialize char values') {
                testAll(JsonSerializer.asChar, Char.MIN_VALUE, Char.HIGH_SURROGATE_MIN, Char.LOW_SURROGATE_MIN, Char.LOW_SURROGATE_MAX, Char.HIGH_SURROGATE_MAX, Char.MAX_VALUE)
            }

            test('asCharEx should serialize undefined too') {
                testAll(JsonSerializer.asCharEx, Char.MIN_VALUE, Char.HIGH_SURROGATE_MIN, Char.LOW_SURROGATE_MIN, undefined, Char.LOW_SURROGATE_MAX, Char.HIGH_SURROGATE_MAX, Char.MAX_VALUE)
            }

            test.expectFailure('JSON impl: ArkTS issue!', 'serialize double quote: "') {
                testOne(JsonSerializer.asChar, '"'.charAt(0))
            }

            test('serialize array of chars') {
                const serializer = JsonSerializer.create((json) => JsonConverter.toArray(json).map(JsonConverter.toChar))
                const chars = 'English ✅ Русский ⚠️ \0\b\t\n\v\f\r\'` ➡️ \x10\xFF ❌ \u1234\uFFFF'.getChars()
                testArray(serializer, ...chars)
            }
        }

        suite('boolean') {

            test('asBoolean should serialize boolean values') {
                testAll(JsonSerializer.asBoolean, true, false)
            }

            test('asBooleanEx should serialize undefined too') {
                testAll(JsonSerializer.asBooleanEx, true, undefined, false)
            }
        }

        suite('array') {

            test('asStringArray should serialize and deserialize string array') {
                testArray(JsonSerializer.asStringArray, 'a', 'b', 'c')
            }

            test('asStringArray should serialize empty array') {
                testArray(JsonSerializer.asStringArray)
            }

            test('asNumberArray should serialize and deserialize number array') {
                testArray(JsonSerializer.asNumberArray, 1, 2, 3.14)
            }

            test('asNumberArray should serialize empty array') {
                testArray(JsonSerializer.asNumberArray)
            }
        }

        suite('map') {

            test('asStringStringMap should serialize and deserialize string-string map') {
                const map = new Map<string, string>
                testMap(JsonSerializer.asStringStringMap, map)
                map.set('A', 'a')
                map.set('B', 'b')
                map.set('C', 'v')
                testMap(JsonSerializer.asStringStringMap, map)
            }

            test('asStringNumberMap should serialize and deserialize string-number map') {
                const map = new Map<string, number>
                testMap(JsonSerializer.asStringNumberMap, map)
                map.set('Zero', 0)
                map.set('Pi', 3.14)
                testMap(JsonSerializer.asStringNumberMap, map)
            }

            test('asNumberNumberMap should serialize and deserialize number-number map') {
                const map = new Map<number, number>
                testMap(JsonSerializer.asNumberNumberMap, map)
                map.set(1, 3.14)
                map.set(-1, 0.0)
                testMap(JsonSerializer.asNumberNumberMap, map)
            }
        }

        suite('find') {

            test('should find string serializer') {
                const value = 'test'
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asString)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asStringEx)
            }

            test('should find double serializer') {
                const value = 3.14
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asDouble)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asDoubleEx)
            }

            test('should find float serializer') {
                const value = 3.14f
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asFloat)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asFloatEx)
            }

            test('should find long serializer') {
                const value = 9007199254740991
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asLong)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asLongEx)
            }

            test('should find int serializer') {
                const value = 123
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asInt)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asIntEx)
            }

            test('should find short serializer') {
                const value = Int.toShort(123)
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asShort)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asShortEx)
            }

            test('should find byte serializer') {
                const value = Int.toByte(123)
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asByte)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asByteEx)
            }

            test('should find char serializer') {
                const value = Int.toChar(65)
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asChar)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asCharEx)
            }

            test('should find boolean serializer') {
                const value = true
                assert.equal<Any>(JsonSerializer.find(value), JsonSerializer.asBoolean)
                assert.equal<Any>(JsonSerializer.findEx(value), JsonSerializer.asBooleanEx)
            }

            test('should return serializer for string array') {
                assert.equal(JsonSerializer.find<string[]>([]), JsonSerializer.asStringArray)
                assert.isUndefined(JsonSerializer.findEx<string[]>([]))
            }

            test('should return undefined for unsupported type') {
                const value = new Object()
                assert.isUndefined(JsonSerializer.find(value))
                assert.isUndefined(JsonSerializer.findEx(value))
            }
        }

        suite('create') {

            test('create custom string serializer') {
                const serializer = JsonSerializer.create((json) => json.asString())
                testOne(serializer, 'custom')
            }

            test('create custom double serializer') {
                const serializer = JsonSerializer.create((json) => json.asDouble())
                testOne(serializer, 3.14)
            }
        }
    }
}
