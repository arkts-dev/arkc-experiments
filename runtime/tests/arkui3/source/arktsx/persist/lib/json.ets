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
import { Type } from "arkruntime";

import { Serializer } from './serializer'

/**
 * Function type for converting JSON elements to typed values.
 *
 * Used by {@link JsonSerializer.create} to build custom serializers,
 * and by {@link JsonStorage.get} to deserialize stored content.
 *
 * @param json - the JSON element to convert
 * @returns the converted value
 */
export type Converter<Value> = (json: jsonx.JsonElement) => Value

/**
 * Generic serializer implementation with custom converter support.
 *
 * This internal class bridges the generic Serializer interface
 * with specific converters for JSON elements,
 * enabling type-safe serialization for any type
 * that has a corresponding converter function.
 *
 * **Behavior:**
 * - Serializes `undefined` as empty string
 * - Deserializes empty string as `undefined`
 * - Delegates actual conversion to the provided converter
 */
class SerializerImpl<Value> implements Serializer<Value> {
    private readonly converter: Converter<Value>

    /**
     * Constructs a new serializer with a custom converter.
     *
     * @param converter - a function to convert JSON element to the target type
     */
    constructor(converter: Converter<Value>) {
        this.converter = converter
    }

    /**
     * Converts the given value to JSON string
     * that can be stored, transmitted, or later deserialized.
     *
     * @param value - the value to serialize
     * @returns JSON string representation, or empty string for `undefined`
     * @throws an error if serialization fails
     */
    serialize(value: Value): string {
        return value === undefined ? '' : JSON.stringify(value)
    }

    /**
     * Reconstructs a value from JSON string.
     *
     * @param str - the string representation to deserialize
     * @returns the reconstructed value
     * @throws an error if deserialization fails
     */
    deserialize(str: string): Value {
        return this.converter(str === '' ? jsonx.JsonElement.createUndefined() : JSON.parseJsonElement(str))
    }
}

/**
 * Optimized serializer for `Map<string, string>`.
 *
 * Unlike {@link StringMapSerializer}, this implementation
 * avoids per-entry serializer overhead by calling
 * {@link JSON.stringify} directly on each key and value,
 * so no intermediate string serialization occurs.
 */
class StringStringMapSerializer implements Serializer<Map<string, string>> {
    /**
     * Converts the given map to JSON string
     * that can be stored, transmitted, or later deserialized.
     *
     * @param map - the map to serialize
     * @returns JSON string representation, or empty string for `undefined`
     * @throws an error if serialization fails
     */
    serialize(map: Map<string, string>): string {
        if (map.size <= 0) return '{}'
        const sb = new StringBuilder()
        let ch = c'{'
        for (const entry of map) {
            sb.append(ch).append(JSON.stringify(entry[0]))
            sb.append(c':').append(JSON.stringify(entry[1]))
            ch = c','
        }
        return sb.append(c'}').toString()
    }

    /**
     * Reconstructs a map from JSON string.
     *
     * @param str - the string representation to deserialize
     * @returns the reconstructed map
     * @throws an error if deserialization fails
     */
    deserialize(str: string): Map<string, string> {
        const map = new Map<string, string>()
        for (const entry of JSON.parseJsonElement(str)) {
            map.set(entry[0], entry[1].asString())
        }
        return map
    }
}

/**
 * Generic serializer for `Map<string, Value>`.
 *
 * Serializes each map entry as a JSON key-value pair,
 * delegating value serialization to the provided {@link Serializer}.
 * Keys are always serialized via {@link JSON.stringify}.
 * Deserialization reconstructs the map by parsing the JSON object
 * and passing each value string through the serializer's
 * {@link Serializer.deserialize} method.
 */
class StringMapSerializer<Value> implements Serializer<Map<string, Value>> {
    private readonly value: Serializer<Value>

    /**
     * @param value - serializer used for individual map values
     */
    constructor(value: Serializer<Value>) {
        this.value = value
    }

    /**
     * Converts the given map to JSON string
     * that can be stored, transmitted, or later deserialized.
     *
     * @param map - the map to serialize
     * @returns JSON string representation, or empty string for `undefined`
     * @throws an error if serialization fails
     */
    serialize(map: Map<string, Value>): string {
        if (map.size <= 0) return '{}'
        const sb = new StringBuilder()
        let ch = c'{'
        for (const entry of map) {
            sb.append(ch).append(JSON.stringify(entry[0]))
            sb.append(c':').append(JSON.stringify(this.value.serialize(entry[1])))
            ch = c','
        }
        return sb.append(c'}').toString()
    }

    /**
     * Reconstructs a map from JSON string.
     *
     * @param str - the string representation to deserialize
     * @returns the reconstructed map
     * @throws an error if deserialization fails
     */
    deserialize(str: string): Map<string, Value> {
        const map = new Map<string, Value>()
        for (const entry of JSON.parseJsonElement(str)) {
            map.set(entry[0], this.value.deserialize(entry[1].asString()))
        }
        return map
    }
}

/**
 * Fully generic serializer for `Map<Key, Value>`.
 *
 * Serializes each map entry as a JSON key-value pair,
 * delegating both key and value serialization to the provided
 * {@link Serializer} instances.
 * Deserialization reconstructs the map by parsing the JSON object
 * and passing each key/value string through the respective serializer's
 * {@link Serializer.deserialize} method.
 */
class MapSerializer<Key, Value> implements Serializer<Map<Key, Value>> {
    private readonly key: Serializer<Key>
    private readonly value: Serializer<Value>

    /**
     * @param key - serializer used for map keys
     * @param value - serializer used for map values
     */
    constructor(key: Serializer<Key>, value: Serializer<Value>) {
        this.key = key
        this.value = value
    }

    /**
     * Converts the given map to JSON string
     * that can be stored, transmitted, or later deserialized.
     *
     * @param map - the map to serialize
     * @returns JSON string representation, or empty string for `undefined`
     * @throws an error if serialization fails
     */
    serialize(map: Map<Key, Value>): string {
        if (map.size <= 0) return '{}'
        const sb = new StringBuilder()
        let ch = c'{'
        for (const entry of map) {
            sb.append(ch).append(JSON.stringify(this.key.serialize(entry[0])))
            sb.append(c':').append(JSON.stringify(this.value.serialize(entry[1])))
            ch = c','
        }
        return sb.append(c'}').toString()
    }

    /**
     * Reconstructs a map from JSON string.
     *
     * @param str - the string representation to deserialize
     * @returns the reconstructed map
     * @throws an error if deserialization fails
     */
    deserialize(str: string): Map<Key, Value> {
        const map = new Map<Key, Value>()
        for (const entry of JSON.parseJsonElement(str)) {
            map.set(this.key.deserialize(entry[0]), this.value.deserialize(entry[1].asString()))
        }
        return map
    }
}

/**
 * @param json - the JSON element to check
 * @returns `true` if the given element represents `undefined` value, `false` otherwise
 */
function isUndefined(json: jsonx.JsonElement): boolean {
    return json.jsonType === jsonx.JsonType.JsonUndefined
}

/**
 * @param json - the JSON element to check
 * @returns `true` if the given element represents `null` value, `false` otherwise
 */
function isNull(json: jsonx.JsonElement): boolean {
    return json.jsonType === jsonx.JsonType.JsonNull
}


/**
 * This namespace provides converter functions
 * for transforming JSON elements into various primitive and complex types.
 *
 * **Naming Convention:**
 * - `to<Type>`: Required converter for primitive types
 * - `to<Type>Ex`: Optional converter that handles `undefined`
 * - `to<Type>Array`: Array converters for primitive types
 *
 * **Numeric Types:**
 * - `toNumber`: generic number (double precision)
 * - `toDouble`, `toFloat`: specific floating-point types
 * - `toLong`, `toInt`, `toShort`, `toByte`: specific integer types
 *
 * **Other Primitives:**
 * - `toString`: string conversion
 * - `toChar`: character conversion
 * - `toBoolean`: boolean conversion
 *
 * **Complex Types:**
 * - `toArray`: generic array of JSON elements
 * - `toMap`: generic map of JSON elements by string keys
 * - `toStringArray`, `toNumberArray`: typed array conversions
 * - `toStringMap`, `toNumberMap`: typed map conversions
 */
export namespace JsonConverter {

    /**
     * @param json - JSON element to convert
     * @returns array of JSON elements
     * @throws an error if conversion fails
     */
    export const toArray: Converter<Array<jsonx.JsonElement>>
        = (json) => json.asArray()

    /**
     * @param json - JSON element to convert
     * @returns array of JSON elements, or `undefined`
     * @throws an error if conversion fails
     */
    export const toArrayEx: Converter<Array<jsonx.JsonElement> | undefined>
        = (json) => isUndefined(json) ? undefined : toArray(json)


    /**
     * @param json - JSON element to convert
     * @returns map of JSON elements by string keys
     * @throws an error if conversion fails
     */
    export const toMap: Converter<Map<string, jsonx.JsonElement>>
        = (json) => new Map<string, jsonx.JsonElement>(json.$_iterator())

    /**
     * @param json - JSON element to convert
     * @returns map of JSON elements by string keys, or `undefined`
     * @throws an error if conversion fails
     */
    export const toMapEx: Converter<Map<string, jsonx.JsonElement> | undefined>
        = (json) => isUndefined(json) ? undefined : toMap(json)


    /**
     * @param json - JSON element to convert
     * @returns `string` value
     * @throws an error if conversion fails
     */
    export const toString: Converter<string>
        = (json) => json.asString()

    /**
     * @param json - JSON element to convert
     * @returns array of `string` values
     * @throws an error if conversion fails
     */
    export const toStringArray: Converter<Array<string>>
        = (json) => toArray(json).map(toString)

    /**
     * @param json - JSON element to convert
     * @returns `string` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toStringEx: Converter<string | undefined>
        = (json) => isUndefined(json) ? undefined : toString(json)

    /**
     * @param json - JSON element to convert
     * @returns map of `string` values by string keys
     * @throws an error if conversion fails
     */
    export const toStringMap: Converter<Map<string, string>>
        = (json) => {
            const result = new Map<string, string>()
            for (const entry of json) { result.set(entry[0], toString(entry[1])) }
            return result
        }


    /**
     * @param json - JSON element to convert
     * @returns `number` value
     * @throws an error if conversion fails
     */
    export const toNumber: Converter<number>
        = (json) => isNull(json) ? NaN : json.asDouble()

    /**
     * @param json - JSON element to convert
     * @returns array of `number` values
     * @throws an error if conversion fails
     */
    export const toNumberArray: Converter<Array<number>>
        = (json) => toArray(json).map(toNumber)

    /**
     * @param json - JSON element to convert
     * @returns `number` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toNumberEx: Converter<number | undefined>
        = (json) => isUndefined(json) ? undefined : toNumber(json)

    /**
     * @param json - JSON element to convert
     * @returns map of `number` values by string keys
     * @throws an error if conversion fails
     */
    export const toNumberMap: Converter<Map<string, number>>
        = (json) => {
            const result = new Map<string, number>()
            for (const entry of json) { result.set(entry[0], toNumber(entry[1])) }
            return result
        }


    /**
     * @param json - JSON element to convert
     * @returns `double` value
     * @throws an error if conversion fails
     */
    export const toDouble: Converter<double>
        = (json) => toNumber(json)

    /**
     * @param json - JSON element to convert
     * @returns `double` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toDoubleEx: Converter<double | undefined>
        = (json) => isUndefined(json) ? undefined : toDouble(json)


    /**
     * @param json - JSON element to convert
     * @returns `float` value
     * @throws an error if conversion fails
     */
    export const toFloat: Converter<float>
        = (json) => toNumber(json).toFloat()

    /**
     * @param json - JSON element to convert
     * @returns `float` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toFloatEx: Converter<float | undefined>
        = (json) => isUndefined(json) ? undefined : toFloat(json)


    /**
     * @param json - JSON element to convert
     * @returns `long` value
     * @throws an error if conversion fails
     */
    export const toLong: Converter<long>
        = (json) => json.asLong()

    /**
     * @param json - JSON element to convert
     * @returns `long` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toLongEx: Converter<long | undefined>
        = (json) => isUndefined(json) ? undefined : toLong(json)


    /**
     * @param json - JSON element to convert
     * @returns `int` value
     * @throws an error if conversion fails
     */
    export const toInt: Converter<int>
        = (json) => toLong(json).toInt()

    /**
     * @param json - JSON element to convert
     * @returns `int` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toIntEx: Converter<int | undefined>
        = (json) => isUndefined(json) ? undefined : toInt(json)


    /**
     * @param json - JSON element to convert
     * @returns `short` value
     * @throws an error if conversion fails
     */
    export const toShort: Converter<short>
        = (json) => toLong(json).toShort()

    /**
     * @param json - JSON element to convert
     * @returns `short` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toShortEx: Converter<short | undefined>
        = (json) => isUndefined(json) ? undefined : toShort(json)


    /**
     * @param json - JSON element to convert
     * @returns `byte` value
     * @throws an error if conversion fails
     */
    export const toByte: Converter<byte>
        = (json) => toLong(json).toByte()

    /**
     * @param json - JSON element to convert
     * @returns `byte` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toByteEx: Converter<byte | undefined>
        = (json) => isUndefined(json) ? undefined : toByte(json)


    /**
     * @param json - JSON element to convert
     * @returns `char` value
     * @throws an error if conversion fails
     */
    export const toChar: Converter<char>
        = (json) => {
            const str = toString(json)
            if (str.length === 1) { return str.charAt(0) }
            throw new Error('not a single-character string')
        }

    /**
     * @param json - JSON element to convert
     * @returns `char` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toCharEx: Converter<char | undefined>
        = (json) => isUndefined(json) ? undefined : toChar(json)


    /**
     * @param json - JSON element to convert
     * @returns `boolean` value
     * @throws an error if conversion fails
     */
    export const toBoolean: Converter<boolean>
        = (json) => json.asBoolean()

    /**
     * @param json - JSON element to convert
     * @returns `boolean` value, or `undefined`
     * @throws an error if conversion fails
     */
    export const toBooleanEx: Converter<boolean | undefined>
        = (json) => isUndefined(json) ? undefined : toBoolean(json)


    /**
     * Performs runtime type detection on the provided value and
     * selects the appropriate converter function.
     *
     * @param value - sample value to detect type from
     * @returns the appropriate converter function, or `undefined` if type not supported
     */
    export function find<Value>(value: Value): Converter<Value> | undefined {
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof string) { return toString as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof double) { return toDouble as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof float) { return toFloat as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof long) { return toLong as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof int) { return toInt as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof short) { return toShort as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof byte) { return toByte as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof char) { return toChar as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof boolean) { return toBoolean as Converter<Value> }
        return undefined
    }

    /**
     * Performs runtime type detection on the provided value and
     * selects the appropriate optional converter function.
     *
     * @param value - sample value to detect type from
     * @returns the appropriate converter function, or `undefined` if type not supported
     */
    export function findEx<Value>(value: Value): Converter<Value> | undefined {
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof string) { return toStringEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof double) { return toDoubleEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof float) { return toFloatEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof long) { return toLongEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof int) { return toIntEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof short) { return toShortEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof byte) { return toByteEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof char) { return toCharEx as Converter<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof boolean) { return toBooleanEx as Converter<Value> }
        return undefined
    }

    /**
     * Resolves the appropriate converter for a given value type.
     *
     * @param value - the value for which to find a converter
     * @returns a compatible converter for the value type
     * @throws an error if no suitable converter is found
     */
    export function resolve<Value>(value: Value): Converter<Value> {
        const converter = find(value)
        if (converter) { return converter }
        const name = value instanceof object ? Type.of(value).getName() : typeof value
        throw new Error('Could not resolve Converter for type: ' + name)
    }
}


/**
 * This namespace provides serializers
 * for transforming JSON elements into various primitive and complex types.
 *
 * **Naming Convention:**
 * - `as<Type>`: Required serializer for primitive types
 * - `as<Type>Ex`: Optional serializer that handles `undefined`
 * - `as<Type>Array`: Array serializer for primitive types
 * - `as<Key><Value>Map`: Map serializer for typed keys and values
 *
 * **Numeric Types:**
 * - `asNumber`: generic number (double precision)
 * - `asDouble`, `asFloat`: specific floating-point types
 * - `asLong`, `asInt`, `asShort`, `asByte`: specific integer types
 *
 * **Other Primitives:**
 * - `asString`: string serialization
 * - `asChar`: character serialization
 * - `asBoolean`: boolean serialization
 *
 * **Complex Types:**
 * - `asStringStringMap`, `asStringNumberMap`: map serializations with string keys
 * - `asNumberNumberMap`: map serializations with typed keys and values
 * - `asStringArray`, `asNumberArray`: typed array serializations
 */
export namespace JsonSerializer {

    /**
     * Creates a custom serializer with the given converter.
     *
     * @param converter - a function to transform JSON element to the target type
     * @returns new serializer based on the given converter
     */
    export function create<Value>(converter: Converter<Value>): Serializer<Value> {
        return new SerializerImpl<Value>(converter)
    }


    /**
     * Serializer for `string` values.
     */
    export const asString: Serializer<string>
        = create(JsonConverter.toString)

    /**
     * Serializer for `string` arrays.
     */
    export const asStringArray: Serializer<Array<string>>
        = create(JsonConverter.toStringArray)

    /**
     * Serializer for `string` or `undefined` values.
     */
    export const asStringEx: Serializer<string | undefined>
        = create(JsonConverter.toStringEx)

    /**
     * Serializer for `<string,string>` maps.
     */
    export const asStringStringMap: Serializer<Map<string, string>>
        = new StringStringMapSerializer()


    /**
     * Serializer for `number` values.
     */
    export const asNumber: Serializer<number>
        = create(JsonConverter.toNumber)

    /**
     * Serializer for `number` arrays.
     */
    export const asNumberArray: Serializer<Array<number>>
        = create(JsonConverter.toNumberArray)

    /**
     * Serializer for `number` or `undefined` values.
     */
    export const asNumberEx: Serializer<number | undefined>
        = create(JsonConverter.toNumberEx)

    /**
     * Serializer for `<number,number>` maps.
     */
    export const asNumberNumberMap: Serializer<Map<number, number>>
        = new MapSerializer<number, number>(asNumber, asNumber)

    /**
     * Serializer for `<string,number>` maps.
     */
    export const asStringNumberMap: Serializer<Map<string, number>>
        = new StringMapSerializer<number>(asNumber)


    /**
     * Serializer for `double` values.
     */
    export const asDouble: Serializer<double>
        = create(JsonConverter.toDouble)

    /**
     * Serializer for `double` or `undefined` values.
     */
    export const asDoubleEx: Serializer<double | undefined>
        = create(JsonConverter.toDoubleEx)


    /**
     * Serializer for `float` values.
     */
    export const asFloat: Serializer<float>
        = create(JsonConverter.toFloat)

    /**
     * Serializer for `float` or `undefined` values.
     */
    export const asFloatEx: Serializer<float | undefined>
        = create(JsonConverter.toFloatEx)


    /**
     * Serializer for `long` values.
     */
    export const asLong: Serializer<long>
        = create(JsonConverter.toLong)

    /**
     * Serializer for `long` or `undefined` values.
     */
    export const asLongEx: Serializer<long | undefined>
        = create(JsonConverter.toLongEx)


    /**
     * Serializer for `int` values.
     */
    export const asInt: Serializer<int>
        = create(JsonConverter.toInt)

    /**
     * Serializer for `int` or `undefined` values.
     */
    export const asIntEx: Serializer<int | undefined>
        = create(JsonConverter.toIntEx)


    /**
     * Serializer for `short` values.
     */
    export const asShort: Serializer<short>
        = create(JsonConverter.toShort)

    /**
     * Serializer for `short` or `undefined` values.
     */
    export const asShortEx: Serializer<short | undefined>
        = create(JsonConverter.toShortEx)


    /**
     * Serializer for `byte` values.
     */
    export const asByte: Serializer<byte>
        = create(JsonConverter.toByte)

    /**
     * Serializer for `byte` or `undefined` values.
     */
    export const asByteEx: Serializer<byte | undefined>
        = create(JsonConverter.toByteEx)


    /**
     * Serializer for `char` values.
     */
    export const asChar: Serializer<char>
        = create(JsonConverter.toChar)

    /**
     * Serializer for `char` or `undefined` values.
     */
    export const asCharEx: Serializer<char | undefined>
        = create(JsonConverter.toCharEx)


    /**
     * Serializer for `boolean` values.
     */
    export const asBoolean: Serializer<boolean>
        = create(JsonConverter.toBoolean)

    /**
     * Serializer for `boolean` or `undefined` values.
     */
    export const asBooleanEx: Serializer<boolean | undefined>
        = create(JsonConverter.toBooleanEx)


    /**
     * Performs runtime type detection on the provided value and
     * selects the appropriate serializer.
     * Arrays are assumed to be string arrays ({@link asStringArray}).
     *
     * @param value - sample value to detect type from
     * @returns the appropriate serializer, or `undefined` if type not supported
     */
    export function find<Value>(value: Value): Serializer<Value> | undefined {
        // assume that array without serializer is a string array
        // @SuppressWarnings("unchecked-cast")
        if (Array.isArray(value)) { return asStringArray as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof string) { return asString as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof double) { return asDouble as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof float) { return asFloat as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof long) { return asLong as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof int) { return asInt as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof short) { return asShort as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof byte) { return asByte as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof char) { return asChar as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof boolean) { return asBoolean as Serializer<Value> }
        return undefined
    }

    /**
     * Performs runtime type detection on the provided value and
     * selects the appropriate optional serializer.
     *
     * @param value - sample value to detect type from
     * @returns the appropriate serializer, or `undefined` if type not supported
     */
    export function findEx<Value>(value: Value): Serializer<Value> | undefined {
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof string) { return asStringEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof double) { return asDoubleEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof float) { return asFloatEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof long) { return asLongEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof int) { return asIntEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof short) { return asShortEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof byte) { return asByteEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof char) { return asCharEx as Serializer<Value> }
        // @SuppressWarnings("unchecked-cast")
        if (value instanceof boolean) { return asBooleanEx as Serializer<Value> }
        return undefined
    }

    /**
     * Resolves the appropriate serializer for a given value type.
     *
     * @param value - the value for which to find a serializer
     * @returns a compatible serializer for the value type
     * @throws an error if no suitable serializer is found
     */
    export function resolve<Value>(value: Value): Serializer<Value> {
        const serializer = find(value)
        // @SuppressWarnings("implicit-truthiness")
        if (serializer) { return serializer }
        const name = value instanceof object ? Type.of(value).getName() : typeof value
        throw new Error('Could not resolve Serializer for type: ' + name)
    }
}
