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

/**
 * Generic interface for bidirectional value serialization.
 *
 * The generic parameter `Value` ensures compile-time type safety:
 * - Serialization and deserialization produce and consume the same type
 * - Prevents accidental type mismatches in serialization chains
 * - Enables strongly-typed persistence operations
 *
 * Serializers should:
 * - Handle `null`/`undefined` values appropriately for the type
 * - Support circular references if applicable
 * - Validate input data during deserialization
 * - Provide meaningful error messages for failures
 * - Be reversible `(deserialize(serialize(x)) == x)`
 */
export interface Serializer<Value> {
    /**
     * Converts the given value to a string representation
     * that can be stored, transmitted, or later deserialized.
     *
     * @param value - the value to serialize
     * @returns a string representation of the value
     * @throws an error if serialization fails
     */
    serialize(value: Value): string

    /**
     * Reconstructs a value from its string representation.
     *
     * This method should parse and reconstruct a value from a string
     * that was previously produced by `serialize`.
     * It should handle validation, error cases,
     * and provide sensible defaults for missing or invalid data.
     *
     * @param str - the string representation to deserialize
     * @returns the reconstructed value
     * @throws an error if deserialization fails
     */
    deserialize(str: string): Value
}
