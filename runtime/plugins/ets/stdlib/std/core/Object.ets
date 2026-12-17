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


package std.core;

import { Runtime, Type } from "arkruntime";

/**
 * `object` is an alias for type `Object`
 *
 * @typedef { Object } object
 */
export type object = Object;

/**
 * Common ancestor amongst all other classes
 */
export class Object {
    /**
     * Constructs a new blank Object
     */
    constructor () {};

    /**
     * Converts this object to a string
     *
     * @returns { String } A string representing the object.
     * @throws { TypeError } The object is an unexpected fixedarray.
     */
    public toString(): String {
        const thisObj = this
        if (thisObj instanceof Function) {
            return "Cannot get source code of function"
        }

        const thisType = Type.of(thisObj)
        if (thisType.isFixedArray()) {
            if (thisObj instanceof FixedArray<Any>) {
                const len = thisObj.length
                if (len == 0) {
                    return ""
                }

                const res = new StringBuilder()
                for (let i = 0; i < len - 1; i++) {
                    res.append("" + thisObj[i]).append(",")
                }
                res.append("" + thisObj[len - 1])
                return res.toString()
            }

            if (thisObj instanceof ValueArray<boolean>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<byte>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<char>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<short>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<int>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<long>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<float>) {
                return join(thisObj, ",")
            } else if (thisObj instanceof ValueArray<double>) {
                return join(thisObj, ",")
            } else {
                throw new TypeError("unexpected FixedArray type: " + thisType.getName())
            }
        }

        return "[object Object]"
    }

    /**
     * Converts this object to locale-specific string representation
     *
     * @param { Intl.LocalesArgument } [ locales ] A string with a BCP 47 language tag, or an
     *     array of such strings.
     * @param { object } [ options ] An object with configuration properties.
     * @returns { string } A locale-specific string representing the object.
     */
    public toLocaleString(locales?: Intl.LocalesArgument, options?: object): String {
        return this.toString()
    }

    /** Compares object identity unless a subclass defines value equality. */
    public equals(other: Any): boolean {
        return Runtime.isSameReference(this, other);
    }

    /** Equal objects must return the same hash code. */
    public hashCode(): int {
        return Runtime.getHashCode(this);
    }

    /** Returns the identity hash even when a subclass overrides hashCode. */
    public final $_hashCode(): int {
        return Runtime.getHashCode(this);
    }
}
