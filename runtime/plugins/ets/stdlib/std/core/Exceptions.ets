/*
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
 * Represents an error thrown when data is expected but not provided.
 */
export final class NoDataError extends Error {
    // NOTE(kparshukov): #28318 move to std/core/Errors.ets
    constructor(message?: String, options?: ErrorOptions) {
        super("NoDataError", message, options)
    }
}


/**
 * Represents exception that is thrown when provided argument have value outside the allowable range
 */
export final class ArgumentOutOfRangeError extends Error {
    /**
     * Constructs an ArgumentOutOfRangeError instance.
     * @param { String } [ message ] The error message.
     * @param { ErrorOptions } [ options ] Error options, usually containing the error stack information.
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("ArgumentOutOfRangeError", message, options)
    }
}

/**
 * Represents error that is thrown when a method has been invoked at an illegal or inappropriate time.
 */
export class IllegalStateError extends RuntimeError {
    /**
     * Constructs an IllegalStateError instance.
     * @param { String } [ message ] The error message.
     * @param { ErrorOptions } [ options ] Error options, 
     * usually containing the error stack information.
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("IllegalStateError", message, options)
    }
}

/**
 * Represents error that is thrown when the requested operation is not supported.
 */
export class UnsupportedOperationError extends RuntimeError {
    /**
     * Constructs an UnsupportedOperationError instance.
     * @param { String } [ message ] The error message.
     * @param { ErrorOptions } [ options ] Error options, 
     * usually containing the error stack information.
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("UnsupportedOperationError", message, options)
    }
}

/**
 * Represents an error thrown when a method is passed an illegal argument.
 */
export class IllegalArgumentError extends RuntimeError {
    /**
     * Constructs an IllegalArgumentError instance.
     * @param { String } [ message ] The error message.
     * @param { ErrorOptions } [ options ] Error options, 
     * usually containing the error stack information.
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("IllegalArgumentError", message, options)
    }
}

/**
 * Represents an error that occurs during runtime.
 */
export class RuntimeError extends Exception {
    /**
     * Constructs a RuntimeError instance.
     * @param { String } [ message ] The error message.
     * @param { ErrorOptions } [ options ] Error options, 
     * usually containing the error stack information.
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("RuntimeError", message, options)
    }

    protected constructor(name: String, message: String | undefined, options: ErrorOptions | undefined) {
        super(name, message, options)
    }
}

/** Base class for recoverable exceptions. */
export class Exception extends Throwable {
    constructor(message?: String, options?: ErrorOptions) {
        super("Exception", 0, message, options?.cause)
    }

    protected constructor(name: String, message: String | undefined, options: ErrorOptions | undefined) {
        super(name, 0, message, options?.cause)
    }
}

export class NumberFormatError extends IllegalArgumentError {
    constructor(message?: String, options?: ErrorOptions) {
        super(message, options)
        this.name = "NumberFormatError"
    }
}

export class ConcurrentModificationError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("ConcurrentModificationError", message, options)
    }
}

export class NoSuchElementError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("NoSuchElementError", message, options)
    }
}
