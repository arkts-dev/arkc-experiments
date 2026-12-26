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
 * A logger class for recording messages at different severity levels (Error, Warning, Info, Debug).
 */
export class Logger {
    /**
     * Error level indicates a serious failure.
     * Use it for errors that may prevent the application from functioning correctly.
     */
    static readonly Error: int = 40

    /**
     * Warning level indicates a potential problem.
     * Use it for situations that are not errors but may require attention.
     */
    static readonly Warning: int = 30

    /**
     * Info level provides informational messages.
     * Use it for general informational messages about application flow.
     */
    static readonly Info: int = 20

    /**
     * Debug level provides tracing information.
     * Use it for detailed debugging information typically only needed during development.
     */
    static readonly Debug: int = 10

    private static readonly reference = new AtomicReference<Logger>(new Logger(0))

    /**
     * Gets the shared instance of the Logger.
     * A default instance does not log any messages.
     * @returns the shared logger
     */
    static get shared(): Logger {
        return Logger.reference.load()
    }

    /**
     * Initializes the shared instance of the Logger with a specific logging level and optional custom logger.
     * @param level - the minimum logging level to record (messages below this level will be ignored)
     * @param logger - optional custom logging function that should log the formatted message with the given prefix
     */
    static init(level: int, logger?: (prefix: string, message: string) => void): void {
        Logger.reference.store(new Logger(level, logger))
    }

    private readonly level: int
    private readonly logger?: (prefix: string, message: string) => void

    /**
     * Creates an instance of the Logger with a specific logging level and optional custom logger.
     * @param level - the minimum logging level to record (messages below this level will be ignored)
     * @param logger - optional custom logging function that should log the formatted message with the given prefix
     */
    constructor(level: int, logger?: (prefix: string, message: string) => void) {
        this.level = level
        this.logger = logger
    }

    /**
     * Logs an error-level message.
     * Use it for serious failures that may prevent the application from functioning correctly.
     * @param message - the message string or Error object to log
     * @param trace - use `true` to include stack trace information for string messages
     */
    error(message: string | Throwable, trace: boolean = false): void {
        this.log(Logger.Error, "ERROR", message, trace)
    }

    /**
     * Logs a warning-level message.
     * Use it for situations that are not errors but may require attention.
     * @param message - the message string or Error object to log
     * @param trace - use `true` to include stack trace information for string messages
     */
    warning(message: string | Throwable, trace: boolean = false): void {
        this.log(Logger.Warning, "WARNING", message, trace)
    }

    /**
     * Logs an info-level message.
     * Use it for general informational messages about application flow.
     * @param message - the message string or Error object to log
     * @param trace - use `true` to include stack trace information for string messages
     */
    info(message: string | Throwable, trace: boolean = false): void {
        this.log(Logger.Info, "INFO", message, trace)
    }

    /**
     * Logs a debug-level message.
     * Use it for detailed debugging information typically only needed during development.
     * @param message - the message string or Error object to log
     * @param trace - use `true` to include stack trace information for string messages
     */
    debug(message: string | Throwable, trace: boolean = false): void {
        this.log(Logger.Debug, "DEBUG", message, trace)
    }

    /**
     * Logs a custom-level message.
     * @param level - the logging level to check
     * @param prefix - the prefix string for custom logger
     * @param message - the message string or Error object to log
     * @param trace - use `true` to include stack trace information for string messages
     */
    log(level: int, prefix: string, message: string | Throwable, trace: boolean = false): void {
        const logger = this.level <= level ? this.logger : undefined
        if (logger) {
            logger(prefix, message instanceof Throwable ? stack(message, 0) : trace ? stack(new Error(message), 3) : message)
        }
    }

    /**
     * Checks whether a message at the given level would actually be logged.
     * This method can be used to avoid expensive message construction
     * when the message would not be logged anyway  due to level filtering or missing custom logger.
     * @param level - the logging level to check
     * @returns `true` if the given level is currently enabled and a logger is configured; `false` otherwise
     */
    isLoggable(level: int): boolean {
        return this.level <= level && this.logger !== undefined
    }
}

function stack(error: Throwable, skip: int): string {
    const stack = error.stack
    // @SuppressWarnings("implicit-truthiness")
    if (!stack) { return error.message }
    const text = error.message + '\n' + stack
    if (skip <= 0) { return text }
    const array = text.split('\n')
    if (array.length <= skip) { return error.message }
    array.splice(1, skip)
    return array.join('\n')
}
