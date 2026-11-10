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
import { Converter, JsonConverter } from './json'

/**
 * Low-level string storage abstraction.
 *
 * Provides a minimal interface for key-value string storage
 * that can be backed by different implementations.
 * Used to decouple state management from the underlying storage mechanism.
 */
export abstract class JsonStorage {

    /**
     * Reads a single typed value from the storage.
     *
     * If stored content is found for the given name,
     * it is deserialized using the provided converter.
     * If no converter is given, one is resolved automatically.
     * If no content is found, the fallback value is returned.
     *
     * @param name - unique identifier for the state
     * @param value - fallback value if no stored content exists
     * @param converter - converter to deserialize the stored content
     * @returns the deserialized value from storage, or the fallback value
     */
    get<Value>(name: string, value: Value, converter?: Converter<Value>): Value {
        const content = this.findContent(name)
        if (content === undefined) { return value }
        if (!converter) { converter = JsonConverter.resolve(value) }
        return converter(JSON.parseJsonElement(content))
    }

    /**
     * Retrieves the stored string value for the given name.
     *
     * @param name - unique identifier for the stored value
     * @returns the stored string, or `undefined` if no value exists
     */
    abstract findContent(name: string): string | undefined

    /**
     * Stores or deletes a string value for the given name.
     *
     * @param name - unique identifier for the stored value
     * @param value - the string to store, or `undefined` to delete the entry
     */
    abstract setContent(name: string, value?: string): void

    /**
     * Executes the given function within a storage-specific serialization context.
     *
     * @param serialize - the function to execute within the serialization context
     */
    abstract batch(serialize: () => void): void

    /**
     * Closes the storage and releases any held resources.
     */
    abstract close(): void
}
