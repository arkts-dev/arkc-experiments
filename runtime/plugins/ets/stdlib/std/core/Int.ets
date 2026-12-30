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
 * Represents boxed int value and related operations
 */
export final class Int extends Integral implements Comparable<Int> {
    private value: int;

    /**
     * Constructs a new Int instance with initial value zero
     */
    public constructor() {
        this.value = 0;
    }

    /**
     * Constructs a new Int instance with provided initial value
     */
    public constructor(value: int) {
        this.value = value;
    }

    /**
     * Minimal value that this type can have as an integral
     */
    public static readonly MIN_VALUE: int = -2147483648;

    /**
     * Maximal value that this type can have as an integral
     */
    public static readonly MAX_VALUE: int = 2147483647;

    /**
     * Size of this type in bits
     */
    public static readonly BIT_SIZE: byte = 32;

    /**
     * Size of this type in bytes
     */
    public static readonly BYTE_SIZE: byte = 4;

    /**
     * Returns value of this instance
     *
     * @returns value as int
     */
    public override toByte(): byte {
        return this.value.toByte();
    }

    /**
     * Returns value of this instance
     *
     * @returns value as short
     */
    public override toShort(): short {
        return this.value.toShort();
    }

    /**
     * Returns value of this instance
     *
     * @returns value as int
     */
    public override toInt(): int {
        return this.value;
    }

    /**
     * Returns value of this instance
     *
     * @returns value as long
     */
    public override toLong(): long {
        return this.value.toLong();
    }

    /**
     * Returns value of this instance
     *
     * @returns value as float
     */
    public override toFloat(): float {
        return this.value.toFloat();
    }

    /**
     * Returns value of this instance
     *
     * @returns value as double
     */
    public override toDouble(): double {
        return this.value.toDouble();
    }

    /**
     * Returns value of this instance
     *
     * @returns value as char
     */
    public toChar(): char {
        return this.value.toChar();
    }

    public static native toByte(value: int): byte;

    public static native toShort(value: int): short;

    public static native toLong(value: int): long;

    public static native toFloat(value: int): float;

    public static native toDouble(value: int): double;

    public static native toChar(value: int): char;

    public static toInt(value: int): int {
        return value;
    }

    /**
     * Compares this instance to other Int object
     * The result is less than 0 if this instance lesser than provided object
     * 0 if they are equal
     * and greater than 0 otherwise.
     *
     * @param other Int object to compare with
     *
     * @returns result of the comparison, -1 if this instance is less than provided object, 0 if equal, 1 if greater
     */
    public override compareTo(other: Int): int {
        if (this.value < other) {
            return -1;
        }
        if (this.value == other) {
            return 0;
        }
        return 1;
    }

    public static toString(v: int): string {
        return StringBuilder.toString(v);
    }

    public override toString(): String {
        return StringBuilder.toString(this.value);
    }

    /**
     * Converts this object to a string
     *
     * @param radix the radix base for string representation
     */
    public toString(radix: int): string {
        return (new Long(this.value)).toString(radix);
    }

    public override equals(other: Any): boolean {
        if (!(other instanceof Int)) {
            return false
        }

        return this.value == other.value
    }

    public override hashCode(): int {
        return this.value
    }

    /**
     * Converts this object to a locale-specific string representation
     *
     * @param { Intl.LocalesArgument } [ locales ] A string with a BCP 47 language tag, or an
     *     array of such strings
     * @param { Intl.NumberFormatOptions } [ options ] An object with some or all of the properties of the
     *     Intl.NumberFormat options
     * @returns { String } result of the locale-specific conversion
     */
    public toLocaleString(locales?: Intl.LocalesArgument, options?: Intl.NumberFormatOptions): String {
        const formatter = new Intl.NumberFormat(Intl.intlLocalesToLanguageTags(locales), options)
        return formatter.format(this.value)
    }

    /**
     * Converts this object to a locale-specific string representation
     *
     * @param { Intl.LocalesArgument } [ locales ] A string with a BCP 47 language tag, or an
     *     array of such strings
     * @param { object } [ options ] An object with some or all of the properties of the
     *     Intl.NumberFormat options
     * @returns { String } result of the locale-specific conversion
     */
    public override toLocaleString(locales?: Intl.LocalesArgument, options?: object): String {
        if (options instanceof Intl.NumberFormatOptions) {
            return this.toLocaleString(locales, options)
        }
        return this.toLocaleString(locales, undefined)
    }

    /**
     * parseInt(String, int) parses from String an integer of specified radix
     *
     * @param s the string to convert
     * @param r the radix of conversion; should be [2, 36]; 0 assumed to be 10
     *
     * @returns the result of parsing
    */
    public static native parseInt(s: String, r: int): int;
}
