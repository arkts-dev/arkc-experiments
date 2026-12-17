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

/**
 * Represents boxed short value and related operations
 */
export final class Short extends Integral implements Comparable<Short> {
    private value: short;

    /**
     * Constructs a new Short instance with initial value zero
     */
    public constructor() {
        this.value = 0;
    }

    /**
     * Constructs a new Short instance with provided initial value
     */
    public constructor(value: short) {
        this.value = value;
    }

    /**
     * Minimal value that this type can have as an shortegral
     */
    public static MIN_VALUE: short = -32768;

    /**
     * Maximal value that this type can have as an shortegral
     */
    public static MAX_VALUE: short = 32767;

    /**
     * Size of this type in bits
     */
    public static BIT_SIZE: byte = 16;

    /**
     * Size of this type in bytes.
     */
    public static BYTE_SIZE: byte = 2;

    /**
     * Returns value of this instance
     *
     * @returns { byte } value as short
     */
    public override toByte(): byte {
        return (this.value).toByte();
    }

    /**
     * Returns value of this instance
     *
     * @returns { short } value as short
     */
    public override toShort(): short {
        return this.value;
    }

    /**
     * Returns value of this instance
     *
     * @returns { int } value as int
     */
    public override toInt(): int {
        return Short.toInt(this.value);
    }

    /**
     * Returns value of this instance
     *
     * @returns { long } value as long
     */
    public override toLong(): long {
        return this.value.toLong();
    }

    /**
     * Returns value of this instance
     *
     * @returns { float } value as float
     */
    public override toFloat(): float {
        return this.value.toFloat();
    }

    /**
     * Returns value of this instance
     *
     * @returns { double } value as double
     */
    public override toDouble(): double {
        return Short.toDouble(this.value);
    }

    /**
     * Returns value of this instance
     *
     * @returns { char } value as char
     */
    public toChar(): char {
        return this.value.toChar();
    }

    public static native toByte(value: short): byte;

    public static native toInt(value: short): int;

    public static native toLong(value: short): long;

    public static native toFloat(value: short): float;

    public static native toDouble(value: short): double;

    public static native toChar(value: short): char;

    public static toShort(value: short): short {
        return value;
    }

    /**
     * Compares this instance to other Short object
     *     The result is less than 0 if this instance lesser than provided object
     *     0 if they are equal, and greater than 0 otherwise.
     *
     * @param { short } other Short object to compare with
     * @returns { int } result of the comparison, -1 if this instance is less than provided object,
     *     0 if equal, 1 if greater
     */
    public override compareTo(other: Short): int {
        if (this.value < other) {
            return -1;
        }
        if (this.value == other) {
            return 0;
        }
        return 1;
    }

    public static toString(v: short): string {
        return StringBuilder.toString(v);
    }

    public override toString(): String {
        return StringBuilder.toString(this.value);
    }

    /**
     * Converts this object to a string
     *
     * @param { int } radix the radix base for string representation
     */
    public toString(radix: int): string {
        return (new Long(this.value)).toString(radix);
    }

    /**
    * Checks for equality this instance with provided object, treated as a Short
    *
    * @param { Any } other object to be checked against
    * @returns { boolean } true if provided object and this instance have same value, false otherwise
    *     Returns false if type of provided object is not the same as this type
    */
    public override equals(other: Any): boolean {
        if (!(other instanceof Short)) {
            return false
        }

        return this.value == other.value
    }

    public override hashCode(): int {
        return this.value.toInt()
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
     * Performs shortegral addition of this instance with provided one, returns the result as new instance
     *
     * @param { Short } other Right hand side of the addition
     * @returns { Short } Result of the addition
     */
    public add(other: Short): Short {
        return new Short((this.value + other.toShort()).toShort())
    }

    /**
     * Performs shortegral subtraction of this instance with provided one, returns the result as new instance
     *
     * @param { Short } other Right hand side of the subtraction
     * @returns { Short } Result of the subtraction
     */
    public sub(other: Short): Short {
        return new Short((this.value - other.toShort()).toShort())
    }

    /**
     * Performs shortegral multiplication of this instance with provided one, returns the result as new instance
     *
     * @param { Short } other Right hand side of the multiplication
     * @returns { Short } Result of the multiplication
     */
    public mul(other: Short): Short {
        return new Short((this.value * other.toShort()).toShort())
    }

    /**
     * Performs shortegral division of this instance with provided one, returns the result as new instance
     *
     * @param { Short } other Right hand side of the division
     * @returns { Short } Result of the division
     */
    public div(other: Short): Short {
        return new Short((this.value / other.toShort()).toShort())
    }

    /**
     * Checks if this instance value is less than value of provided instance
     *
     * @param { Short } other Right hand side of the comparison
     * @returns { boolean } true if this value is less than provided, false otherwise
     */
    public isLessThan(other: Short): boolean {
        return this.value < other.toShort();
    }

    /**
     * Checks if this instance value is less than or equal to value of provided instance
     *
     * @param { Short } other Right hand side of the comparison
     * @returns { boolean } true if this value is less than or equal to provided, false otherwise
     */
    public isLessEqualThan(other: Short): boolean {
        return this.value <= other.toShort();
    }

    /**
     * Checks if this instance value is greater than value of provided instance
     *
     * @param { Short } other Right hand side of the comparison
     * @returns { boolean } true if this value is greater than provided, false otherwise
     */
    public isGreaterThan(other: Short): boolean {
        return this.value > other.toShort();
    }

    /**
     * Checks if this instance value is greater than or equal to value of provided instance
     *
     * @param { Short } other Right hand side of the comparison
     * @returns { boolean } true if this value is greater than or equal to provided, false otherwise
     */
    public isGreaterEqualThan(other: Short): boolean {
        return this.value >= other.toShort();
    }

    /**
     * parseInt(String, int) parses from String an integer of specified radix
     *
     * @param { String } s the string to convert
     * @param { int } r the radix of conversion; should be [2, 36]; 0 assumed to be 10
     * @returns { Short } the result of parsing
    */
    public static native parseInt(s: String, r: int): short;
}
