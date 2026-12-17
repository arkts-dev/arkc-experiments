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


package std.core;

/**
 * Represents an error that occurs when assertion fails.
 */
export class AssertionError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("AssertionError", message, options)
        console.error(message ?? "Assertion failed.");
    }
}

/**
 * Represents an error that occurs when division by zero is performed.
 */
export class DivideByZeroError extends ArithmeticError {
    constructor(message?: String, options?: ErrorOptions) {
        super(message, options)
        this.name = "DivideByZeroError"
    }
}

/**
 * Represents an error that occurs when null pointer is dereferenced.
 */
export class NullPointerError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("NullPointerError", message, options)
    }
}

/**
 * Represents an error that occurs when exception is thrown and not caught
 */
export class UncaughtExceptionError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("UncaughtExceptionError", message, options)
    }
}

/**
 * Represents an error that occurs when trying to interpret syntactically invalid code
 */
export class SyntaxError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("SyntaxError", message, options)
    }

    static $_invoke(message?: String, options?: ErrorOptions): SyntaxError {
        return new SyntaxError(message, options)
    }
}

/**
 * Represents an error that occurs when JSONValue can not be assigned to a type
 */
export class JSONTypeError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("JSONTypeError", message, options)
    }
}

/**
 * Represents an error that occurs when provided collection index is out of range
 */
export class RangeError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("RangeError", message, options)
    }

    static $_invoke(message?: String, options?: ErrorOptions): RangeError {
        return new RangeError(message, options)
    }
}

/**
 * Represents error that is thrown when negative array size is supplied
 */
export final class NegativeArraySizeError extends RangeError {
    constructor(message?: String, options?: ErrorOptions) {
        super(message, options)
        this.name = "NegativeArraySizeError"
    }
}

/**
 * Represents an error that occurs when an array index is out of bounds
 */
export final class ArrayIndexOutOfBoundsError extends IndexOutOfBoundsError {
    constructor(message?: String, options?: ErrorOptions) {
        super(message, options)
        this.name = "ArrayIndexOutOfBoundsError"
    }
}

/**
 * Represents error that is thrown when illegal arithmetic operation has occurred (e.g. division by zero)
 */
export class ArithmeticError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("ArithmeticError", message, options)
    }
}

/**
 * Represents an error that occurs when memory allocation fails
 */
export class OutOfMemoryError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("OutOfMemoryError", message, options)
    }
}

/**
 * Represents an error that occurs when the available memory is not sufficient to create the activation frame
 */
export class StackOverflowError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("StackOverflowError", message, options)
    }
}

/**
 * Represents an error that occurs when attempting to instantiate abstract class or an interface
 */
export class InstantiationError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("InstantiationError", message, options)
    }
}

/**
 * Represents an error that occurs when an internal error has occurred
 */
export class InternalError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("InternalError", message, options)
    }
}

/**
 * Represents error that is thrown when provided collection index is out of bounds
 */
export class IndexOutOfBoundsError extends RangeError {
    constructor(message?: String, options?: ErrorOptions) {
        super(message, options)
        this.name = "IndexOutOfBoundsError"
    }
}

/**
 * Represents error that is thrown when provided string index is out of bounds
 */
export final class StringIndexOutOfBoundsError extends IndexOutOfBoundsError {
    constructor(message?: String, options?: ErrorOptions) {
        super(message, options)
        this.name = "StringIndexOutOfBoundsError"
    }
}

/**
 * Represents error that is thrown in case of illegal class casting
 */
export class ClassCastError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("ClassCastError", message, options)
    }
}

/**
 * Represents error that signals an unreachable `never` location was entered.
 * Emitted as a statically-dead terminator after never-returning calls and on
 * reads of never-typed fields/locals so the bytecode optimizer sees a clean
 * basic-block termination.
 */
export final class NeverError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("NeverError", message, options)
    }
}

/**
 * Represents error that is thrown when attempting to store an object of different type in array of type-erased objects
 */
export final class ArrayStoreError extends RuntimeError {
    constructor(message?: String, options?: ErrorOptions) {
        super("ArrayStoreError", message, options)
    }
}

/**
 * Represents error that is thrown when there is an error in initializer
 */
export class ExceptionInInitializerError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("ExceptionInInitializerError", message, options)
    }
}

/**
 * Represents error that is thrown when coroutines limit is reached
 */
export class CoroutinesLimitExceedError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("CoroutinesLimitExceedError", message, options)
    }
}

/**
 * Represents error that is thrown when lock is in an illegal state
 */
export class IllegalLockStateError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("IllegalLockStateError", message, options)
    }
}

/**
 * Represents the error that is thrown when invalid operation is called in the async context
 */
export class InvalidAsyncOperationError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("InvalidAsyncOperationError", message, options)
    }
}

/**
 * Represents the error that is thrown when there is a wrong unsafe call to Function
 */
export class ArgumentsUnderapplicationError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("ArgumentsUnderapplicationError", message, options)
    }
}

/**
 * Represents the error that is thrown when there is store access error
 */
export class InvalidStoreAccessError extends Error {
    constructor(message?: String, options?: ErrorOptions) {
        super("InvalidStoreAccessError", message, options)
    }
}

/**
 * Represents an evaluation error
 */
export class EvalError extends Error {
    /**
     * Constructs a new EvalError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("EvalError", message, options)
    }

    /**
     * Constructs a new EvalError instance with provided message and options
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { EvalError } - Newly created EvalError instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): EvalError {
        return new EvalError(message, options)
    }
}

/**
 * Represents an error that occurs when a numeric types conversion is performed on an index expression,
 * and the fractional part differs from 0.
 */
export class NonIntegralIndexError extends Error {
    /**
     * Constructs a new NonIntegralIndexError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("NonIntegralIndexError", message, options)
    }

    /**
     * Constructs a new NonIntegralIndexError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { NonIntegralIndexError } - Newly created NonIntegralIndexError instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): NonIntegralIndexError {
        return new NonIntegralIndexError(message, options)
    }
}

/**
 * Represents an error that occurs when an operation could not be performed, typically (but not exclusively)
 * when a value is not of the expected type
 */
export class TypeError extends Error {
    /**
     * Constructs a new TypeError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("TypeError", message, options)
    }

    /**
     * Constructs a new TypeError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { TypeError } - Newly created TypeError instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): TypeError {
        return new TypeError(message, options)
    }
}

/**
 * Represents an error that occurs when a variable that doesn't exist (or hasn't yet been initialized)
 * in the current scope is referenced
 */
export class ReferenceError extends Error {
    /**
     * Constructs a new ReferenceError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("ReferenceError", message, options)
    }

    /**
     * Constructs a new ReferenceError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { ReferenceError } - Newly created ReferenceError instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): ReferenceError {
        return new ReferenceError(message, options)
    }
}

/**
 * Represents an error that occurs when a global URI handling function was used in a wrong way
 */
export class URIError extends Error {
    /**
     * Constructs a new URIError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("URIError", message, options)
    }

    /**
     * Constructs a new URIError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { URIError } - Newly created URIError instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): URIError {
        return new URIError(message, options)
    }
}

/**
 * AggregateError object represents an error when several errors
 * need to be wrapped in a single error.
 */
export class AggregateError extends Error {
    /**
     * Defines an array with aggregated errors
     */
    errors: Array<Throwable>

    /**
     * Constructs a new AggregateError instance with provided errors, message and error specific information
     *
     * @param { Iterable<Throwable> } errors - Errors to be aggregated
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(errors: Iterable<Throwable>, message?: String, options?: ErrorOptions) {
        super("AggregateError", message, options)
        this.errors = Array.from<Throwable>(errors)
    }

    /**
     * Constructs a new AggregateError instance with provided errors, message and error specific information
     *
     * @param { Throwable[] } errors - Errors to be aggregated
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    // @SuppressWarnings("unreachable-overload")
    constructor(errors: Throwable[], message?: String, options?: ErrorOptions) {
        super("AggregateError", message, options)
        this.errors = Array.from<Throwable>(errors)
    }

    /**
     * Constructs a new AggregateError instance with provided message and error specific information
     *
     * @param { Iterable<Throwable> } errors - Errors to be aggregated
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { AggregateError } - Newly created AggregateError instance
     */
    static $_invoke(errors: Iterable<Throwable>, message?: String, options?: ErrorOptions): AggregateError {
        return new AggregateError(errors, message, options)
    }

    /**
     * Constructs a new AggregateError instance with provided message and error specific information
     *
     * @param { Throwable[] } errors - Errors to be aggregated
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { AggregateError } - Newly created AggregateError instance
     */
    // @SuppressWarnings("unreachable-overload")
    static $_invoke(errors: Throwable[], message?: String, options?: ErrorOptions): AggregateError {
        return new AggregateError(errors, message, options)
    }

}

/**
 * Represents an error that occurs when an input string contains invalid or incorrectly formatted data.
 */
export class FormatError extends Error {
    /**
     * Constructs a new FormatError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     */
    constructor(message?: String, options?: ErrorOptions) {
        super("FormatError", message, options)
    }

    /**
     * Constructs a new FormatError instance with provided message and error specific information
     *
     * @param { String } [message] - Error text
     * @param { ErrorOptions } [options] - Error options
     * @returns { FormatError } - Newly created FormatError instance
     */
    static $_invoke(message?: String, options?: ErrorOptions): FormatError {
        return new FormatError(message, options)
    }
}
