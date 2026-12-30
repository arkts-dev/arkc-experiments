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
 * Defines ErrorOptions interface
 */
export interface ErrorOptions {
    /**
     * Specifies cause of an Error
     *
     * @default undefined
     */
    // @SuppressWarnings("optional-interface-property")
    cause?: Throwable
}

class ErrorOptionsImpl implements ErrorOptions {

    private cause_?: Throwable

    override get cause(): Throwable | undefined {
        return this.cause_
    }

    set cause(cause: Throwable | undefined) {
        this.cause_ = cause
    }

    constructor(cause?: Throwable) {
        this.cause_ = cause
    }
}
