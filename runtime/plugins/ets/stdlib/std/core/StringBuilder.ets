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

import { stub } from "arkruntime";

/**
 * Performance-oriented class for string construction
 */
export final class StringBuilder implements CharSequence {
    private static readonly INITIAL_BUF_SIZE: int = 16;

    private buf: FixedArray<(Object|undefined)> = new FixedArray<Object|undefined>(StringBuilder.INITIAL_BUF_SIZE); // array with pointers to strings or char[]
    private index: int = 0;                                             // index of the current free element in the buf
    private length: int = 0;                                            // length of the resulting string
    private compress: boolean = true;                                   // compress or not the resulting string.

    /** Number of UTF-16 code units appended so far. */
    public getLength(): int {
        return this.length
    }

    /** Access the current contents without changing the builder. */
    public charAt(index: int): char {
        if (index >= 0 && index < this.length) {
            for (let i = 0; i < this.index; ++i) {
                const part = this.buf[i]
                if (part instanceof String) {
                    if (index < part.length) {
                        return part.charAt(index)
                    }
                    index -= part.length
                } else {
                    const chars = part as ValueArray<char>
                    if (index < chars.length) {
                        return chars[index]
                    }
                    index -= chars.length
                }
            }
        }
        throw new StringIndexOutOfBoundsError("Invalid character index")
    }

    /** Return a snapshot of the requested range. */
    public subSequence(begin: int, end: int): CharSequence {
        return this.toString().subSequence(begin, end)
    }

    /**
     * Construct a new builder instance with the initial buffer of 16 chars
     */
    constructor() {}

    /**
     * Construct a new builder instance with the provided array of chars
     *
     * @param { FixedArray<char> } fromChars array that will be used to initialize the builder
     */
    constructor(fromChars: FixedArray<char>) {
        let s: String = new String(fromChars);
        this.buf[this.index++] = s;
        this.length = s.getLength();
        if (!s.isCompressed()) {
            this.compress = false;
        }
    }

    /**
     * Construct a new builder instance with the provided array of chars
     *
     * @param { ValueArray<char> } fromChars array that will be used to initialize the builder
     */
    constructor(fromChars: ValueArray<char>) {
        let s: String = new String(fromChars);
        this.buf[this.index++] = s;
        this.length = s.getLength();
        if (!s.isCompressed()) {
            this.compress = false;
        }
    }

    /**
     * Construct a new builder instance with the provided array of chars
     *
     * @param { char[] } fromChars array that will be used to initialize the builder
     */
    constructor(fromChars: char[]) {
        let s: String = new String(fromChars);
        this.buf[this.index++] = s;
        this.length = s.getLength();
        if (!s.isCompressed()) {
            this.compress = false;
        }
    }

    /**
     * Constructs a new builder instance with provided string
     *
     * @param { String } s string that will be used to initialize the builder
     */
    public constructor (s: String) {
        this.buf[this.index++] = s;
        this.length = s.getLength();
        if (!s.isCompressed()) {
            this.compress = false;
        }
    }

    /**
     * Length of string accumulated so far
     *
     * @returns { int } length of string accumulated so far
     */
    public get stringLength(): int {
        return this.length;
    }

    /**
     * Concatenates two strings and return a result as a new string
     *
     * @param { String } lhs left string (prefix)
     * @param { String } rhs right string (suffix)
     * @returns { String } result of concatenation
     */
    public static concatStrings(lhs: String, rhs: String): String
    {
        return lhs.concat(rhs);
    }


    /**
     * Appends a string to the builder's internal buffer
     *
     * @param { String } s string to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(s: String): StringBuilder;
    private native append(s0: String, s1: String): StringBuilder;
    private native append(s0: String, s1: String, s2: String): StringBuilder;
    private native append(s0: String, s1: String, s2: String, s3: String): StringBuilder;

    /**
     * Appends a boolean as string to the builder's internal buffer
     *
     * @param { boolean } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: boolean): StringBuilder;

    /**
     * Appends a byte as string to the builder's internal buffer
     *
     * @param { byte } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: byte): StringBuilder;

    /**
     * Appends a char to the builder's internal buffer
     *
     * @param { char } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: char): StringBuilder;

    /**
     * Appends a short as string to the builder's internal buffer
     *
     * @param { short } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: short): StringBuilder;

    /**
     * Appends an int as string to the builder's internal buffer
     *
     * @param { int } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: int): StringBuilder;

    /**
     * Appends a long as string to the builder's internal buffer
     *
     * @param { long } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: long): StringBuilder;

    /**
     * Appends a float as string to the builder's internal buffer
     *
     * @param { float } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: float): StringBuilder;

    /**
     * Appends a double as string to the builder's internal buffer
     *
     * @param { double } i value to be appended
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public native append(i: double): StringBuilder;

    /**
     * Appends an object representation as string to the builder's internal buffer
     *
     * @param { object } o object that will be converted to a stringitg
     * @returns { StringBuilder } builder with updated internal buffer
     */
    public append(o: Object): StringBuilder {
        this.append(o.toString());
        return this;
    }

    /**
     * Returns the string that was formed as a result of all append operations
     * @returns { String } - builder's current buffer as string
     */
    public native override toString(): String;

    public static native toString(i: boolean): String;

    public static native toString(i: byte): String;

    public static native toString(i: char): String;

    public static native toString(i: short): String;

    public static native toString(i: int): String;

    public static native toString(i: long): String;

    public static toString(f: float): String {
        return Float.toString(f);
    }

    public static toString(d: double): String {
        return Double.toString(d);
    }

}

final class DoubleToStringCacheElement {
    string: string = "";
    number: double;
}

final class FloatToStringCacheElement {
    string: string = "";
    number: float;
}

final class LongToStringCacheElement {
    string: string = "";
    number: long;
}
