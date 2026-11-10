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
import { JsonConverter } from 'arktsx.persist'

export const JSON_CONVERTER_TEST: string = 'json.converter.test.ets'

export function main(): void {
    suite('JsonConverter') {

        suite('string') {

            test('toString should return string') {
                const json = JSON.parseJsonElement('"test"')
                const result = JsonConverter.toString(json)
                assert.equal(result, 'test')
                assert.equal(typeof result, 'string')
            }

            test('toStringEx should return string') {
                const json = JSON.parseJsonElement('"test"')
                const result = JsonConverter.toStringEx(json)
                assert.equal(result, 'test')
                assert.equal(typeof result, 'string')
            }

            test('toString should return empty string') {
                const json = JSON.parseJsonElement('""')
                const result = JsonConverter.toString(json)
                assert.equal(result, '')
            }

            test('toStringEx should return empty string') {
                const json = JSON.parseJsonElement('""')
                const result = JsonConverter.toStringEx(json)
                assert.equal(result, '')
            }

            test('toString should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toString(json)
                }
            }

            test('toStringEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toStringEx(json))
            }

            test('toString should throw on non-string') {
                const json = JSON.parseJsonElement('123')
                assert.throws() {
                    JsonConverter.toString(json)
                }
            }

            test('toStringEx should throw on non-string') {
                const json = JSON.parseJsonElement('123')
                assert.throws() {
                    JsonConverter.toStringEx(json)
                }
            }
        }

        suite('number') {

            test('toNumber should return number with point') {
                const json = JSON.parseJsonElement('3.14')
                const result = JsonConverter.toNumber(json)
                assert.equal(result, 3.14)
                assert.equal(typeof result, 'number')
            }

            test('toNumberEx should return number with point') {
                const json = JSON.parseJsonElement('3.14')
                const result = JsonConverter.toNumberEx(json)
                assert.equal(result, 3.14)
                assert.equal(typeof result, 'number')
            }

            test('toNumber should return number') {
                const json = JSON.parseJsonElement('123')
                const result = JsonConverter.toNumber(json)
                assert.equal(result, 123)
            }

            test('toNumberEx should return number') {
                const json = JSON.parseJsonElement('123')
                const result = JsonConverter.toNumberEx(json)
                assert.equal(result, 123)
            }

            test('toNumber should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toNumber(json)
                }
            }

            test('toNumberEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toNumberEx(json))
            }

            test('toNumber should throw on non-number') {
                const json = JSON.parseJsonElement('"test"')
                assert.throws() {
                    JsonConverter.toNumber(json)
                }
            }

            test('toNumberEx should throw on non-number') {
                const json = JSON.parseJsonElement('"test"')
                assert.throws() {
                    JsonConverter.toNumberEx(json)
                }
            }

            test('toNumber should return NaN for null') {
                const json = jsonx.JsonElement.createNull()
                const value = JsonConverter.toNumber(json)
                if (!isNaN(value)) assert.fail(`actual '${value}' is not NaN unexpectedly`)
            }
        }

        suite('double') {

            test('toDouble should return double') {
                const json = JSON.parseJsonElement('3.14')
                const result = JsonConverter.toDouble(json)
                assert.equal(result, 3.14)
            }

            test('toDoubleEx should return double') {
                const json = JSON.parseJsonElement('3.14')
                const result = JsonConverter.toDoubleEx(json)
                assert.equal(result, 3.14)
            }

            test('toDouble should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toDouble(json)
                }
            }

            test('toDoubleEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toDoubleEx(json))
            }

            test('toDouble should throw on non-double') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toDouble(json)
                }
            }

            test('toDoubleEx should throw on non-double') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toDoubleEx(json)
                }
            }
        }

        suite('float') {

            test('toFloat should return float') {
                const json = JSON.parseJsonElement('3.14')
                const result = JsonConverter.toFloat(json)
                assert.equal(result, 3.14f)
                assert.equal(typeof result, 'float')
            }

            test('toFloatEx should return float') {
                const json = JSON.parseJsonElement('3.14')
                const result = JsonConverter.toFloatEx(json)
                assert.equal(result, 3.14f)
                assert.equal(typeof result, 'float')
            }

            test('toFloat should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toFloat(json)
                }
            }

            test('toFloatEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toFloatEx(json))
            }

            test('toFloat should throw on non-float') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toFloat(json)
                }
            }

            test('toFloatEx should throw on non-float') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toFloatEx(json)
                }
            }
        }

        suite('long') {

            test('toLong should return long') {
                const json = JSON.parseJsonElement('9007199254740991')
                const result = JsonConverter.toLong(json)
                assert.equal(result, 9007199254740991)
                assert.equal(typeof result, 'long')
            }

            test('toLongEx should return long') {
                const json = JSON.parseJsonElement('9007199254740991')
                const result = JsonConverter.toLongEx(json)
                assert.equal(result, 9007199254740991)
                assert.equal(typeof result, 'long')
            }

            test('toLong should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toLong(json)
                }
            }

            test('toLongEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toLongEx(json))
            }

            test('toLong should throw on non-long') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toLong(json)
                }
            }

            test('toLongEx should throw on non-long') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toLongEx(json)
                }
            }
        }

        suite('int') {

            test('toInt should return int') {
                const json = JSON.parseJsonElement('42')
                const result = JsonConverter.toInt(json)
                assert.equal(result, 42)
                assert.equal(typeof result, 'int')
            }

            test('toIntEx should return int') {
                const json = JSON.parseJsonElement('42')
                const result = JsonConverter.toIntEx(json)
                assert.equal(result, 42)
                assert.equal(typeof result, 'int')
            }

            test('toInt should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toInt(json)
                }
            }

            test('toIntEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toIntEx(json))
            }

            test('toInt should throw on non-int') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toInt(json)
                }
            }

            test('toIntEx should throw on non-int') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toIntEx(json)
                }
            }
        }

        suite('toShort') {

            test('toShort should return short') {
                const json = JSON.parseJsonElement('42')
                const result = JsonConverter.toShort(json)
                assert.equal(result, 42)
                assert.equal(typeof result, 'short')
            }

            test('toShortEx should return short') {
                const json = JSON.parseJsonElement('42')
                const result = JsonConverter.toShortEx(json)
                assert.equal(result, 42)
                assert.equal(typeof result, 'short')
            }

            test('toShort should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toShort(json)
                }
            }

            test('toShortEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toShortEx(json))
            }

            test('toShort should throw on non-short') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toShort(json)
                }
            }

            test('toShortEx should throw on non-short') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toShortEx(json)
                }
            }
        }

        suite('toByte') {

            test('toByte should return byte') {
                const json = JSON.parseJsonElement('42')
                const result = JsonConverter.toByte(json)
                assert.equal(result, 42)
                assert.equal(typeof result, 'byte')
            }

            test('toByteEx should return byte') {
                const json = JSON.parseJsonElement('42')
                const result = JsonConverter.toByteEx(json)
                assert.equal(result, 42)
                assert.equal(typeof result, 'byte')
            }

            test('toByte should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toByte(json)
                }
            }

            test('toByteEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toByteEx(json))
            }

            test('toByte should throw on non-byte') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toByte(json)
                }
            }

            test('toByteEx should throw on non-byte') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toByteEx(json)
                }
            }
        }

        suite('toChar') {

            test('toChar should return char') {
                const json = JSON.parseJsonElement('"C"')
                const result = JsonConverter.toChar(json)
                assert.equal(result, 'C'.charAt(0))
                assert.equal(typeof result, 'char')
            }

            test('toCharEx should return char') {
                const json = JSON.parseJsonElement('"\u1234"')
                const result = JsonConverter.toCharEx(json)
                assert.equal(result, '\u1234'.charAt(0))
                assert.equal(typeof result, 'char')
            }

            test('toChar should throw on undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.throws() {
                    JsonConverter.toChar(json)
                }
            }

            test('toCharEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toCharEx(json))
            }

            test('toChar should throw on non-char') {
                const json = JSON.parseJsonElement('true')
                assert.throws() {
                    JsonConverter.toChar(json)
                }
            }

            test('toCharEx should throw on non-char') {
                const json = JSON.parseJsonElement('false')
                assert.throws() {
                    JsonConverter.toCharEx(json)
                }
            }
        }

        suite('toBoolean') {
            test('should convert true') {
                const json = JSON.parseJsonElement('true')
                const result = JsonConverter.toBoolean(json)
                assert.equal(result, true)
            }

            test('should convert false') {
                const json = JSON.parseJsonElement('false')
                const result = JsonConverter.toBoolean(json)
                assert.equal(result, false)
            }
        }

        suite('array') {

            test('toArray should convert JSON array') {
                const json = JSON.parseJsonElement('["1", 2, 3.14]')
                const result = JsonConverter.toArray(json)
                assert.equal(result.length, 3)
                assert.equal(result[0].jsonType, jsonx.JsonType.JsonString)
                assert.equal(result[1].jsonType, jsonx.JsonType.JsonNumber)
                assert.equal(result[2].jsonType, jsonx.JsonType.JsonNumber)
            }

            test('toStringArray should convert array of strings') {
                const json = JSON.parseJsonElement('["a", "b", "c"]')
                const result = JsonConverter.toStringArray(json)
                assert.equal(result.length, 3)
                assert.equal(result[0], 'a')
                assert.equal(result[1], 'b')
                assert.equal(result[2], 'c')
            }

            test('toNumberArray should convert array of numbers') {
                const json = JSON.parseJsonElement('[1, 2, 3.14]')
                const result = JsonConverter.toNumberArray(json)
                assert.equal(result.length, 3)
                assert.equal(result[0], 1)
                assert.equal(result[1], 2)
                assert.equal(result[2], 3.14)
            }
        }

        suite('map') {

            test('toMap should convert JSON object') {
                const json = JSON.parseJsonElement('{"a": 1, "b": "x", "c": true}')
                const result = JsonConverter.toMap(json)
                assert.equal(result.size, 3)
                assert.equal(result.get('a')!.asDouble(), 1)
                assert.equal(result.get('b')!.asString(), 'x')
                assert.equal(result.get('c')!.asBoolean(), true)
            }

            test('toMapEx should convert JSON object') {
                const json = JSON.parseJsonElement('{"a": 1}')
                const result = JsonConverter.toMapEx(json)
                assert.isDefined(result)
                assert.equal(result!.size, 1)
            }

            test('toMapEx return undefined') {
                const json = jsonx.JsonElement.createUndefined()
                assert.isUndefined(JsonConverter.toMapEx(json))
            }

            test('toStringMap should convert values to strings') {
                const json = JSON.parseJsonElement('{"a": "hello", "b": "world"}')
                const result = JsonConverter.toStringMap(json)
                assert.equal(result.size, 2)
                assert.equal(result.get('a'), 'hello')
                assert.equal(result.get('b'), 'world')
            }

            test('toNumberMap should convert values to numbers') {
                const json = JSON.parseJsonElement('{"a": 1, "b": 2.5, "c": -3}')
                const result = JsonConverter.toNumberMap(json)
                assert.equal(result.size, 3)
                assert.equal(result.get('a'), 1)
                assert.equal(result.get('b'), 2.5)
                assert.equal(result.get('c'), -3)
            }
        }

        suite('find') {

            test('should find string converter') {
                const value = 'test'
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toString)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toStringEx)
            }

            test('should find double converter') {
                const value = 3.14
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toDouble)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toDoubleEx)
            }

            test('should find float converter') {
                const value = 3.14f
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toFloat)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toFloatEx)
            }

            test('should find long converter') {
                const value = Int.toLong(123)
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toLong)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toLongEx)
            }

            test('should find int converter') {
                const value = 123
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toInt)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toIntEx)
            }

            test('should find short converter') {
                const value = Int.toShort(123)
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toShort)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toShortEx)
            }

            test('should find byte converter') {
                const value = Int.toByte(123)
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toByte)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toByteEx)
            }

            test('should find char converter') {
                const value = Int.toChar(65)
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toChar)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toCharEx)
            }

            test('should find boolean converter') {
                const value = true
                assert.equal<Any>(JsonConverter.find(value), JsonConverter.toBoolean)
                assert.equal<Any>(JsonConverter.findEx(value), JsonConverter.toBooleanEx)
            }

            test('should return undefined for unsupported type') {
                const value = new Object()
                assert.isUndefined(JsonConverter.find(value))
                assert.isUndefined(JsonConverter.findEx(value))
            }
        }
    }
}
