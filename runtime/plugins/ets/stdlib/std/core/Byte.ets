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
 * Represents boxed byte value and related operations
 */
export final class Byte extends Integral implements Comparable<Byte> {
    private value: byte;

    /**
     * Constructs a new Byte instance with initial value zero
     */
    public constructor() {
        this.value = 0;
    }

    /**
     * Constructs a new Byte instance with provided initial value
     */
    public constructor(value: byte) {
        this.value = value;
    }

    /**
     * Minimal value that this type can have as an integral
     */
    public static MIN_VALUE: byte = -128;

    /**
     * Maximal value that this type can have as an integral
     */
    public static MAX_VALUE: byte = 127;

    /**
     * Size of this type in bits
     */
    public static BIT_SIZE: byte = 8;

    /**
     * Size of this type in bytes
     */
    public static BYTE_SIZE: byte = 1;

    public override toByte(): byte {
        return this.value;
    }

    public override toShort(): short {
        return this.value.toShort();
    }

    public override toInt(): int {
        return this.value.toInt();
    }

    public override toLong(): long {
        return this.value.toLong();
    }

    public override toFloat(): float {
        return this.value.toFloat();
    }

    public override toDouble(): double {
        return this.value.toDouble();
    }

    public toChar(): char {
        return this.value.toChar();
    }

    public static native toShort(value: byte): short;

    public static native toInt(value: byte): int;

    public static native toLong(value: byte): long;

    public static native toFloat(value: byte): float;

    public static native toDouble(value: byte): double;

    public static native toChar(value: byte): char;

    public static toByte(value: byte): byte {
        return value;
    }

    /**
     * Compares this instance to other Byte object The result is less than 0 if this instance lesser than provided
     * object 0 if they are equal and greater than 0 otherwise.
     *
     * @param { Byte } other Byte object to compare with
     */
    public override compareTo(other: Byte): int {
        if (this.value < other) {
            return -1;
        }
        if (this.value == other) {
            return 0;
        }
        return 1;
    }

    public override toString(): String {
        return StringBuilder.toString(this.value);
    }

    public static toString(v: byte): string {
        return StringBuilder.toString(v);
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
     * Checks for equality this instance with provided object, treated as a Byte Returns false if type of provided
     * object is not the same as this type
     *
     * @param { Any } other object to be checked against
     */

    public override equals(other: Any): boolean {
        if (!(other instanceof Byte)) {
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
     * Performs integral addition of this instance with provided one, returns the result as new instance
     *
     * @param { Byte } other Right hand side of the addition
     */
    public add(other: Byte): Byte {
        return (this.value + other.toByte()).toByte()
    }

    /**
     * Performs integral subtraction of this instance with provided one, returns the result as new instance
     *
     * @param { Byte } other Right hand side of the subtraction
     */
    public sub(other: Byte): Byte {
        return (this.value - other.toByte()).toByte()
    }

    /**
     * Performs integral multiplication of this instance with provided one, returns the result as new instance
     *
     * @param { Byte } other Right hand side of the multiplication
     */
    public mul(other: Byte): Byte {
        return (this.value * other.toByte()).toByte()
    }

    /**
     * Performs integral division of this instance with provided one, returns the result as new instance
     *
     * @param { Byte } other Right hand side of the division
     */
    public div(other: Byte): Byte {
        return (this.value / other.toByte()).toByte()
    }

    /**
     * Checks if this instance value is less than value of provided instance
     *
     * @param { Byte } other Right hand side of the comparison
     */
    public isLessThan(other: Byte): boolean {
        return this.value < other.toByte();
    }

    /**
     * Checks if this instance value is less than or equal to value of provided instance
     *
     * @param { Byte } other Right hand side of the comparison
     */
    public isLessEqualThan(other: Byte): boolean {
        return this.value <= other.toByte();
    }

    /**
     * Checks if this instance value is greater than value of provided instance
     *
     * @param { Byte } other Right hand side of the comparison
     */
    public isGreaterThan(other: Byte): boolean {
        return this.value > other.toByte();
    }

    /**
     * Checks if this instance value is greater than or equal to value of provided instance
     *
     * @param { Byte } other Right hand side of the comparison
     */
    public isGreaterEqualThan(other: Byte): boolean {
        return this.value >= other.toByte();
    }

    /**
     * Parses a string to a byte value.
     *
     * @param { String } s The string to parse.
     * @param { int } r The radix of the string.
     * @returns { byte } The parsed byte value.
     */
    public static native parseInt(s: String, r: int): byte;
}
