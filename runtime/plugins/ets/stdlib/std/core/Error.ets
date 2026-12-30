/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

module std.core part

/**
 * Defines Error class
 */
export class Error extends Throwable {
    /**
     * Constructs a new error instance with provided code, message and cause
     *
     * @param { int } code - Error code
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(code: int, message?: String, options?: ErrorOptions) {
        super("Error", code, message, options?.cause)
    }

    /**
     * Constructs a new error instance with provided message and cause
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("Error", 0, message, options?.cause)
    }

    /**
     * Constructs a new error instance with provided name, code, message and options
     *
     * @param { String } name - Error name
     * @param { int } code - Error code
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(name: String, code: int, message?: String, options?: ErrorOptions) {
        super(name, code, message, options?.cause)
    }

    /**
     * Constructs a new error instance with provided name, message and options
     *
     * @param { String } name - Error name
     * @param { String | undefined } message - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(name: String, message: String | undefined, options?: ErrorOptions) {
        super(name, 0, message, options?.cause)
    }

    /**
     * Constructs a new error instance with provided message and options
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { Error } - Newly created Error instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): Error {
        return new Error(message, options)
    }
}
