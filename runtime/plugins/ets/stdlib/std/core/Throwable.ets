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

import { StackTrace, StackTraceElement } from "arkruntime"

/** Common base for values that can be thrown. */
export class Throwable {
    private name_: string
    private message_: String
    private stackLines: FixedArray<StackTraceElement>
    private stack_?: String
    private cause_?: Throwable
    private code_: int

    constructor(message?: String) {
        this("Throwable", 0, message, undefined)
    }

    constructor(cause: Throwable | undefined) {
        this("Throwable", 0, cause?.toString(), cause)
    }

    constructor(message: String | undefined, cause: Throwable | undefined) {
        this("Throwable", 0, message, cause)
    }

    protected constructor(name: String, code: int, message: String | undefined, cause: Throwable | undefined) {
        this.name_ = name
        this.code_ = code
        this.message_ = message ?? ""
        this.cause_ = cause
        this.stackLines = StackTrace.provisionStackTrace()
    }

    get name(): string { return this.name_ }
    set name(value: string) { this.name_ = value }

    get code(): int { return this.code_ }
    set code(value: int) { this.code_ = value }

    get message(): string { return this.message_ }
    set message(value: string) { this.message_ = value }

    get cause(): Throwable | undefined { return this.cause_ }
    set cause(value: Throwable | undefined) { this.cause_ = value }

    override toString(): String {
        const name = this.name
        const message = this.message
        if (message === "") {
            return name
        }
        return name === "" ? message : name + ": " + message
    }

    /**
     * Forms stack and returns it
     *
     * @returns { String | undefined } - Current error stacktrace
     */
    get stack(): String | undefined {
        this.formStack()
        return this.stack_
    }

    /**
     * Does stack replacement and clears previously collected stack info
     *
     * @param { String | undefined } newStack - New stacktrace for the error
     */
    set stack(newStack: String | undefined) {
        this.stack_ = newStack
        this.stackLines = []
    }

    private formStack() {
        if (this.stack_ != undefined) {
            return
        }
        if (this.stackLines.length == 0) {
            return
        }
        let builder = new StringBuilder("")

        // NOTE(kparshukov): find a better way to erase Error's ctors lines
        const provisionStackTraceLevel = 2
        const realStackStart = (this.stackLines.length > provisionStackTraceLevel ? provisionStackTraceLevel : 0)
        for (let i: int = realStackStart; i < this.stackLines.length; i++) {
            builder.append(this.stackLines[i].toString() + '\n')
        }

        this.stack_ = builder.toString()
        this.stackLines = []
    }
}
