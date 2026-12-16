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
 * Provides an ability to, from one side, wait for a condition resolution
 * and, from the other side, notify of the resolution.
 *
 * Multiple sources can wait for the condition.
 *
 * After the condition is resolved or rejected it's still eligible to change,
 * so it's still eligible to wait for its resolution.
 */
export class AsyncConditionResolver<T> {
    private _resolved: boolean = false

    /**
     * The condition. It does not cause resolution by itself, but {@link resolve}.
     * However, the condition can be used to check whether the resolution is eligible.
     */
    readonly condition?: () => boolean
    private readonly onResolve?: () => T

    protected constructor(
        /**
         * The condition to check.
         */
        condition?: () => boolean,
        /**
         * Returns the result available on resolution or if not set must be provided by {@link resolve}
         */
        onResolve?: () => T
    ) {
        this.condition = condition
        this.onResolve = onResolve
    }
    private resolvablePromise?: ResolvablePromise<T>

    /**
     * Creates an {@link AsyncConditionResolver}.
     */
    public static create<T>(
        /**
         * The condition.
         */
        condition?: () => boolean,
        /**
         * The result on resolution or if not set must be provided by {@link resolve}
         */
        onResolve?: () => T,
        /**
         * Whether to check the condition immediately and resolve when satisfied.
         */
        checkResolveImmediately: boolean = false
    ): AsyncConditionResolver<T> {
        const resolver = new AsyncConditionResolver<T>(condition, onResolve)
        if (checkResolveImmediately && resolver.condition?.() === true) resolver.resolve()
        return resolver
    }

    /**
     * Creates an {@link AsyncConditionResolver} with void result.
     *
     * @see create
     */
    public static createVoid(
        condition?: () => boolean,
        checkResolveImmediately: boolean = false
    ): AsyncConditionResolver<void> {
        const resolver = new AsyncConditionResolver<void>(condition, () => {})
        if (checkResolveImmediately && condition?.() === true) resolver.resolve()
        return resolver
    }

    /**
     * Returns an async result.
     */
    public async result(): Promise<T> {
        let prom = this.resolvablePromise
        if (!prom) {
            this.resolvablePromise = prom = new ResolvablePromise<T>()
        }
        if (this.condition?.() === true) {
            this.resolve()
        }
        return prom.promise
    }

    /**
     * Notifies all the waiters that the condition has been resolved.
     *
     * @param result implicitly provided result
     * @return the resolution result
     */
    public resolve(result?: T): void {
        if (this.condition) {
            const resultFn = this.condition!
            if (!resultFn()) throw new Error("unsatisfied AsyncCondition on resolve")
        }
        if ((result === undefined || result === null) && this.onResolve === undefined) {
            throw new Error("no 'result', no 'onResolve' provided")
        }
        this.resolvablePromise?.resolve?.(result ?? this.onResolve!())
        this.resolvablePromise = undefined
        this._resolved = true
    }

    /**
     * Whether the resolution happened.
     */
    public resolved(): boolean {
        return this._resolved
    }

    /**
     * Notifies all the waiters that the condition has been rejected
     *
     * @param reason the reason of the rejection
     */
    public reject(reason?: string): void {
        this.resolvablePromise?.reject?.(new Error(reason ?? ''))
        this.resolvablePromise = undefined
    }
}

class ResolvablePromise<T> {
    resolve?: (value: T) => void
    reject?: (reason: Error) => void
    promise: Promise<T>
    constructor() {
        this.promise = new Promise<T>((resolve, reject) => {
            this.resolve = resolve
            this.reject = reject
        })
    }
}
