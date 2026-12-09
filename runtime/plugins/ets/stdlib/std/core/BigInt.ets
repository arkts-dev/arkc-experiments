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
/**
 * @file Defines the BigInt for ArkTS
 * @kit ArkTS
 */

package std.core;

import { stub } from "arkruntime";
/**
 * `bigint` is an alias for type `BigInt`
 *
 * @typedef { BigInt } bigint
 * @syscap SystemCapability.Utils.Lang
 * @FaAndStageModel
 */
export type bigint = BigInt

/**
 * Options for BigInt.toLocaleString method.
 *
 * @interface BigIntToLocaleStringOptions
 * @syscap SystemCapability.Utils.Lang
 * @FaAndStageModel
 */
export interface BigIntToLocaleStringOptions {
    /**
     * Decide whether to use compact display.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    compactDisplay?: string;

    /**
     * The currency to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    currency?: string;

    /**
     * The currency display to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    currencyDisplay?: string;

    /**
     * The locale matcher to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    localeMatcher?: string;

    /**
     * The maximum number of fraction digits to use.
     *
     * @type { int }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    maximumFractionDigits?: int;

    /**
     * The maximum number of significant digits to use.
     *
     * @type { int }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    maximumSignificantDigits?: int;

    /**
     * The minimum number of fraction digits to use.
     *
     * @type { int }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    minimumFractionDigits?: int;

    /**
     * The minimum number of integer digits to use.
     *
     * @type { int }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    minimumIntegerDigits?: int;

    /**
     * The minimum number of significant digits to use.
     *
     * @type { int }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    minimumSignificantDigits?: int;

    /**
     * The notation to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    notation?: string;

    /**
     * The numbering system to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    numberingSystem?: string;

    /**
     * The style to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    style?: string;

    /**
     * The unit to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    unit?: string;

    /**
     * The unit display to use.
     *
     * @type { string }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    unitDisplay?: string;

    /**
     * Whether to use grouping.
     *
     * @type { boolean }
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    useGrouping?: boolean;
}

/**
 * JS BigInt API-compatible class.
 *
 * @class BigInt
 * @syscap SystemCapability.Utils.Lang
 * @FaAndStageModel
 */
export final class BigInt {

    // VM layout: unsigned base-2^32 limbs, least significant first. Published
    // arrays are never changed; zero has no limbs and sign 0.
    private readonly bytes: ValueArray<int>
    private readonly sign: int

    private static readonly shiftSys: long = 32 as long
    private static readonly baseSys: long = (1 as long) << BigInt.shiftSys
    private static readonly maskSys: long = BigInt.baseSys - 1
    private static readonly INVALID_RADIX_MESSAGE: string = "toString() radix argument must be between 2 and 36"

    // Only for fresh or already immutable digits. The public array constructors copy first.
    private constructor(sign: int, digits: ValueArray<int>) {
        this.bytes = sign == 0 ? [] as ValueArray<int> : BigInt.stripLeadingZeros(digits)
        this.sign = this.bytes.length == 0 ? 0 : (sign < 0 ? -1 : 1)
    }

    private static fromUnsignedLong(val: long): ValueArray<int> {
        return [val.toInt(), (val >>> 32).toInt()]
    }

    /**
     * Creates a new `BigInt` instance with value 0.
     *
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor() {
        this(0, [])
    }

    /**
     * Creates a new `BigInt` instance from a byte value.
     *
     * @param { byte } d The byte value to convert.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: byte) {
        this(d.toLong())
    }

    /**
     * Creates a new `BigInt` instance from a short value.
     *
     * @param { short } d The short value to convert.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: short) {
        this(d.toLong())
    }

    /**
     * Creates a new `BigInt` instance from an int value.
     *
     * @param { int } d The int value to convert.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: int) {
        this(d.toLong())
    }

    /**
     * Creates a new `BigInt` instance from a long value.
     *
     * @param { long } d The long value to convert.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: long) {
        // Long.MIN_VALUE wraps to its unsigned magnitude (2^63).
        this(d < 0 ? -1 : 1, BigInt.fromUnsignedLong(d < 0 ? -d : d))
    }

    /**
     * Creates a new `BigInt` instance from a double value.
     *
     * @param { double } d The double value to convert to BigInt. Must be an integer.
     * @throws { RangeError } Throw RangeError when d is not a finite integer.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: double) {
        if (!Number.isFinite(d) || !d.isInteger()) {
            throw new RangeError(`the Double value ${d} cannot be converted to a BigInt because it is not an integer`)
        }
        const a = d.isSafeInteger() ? new BigInt(d.toLong()) : BigInt.fromDoubleInteger(d)
        this.bytes = a.bytes
        this.sign = a.sign
    }

    /**
     * Creates a new `BigInt` instance from a string value.
     *
     * @param { string } d The string value to convert to BigInt.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: string) {
        const parsed = BigInt.parseFromString(d.trim())
        this.bytes = parsed[0]
        this.sign = parsed[1]
    }

    /**
     * Creates a new `BigInt` instance from a boolean value.
     *
     * @param { boolean } d The boolean value (true=1, false=0).
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: boolean) {
        this(d ? 1 : 0)
    }

    /**
     * Creates a new `BigInt` instance by copying another BigInt.
     *
     * @param { BigInt } d The BigInt object to copy.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(d: BigInt) {
        this.bytes = d.bytes
        this.sign = d.sign
    }

    /**
     * Creates a new `BigInt` instance from internal components.
     *
     * @param { FixedArray<int> } v The array of digits.
     * @param { int } sign The sign of the number.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(v: FixedArray<int>, sign: int) {
        this(sign, stub.toValueArray(v))
    }

    /**
     * Creates a new `BigInt` instance from internal components.
     *
     * @param { ValueArray<int> } v The array of digits.
     * @param { int } sign The sign of the number.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    constructor(v: ValueArray<int>, sign: int) {
        this(sign, BigInt.copyDigits(v))
    }

    private static copyDigits(v: ValueArray<int>): ValueArray<int> {
        const copy = new ValueArray<int>(v.length)
        copyTo(v, copy, 0, 0, v.length)
        return copy
    }

    /**
     * Creates a BigInt from an unsigned long value.
     *
     * @param { long } val The unsigned long value.
     * @returns { BigInt } The new BigInt instance.
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static fromULong(val: long): BigInt {
        return new BigInt(1, BigInt.fromUnsignedLong(val))
    }

    /**
     * Checks if this BigInt is equal to another BigInt.
     *
     * @param { BigInt } to The BigInt to compare with.
     * @returns { boolean } True if equal, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public equals(to: BigInt): boolean {
        if (this.bytes.length != to.bytes.length) {
            return false
        }
        if (this.sign != to.sign) {
            return false
        }
        for (let i = 0; i < this.bytes.length; i++) {
            if (this.bytes[i] != to.bytes[i]) {
                return false
            }
        }
        return true
    }

    /**
     * Checks if this BigInt is equal to another value.
     *
     * @param { Any } other The value to compare with.
     * @returns { boolean } true if the value is a BigInt and equal to this BigInt, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    equals(other: Any): boolean {
        if (!(other instanceof BigInt)) {
            return false
        }

        return this.equals(other as BigInt)
    }

    /**
     * Converts a number to a string by using the current or specified locale.
     *
     * @param { Intl.LocalesArgument } [locales] A string with a BCP 47 language tag, or an
     *     array of such strings.
     * @param { BigIntToLocaleStringOptions } [options] An object with some or all of the properties of the
     *     Intl.NumberFormat options.
     * @returns { string } A string representing the BigInt formatted according to the locale and options.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public toLocaleString(locales?: Intl.LocalesArgument, options?: BigIntToLocaleStringOptions): string {
        const numFmtOptions = BigInt.toNumberFormatOptions(options)
        const formatter = new Intl.NumberFormat(Intl.intlLocalesToLanguageTags(locales), numFmtOptions)
        return formatter.format(this)
    }

    /**
     * Converts a number to a string by using the current or specified locale.
     *
     * @param { Intl.LocalesArgument } [locales] A string with a BCP 47 language tag, or an
     *     array of such strings.
     * @param { object } [options] An object with some or all of the properties of the
     *     Intl.NumberFormat options.
     * @returns { string } A string representing the BigInt formatted according to the locale and options.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public override toLocaleString(locales?: Intl.LocalesArgument, options?: object): String {
        if (options instanceof BigIntToLocaleStringOptions) {
            return this.toLocaleString(locales, options)
        }
        return this.toLocaleString(locales, undefined)
    }

    private static toNumberFormatOptions(options?: BigIntToLocaleStringOptions): Intl.NumberFormatOptions | undefined {
        if (!options) {
            return undefined
        }

        const numFmtOptions: Intl.NumberFormatOptions = {}

        const compactDisplay = options.compactDisplay
        if (compactDisplay !== undefined) {
            if (!(compactDisplay == "short" || compactDisplay == "long")) {
                throw new RangeError(`invalid value "${compactDisplay}" for option compactDisplay`)
            }
            numFmtOptions.compactDisplay = compactDisplay
        }

        numFmtOptions.currency = options.currency

        const currencyDisplay = options.currencyDisplay
        if (currencyDisplay !== undefined) {
            if (!(currencyDisplay == "code" || currencyDisplay == "symbol" || currencyDisplay == "narrowSymbol" || currencyDisplay == "name")) {
                throw new RangeError(`invalid value "${currencyDisplay}" for option currencyDisplay`)
            }
            numFmtOptions.currencyDisplay = currencyDisplay
        }

        const localeMatcher = options.localeMatcher
        if (localeMatcher !== undefined) {
            if (!(localeMatcher == "lookup" || localeMatcher == "best fit")) {
                throw new RangeError(`invalid value "${localeMatcher}" for option localeMatcher`)
            }
            numFmtOptions.localeMatcher = localeMatcher
        }

        numFmtOptions.maximumFractionDigits = options.maximumFractionDigits
        numFmtOptions.maximumSignificantDigits = options.maximumSignificantDigits
        numFmtOptions.minimumFractionDigits = options.minimumFractionDigits
        numFmtOptions.minimumIntegerDigits = options.minimumIntegerDigits
        numFmtOptions.minimumSignificantDigits = options.minimumSignificantDigits

        const notation = options.notation
        if (notation !== undefined) {
            if (!(notation == "standard" || notation == "scientific" || notation == "engineering" || notation == "compact")) {
                throw new RangeError(`invalid value "${notation}" for option notation`)
            }
            numFmtOptions.notation = notation
        }

        // numFmtOptions.numberingSystem = options.numberingSystem

        const style = options.style
        if (style !== undefined) {
            if (!(style == "decimal" || style == "percent" || style == "currency" || style == "unit")) {
                throw new RangeError(`invalid value "${style}" for option style`)
            }
            numFmtOptions.style = style
        }

        numFmtOptions.unit = options.unit

        const unitDisplay = options.unitDisplay
        if (unitDisplay !== undefined) {
            if (!(unitDisplay == "short" || unitDisplay == "long" || unitDisplay == "narrow")) {
                throw new RangeError(`invalid value "${unitDisplay}" for option unitDisplay`)
            }
            numFmtOptions.unitDisplay = unitDisplay
        }

        numFmtOptions.useGrouping = options.useGrouping

        return numFmtOptions
    }

    /**
     * Converts the BigInt to a string in base 10.
     *
     * @returns { string } A string representation of the BigInt in base 10.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public override toString(): string {
        return this.toString(10)
    }

    /**
     * Returns a string representation of the BigInt object.
     *
     * @param { int } radix An integer in the range 2 through 36 specifying the base to use for representing numeric
     *     values.
     * @returns { string } A string representing the specified BigInt object.
     * @throws { RangeError } Throw RangeError when radix is not between 2 and 36
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public toString(radix: int): string {
        if (radix < 2 || radix > 36) {
            throw new RangeError(BigInt.INVALID_RADIX_MESSAGE)
        }
        if (this.isZero()) {
            return "0"
        }
        if ((radix & (radix - 1)) == 0) {
            return this.toStringPowerOfTwo(radix)
        }
        // Other radices use the same unsigned single-limb division as arithmetic.
        let digits = this.bytes
        // Group as many radix digits as fit in one unsigned limb.
        let divisor = radix.toLong()
        let width = 1
        while (divisor * radix <= BigInt.maskSys) {
            divisor *= radix
            ++width
        }
        const chunks = new Array<string>()
        while (digits.length != 0) {
            const qr = BigInt.divideByDigit(digits, divisor)
            digits = qr[0]
            const chunk = qr[1].toString(radix)
            chunks.push(digits.length == 0 ? chunk : chunk.padStart(width, '0'))
        }
        const result = new StringBuilder()
        if (this.negative()) {
            result.append(c'-')
        }
        for (let i = chunks.length - 1; i >= 0; --i) {
            result.append(chunks[i])
        }
        return result.toString()
    }

    private toStringPowerOfTwo(radix: int): string {
        const width = 31 - Math.clz32(radix)
        const bits = (this.length() - 1).toLong() * 32 + 32 - Math.clz32(this.bytes[this.length() - 1])
        const chars = "0123456789abcdefghijklmnopqrstuvwxyz"
        const result = new StringBuilder()
        if (this.negative()) {
            result.append(c'-')
        }
        // Each output digit reads at most two adjacent limbs, including radix 8 and 32.
        for (let bit = ((bits - 1) / width) * width; bit >= 0; bit -= width) {
            const word = (bit / 32).toInt()
            const offset = (bit % 32).toInt()
            let digit = this.bytes[word] >>> offset
            if (offset + width > 32 && word + 1 < this.length()) {
                digit |= this.bytes[word + 1] << (32 - offset)
            }
            result.append(chars.charAt(digit & (radix - 1)))
        }
        return result.toString()
    }

    /**
     * Returns the primitive value of the specified BigInt object.
     *
     * @returns { BigInt } The primitive value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public valueOf(): BigInt {
        return this
    }

    /**
     * Clamps a BigInt to a signed integer with the specified number of bits.
     *
     * @param { long } bits The number of bits for the signed integer representation.
     * @param { BigInt } num The BigInt value to clamp.
     * @returns { BigInt } A BigInt value clamped to the specified number of bits as a signed integer.
     * @throws { RangeError } Throw RangeError when bits is less than 0 or greater than Double.MAX_SAFE_INTEGER
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static asIntN(bits: long, num: BigInt): BigInt {
        if (bits < 0 || bits > Double.MAX_SAFE_INTEGER) {
            throw new RangeError('bits < 0 or bits > Double.MAX_SAFE_INTEGER')
        }
        if (bits == 0 || num.isZero()) {
            return 0n
        }
        if (bits > num.length() * BigInt.shiftSys) {
            return num
        }

        // 2^(bits-1)
        const half = 1n << new BigInt(bits-1)
        // 2^(bits)-1 = 2 * half - 1
        let mask = 2n * half - 1n
        const masked = num & mask
        // maxRepresentable = 2^(bits) = mask + 1
        // if masked > 2^(bits-1) : masked - maxRepresentableValue : masked
        return masked >= half ? masked - (mask + 1n) : masked
    }

    /**
     * Clamps a BigInt to an unsigned integer with the specified number of bits.
     *
     * @param { long } bits The number of bits for the unsigned integer representation.
     * @param { BigInt } num The BigInt value to clamp.
     * @returns { BigInt } A BigInt value clamped to the specified number of bits as an unsigned integer.
     * @throws { RangeError } Throw RangeError when bits is less than 0 or greater than Double.MAX_SAFE_INTEGER
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static asUintN(bits: long, num: BigInt): BigInt {
        if (bits < 0 || bits > Double.MAX_SAFE_INTEGER) {
            throw new RangeError('bits < 0 or bits > Double.MAX_SAFE_INTEGER')
        }
        if (bits == 0 || num.isZero()) {
            return 0n
        }
        if (bits >= num.length() * BigInt.shiftSys && num.positive()) {
            return num
        }
        return num & ((1n << (new BigInt(bits))) - 1n)
    }

    /**
     * Returns whether the BigInt is negative.
     *
     * @returns { boolean } True if negative, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public negative(): boolean {
        return this.sign < 0
    }

    /**
     * Returns whether the BigInt is positive.
     *
     * @returns { boolean } True if positive (including zero), false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public positive(): boolean {
        return this.sign >= 0
    }

    private length(): int {
        return this.bytes.length
    }

    private isZero(): boolean {
        return this.sign == 0
    }

    // remove leading 0x0
    private static stripLeadingZeros(d: ValueArray<int>): ValueArray<int> {
        let length = d.length
        while (length > 0 && d[length - 1] == 0) {
            --length
        }
        if (length == d.length) {
            return d
        }
        const result = new ValueArray<int>(length)
        copyTo(d, result, 0, 0, length)
        return result
    }

    /**
     * Adds another BigInt to this one.
     *
     * @param { BigInt } other The value to add.
     * @returns { BigInt } The result of the addition.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorAdd(other: BigInt): BigInt {
        if (this.sign == other.sign) {
            return new BigInt(this.sign, BigInt.addMagnitude(this.bytes, other.bytes))
        }
        const cmp = BigInt.compareMagnitude(this.bytes, other.bytes)
        if (cmp >= 0) {
            return new BigInt(this.sign, BigInt.subtractMagnitude(this.bytes, other.bytes))
        }
        return new BigInt(other.sign, BigInt.subtractMagnitude(other.bytes, this.bytes))
    }

    /**
     * Subtracts another BigInt from this one.
     *
     * @param { BigInt } other The value to subtract.
     * @returns { BigInt } The result of the subtraction.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorSubtract(other: BigInt): BigInt {
        let rhs = other.negate()
        return this.operatorAdd(rhs)
    }

    /**
     * Multiplies this BigInt by another.
     *
     * @param { BigInt } other The multiplier.
     * @returns { BigInt } The result of the multiplication.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorMultiply(other: BigInt): BigInt {
        if (this.isZero() || other.isZero()) {
            return new BigInt()
        }
        const product = new ValueArray<int>(this.length() + other.length())
        for (let i = 0; i < this.length(); ++i) {
            const l = this.bytes[i].toLong() & BigInt.maskSys
            BigInt.accumulateProduct(product, i, other.bytes, l, 0)
        }
        return new BigInt(this.sign * other.sign, product)
    }

    private static compareMagnitude(lhs: ValueArray<int>, rhs: ValueArray<int>): int {
        if (lhs.length != rhs.length) {
            return lhs.length < rhs.length ? -1 : 1
        }
        for (let i = lhs.length - 1; i >= 0; --i) {
            const l = lhs[i].toLong() & BigInt.maskSys
            const r = rhs[i].toLong() & BigInt.maskSys
            if (l != r) {
                return l < r ? -1 : 1
            }
        }
        return 0
    }

    private static addMagnitude(lhs: ValueArray<int>, rhs: ValueArray<int>): ValueArray<int> {
        const len = max(lhs.length, rhs.length)
        const result = new ValueArray<int>(len + 1)
        let carry: long = 0
        for (let i = 0; i < len; ++i) {
            const l = i < lhs.length ? lhs[i].toLong() & BigInt.maskSys : (0 as long)
            const r = i < rhs.length ? rhs[i].toLong() & BigInt.maskSys : (0 as long)
            const sum = l + r + carry
            result[i] = sum.toInt()
            carry = sum >>> 32
        }
        result[len] = carry.toInt()
        return result
    }

    // lhs >= rhs, both normalized magnitudes.
    private static subtractMagnitude(lhs: ValueArray<int>, rhs: ValueArray<int>): ValueArray<int> {
        const result = new ValueArray<int>(lhs.length)
        let borrow: long = 0
        for (let i = 0; i < lhs.length; ++i) {
            const r = i < rhs.length ? rhs[i].toLong() & BigInt.maskSys : (0 as long)
            const diff = (lhs[i].toLong() & BigInt.maskSys) - r - borrow
            result[i] = diff.toInt()
            borrow = diff < 0 ? (1 as long) : (0 as long)
        }
        return BigInt.stripLeadingZeros(result)
    }

    // Multiply by one unsigned limb and add a limb (also used by parsing).
    private static multiplyAddDigit(lhs: ValueArray<int>, digit: long, carry: long): ValueArray<int> {
        const result = new ValueArray<int>(lhs.length + 1)
        BigInt.accumulateProduct(result, 0, lhs, digit, carry)
        return BigInt.stripLeadingZeros(result)
    }

    private static accumulateProduct(result: ValueArray<int>, offset: int, lhs: ValueArray<int>,
                                     digit: long, carry: long): void {
        for (let i = 0; i < lhs.length; ++i) {
            // The unsigned sum fits in 64 bits, including the accumulated limb and carry.
            const sum = (lhs[i].toLong() & BigInt.maskSys) * digit +
                (result[offset + i].toLong() & BigInt.maskSys) + carry
            result[offset + i] = sum.toInt()
            carry = sum >>> 32
        }
        result[offset + lhs.length] = carry.toInt()
    }

    private static divideByDigit(lhs: ValueArray<int>, divisor: long): [ValueArray<int>, long] {
        const result = new ValueArray<int>(lhs.length)
        let remainder: long = 0
        for (let i = lhs.length - 1; i >= 0; --i) {
            // Two half limbs keep the intermediate in the positive signed-long range.
            let n = (remainder << 16) | (lhs[i] >>> 16).toLong()
            const hi = n / divisor
            n = ((n % divisor) << 16) | (lhs[i] & 0xffff).toLong()
            result[i] = ((hi << 16) | (n / divisor)).toInt()
            remainder = n % divisor
        }
        return [BigInt.stripLeadingZeros(result), remainder]
    }

    private doDivide(other: BigInt): [ValueArray<int>, ValueArray<int>] {
        const divisor = other.bytes
        if (BigInt.compareMagnitude(this.bytes, divisor) < 0) {
            return [[] as ValueArray<int>, this.bytes]
        }
        if (divisor.length == 1) {
            const qr = BigInt.divideByDigit(this.bytes, divisor[0].toLong() & BigInt.maskSys)
            return [qr[0], BigInt.stripLeadingZeros(BigInt.fromUnsignedLong(qr[1]))]
        }
        const quotient = new ValueArray<int>(this.length())
        let remainder: ValueArray<int> = []
        for (let i = this.length() - 1; i >= 0; --i) {
            const next = new ValueArray<int>(remainder.length + 1)
            next[0] = this.bytes[i]
            copyTo(remainder, next, 1, 0, remainder.length)
            remainder = BigInt.stripLeadingZeros(next)
            if (BigInt.compareMagnitude(remainder, divisor) < 0) {
                continue
            }
            // Select the largest limb whose product fits. The inclusive interval
            // shrinks on every iteration, even at the maximum unsigned limb.
            let low: long = 1
            let high = BigInt.maskSys
            while (low <= high) {
                const mid = low + (high - low) / 2
                const product = BigInt.multiplyAddDigit(divisor, mid, 0)
                if (BigInt.compareMagnitude(product, remainder) <= 0) {
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            quotient[i] = high.toInt()
            remainder = BigInt.subtractMagnitude(remainder, BigInt.multiplyAddDigit(divisor, high, 0))
        }
        return [quotient, remainder]
    }

    private operatorDivideInternal(other: BigInt): [BigInt, BigInt] {
        if (other.isZero()) {
            throw new Error("BigInt: division by zero")
        }

        const qr = this.doDivide(other)
        return [new BigInt(this.sign * other.sign, qr[0]), new BigInt(this.sign, qr[1])]
    }

    /**
     * Divides this BigInt by another.
     *
     * @param { BigInt } other The divisor.
     * @returns { BigInt } The quotient of the division.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorDivide(other: BigInt): BigInt {
        return (this.operatorDivideInternal(other))[0]
    }

    /**
     * Calculates the remainder of division of this BigInt by another.
     *
     * @param { BigInt } other The divisor.
     * @returns { BigInt } The remainder.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorModule(other: BigInt): BigInt {
        return (this.operatorDivideInternal(other))[1]
    }

    private bitwiseHelper(other:BigInt, fn:(a:int, b:int)=>int): BigInt {
        let max_len = max(this.length(), other.length())
        let lhs: ValueArray<int> = this.as2sComplementBytes(max_len - this.length())
        let rhs: ValueArray<int> = other.as2sComplementBytes(max_len - other.length())

        let res: ValueArray<int> = new ValueArray<int>(max_len + 1)

        for (let i = 0; i <= max_len; i++) {
            res[i] = fn(lhs[i], rhs[i])
        }

        let sign: int = 1

        if (res[res.length - 1] == -1) {
            sign = -1
            res = BigInt.to2sComplement(res)
        }

        return new BigInt(sign, res)
    }

    /**
     * Performs bitwise OR operation with another BigInt.
     *
     * @param { BigInt } other The other BigInt.
     * @returns { BigInt } The result of the bitwise OR.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorBitwiseOr(other: BigInt): BigInt {
        return this.bitwiseHelper(other, (a:int, b:int) => {return (a | b)})
    }

    /**
     * Performs bitwise AND operation with another BigInt.
     *
     * @param { BigInt } other The other BigInt.
     * @returns { BigInt } The result of the bitwise AND.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorBitwiseAnd(other: BigInt): BigInt {
        return this.bitwiseHelper(other, (a:int, b:int) => {return (a & b)})
    }

    /**
     * Performs bitwise XOR operation with another BigInt.
     *
     * @param { BigInt } other The other BigInt.
     * @returns { BigInt } The result of the bitwise XOR.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorBitwiseXor(other: BigInt): BigInt {
        return this.bitwiseHelper(other, (a:int, b:int) => {return (a ^ b)})
    }

    /**
     * Checks if this BigInt is greater than another.
     *
     * @param { BigInt } other The value to compare with.
     * @returns { boolean } True if this is greater than other, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorGreaterThan(other: BigInt): boolean {
        if (this.sign != other.sign) {
            return this.sign > other.sign
        }
        return this.sign * BigInt.compareMagnitude(this.bytes, other.bytes) > 0
    }

    /**
     * Checks if this BigInt is less than another.
     *
     * @param { BigInt } other The value to compare with.
     * @returns { boolean } True if this is less than other, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorLessThan(other: BigInt): boolean {
        return other > this
    }

    /**
     * Checks if this BigInt is greater than or equal to another.
     *
     * @param { BigInt } other The value to compare with.
     * @returns { boolean } True if this is greater than or equal to other, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorGreaterThanEqual(other: BigInt): boolean {
        return !(other > this)
    }

    /**
     * Checks if this BigInt is less than or equal to another.
     *
     * @param { BigInt } other The value to compare with.
     * @returns { boolean } True if this is less than or equal to other, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorLessThanEqual(other: BigInt): boolean {
        return !(other < this)
    }

    /**
     * Shifts the BigInt to the left by a specified number of bits.
     *
     * @param { BigInt } other The number of bits to shift.
     * @returns { BigInt } The shifted BigInt.
     * @throws { Error } Throw Error when the positive shift exceeds the supported digit limit.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorLeftShift(other: BigInt): BigInt {
        if (other.negative()) {
            return this.operatorRightShift(other.negate())
        }
        if (this.isZero() || other.isZero()) {
            return this
        }
        // Retain the supported shift limit and check before narrowing or allocating.
        if (other > new BigInt(BigInt.maskSys)) {
            throw new Error("BigInt: too many digits in integer")
        }
        const count = other.getLong()
        const wordShift = (count / 32).toInt()
        const bitShift = (count % 32).toInt()
        const len = this.length().toLong() + wordShift + (bitShift == 0 ? 0 : 1)
        if (len > Int.MAX_VALUE) {
            throw new Error("BigInt: too many digits in integer")
        }
        const result = new ValueArray<int>(len.toInt())
        let carry: long = 0
        for (let i = 0; i < this.length(); ++i) {
            const shifted = ((this.bytes[i].toLong() & BigInt.maskSys) << bitShift) | carry
            result[i + wordShift] = shifted.toInt()
            carry = shifted >>> 32
        }
        if (bitShift != 0) {
            result[result.length - 1] = carry.toInt()
        }
        return new BigInt(this.sign, result)
    }

    /**
     * Shifts the BigInt to the right by a specified number of bits.
     *
     * @param { BigInt } other The number of bits to shift.
     * @returns { BigInt } The shifted BigInt.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorRightShift(other: BigInt): BigInt {
        if (other.negative()) {
            return this.operatorLeftShift(other.negate())
        }
        if (this.isZero() || other.isZero()) {
            return this
        }
        // Compare the full count before converting to long (which truncates).
        if (other >= new BigInt(this.length().toLong() * 32)) {
            return this.negative() ? new BigInt(-1) : new BigInt()
        }
        const count = other.getLong()
        const wordShift = (count / 32).toInt()
        const bitShift = (count % 32).toInt()
        const source = this.as2sComplementBytes(0)
        const result = new ValueArray<int>(source.length - wordShift)
        let carry = this.negative() ? -1 : 0
        for (let i = source.length - 1; i >= wordShift; --i) {
            result[i - wordShift] = bitShift == 0 ? source[i] :
                (source[i] >>> bitShift) | (carry << (32 - bitShift))
            carry = source[i]
        }
        return new BigInt(this.sign, this.negative() ? BigInt.to2sComplement(result) : result)
    }

    /**
     * Increments the BigInt value by 1.
     *
     * @returns { BigInt } The incremented value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorIncrement(): BigInt {
        return new BigInt(1) + this
    }

    /**
     * Decrements the BigInt value by 1.
     *
     * @returns { BigInt } The decremented value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorDecrement(): BigInt {
        return this - new BigInt(1)
    }

    /**
     * Performs bitwise NOT operation on the BigInt.
     *
     * @returns { BigInt } The result of the bitwise NOT.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public operatorBitwiseNot(): BigInt {
        return this.negate().operatorSubtract(new BigInt(1))
    }

    /**
     * Returns the base to the exponent power.
     *
     * @param { BigInt } exponent The exponent value.
     * @returns { BigInt } The result of base^exponent.
     * @throws { RangeError } Throw RangeError when exponent is negative.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public pow(exponent: BigInt): BigInt {
        if (exponent.negative()) {
            throw new RangeError("Exponent must be non-negative")
        }
        let result = new BigInt(1)
        let base = this
        let exp = exponent
        while (!exp.isZero()) {
            if ((exp.bytes[0] & 1) != 0) {
                result = result * base
            }
            exp = exp >> 1n
            if (!exp.isZero()) {
                base = base * base
            }
        }
        return result
    }

    /**
     * Returns the negation of the BigInt.
     *
     * @returns { BigInt } The negated value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public negate(): BigInt {
        return new BigInt(-this.sign, this.bytes)
    }

    private as2sComplementBytes(pad: int): ValueArray<int> {
        let size = this.length() + pad + 1
        let bytes: ValueArray<int> = new ValueArray<int>(size)

        for (let i = 0; i < size; i++) {
            bytes[i] = i<this.length() ? this.bytes[i] : 0
        }

        return this.negative() ? BigInt.to2sComplement(bytes) : bytes
    }

    private static processRadixPrefix(s: string): [string, int] {
        if (s.length >= 2 && s.charAt(0) == c'0') {
            const secondChar = s.charAt(1).toLowerCase()
            switch (secondChar) {
                case c'b':
                    return [s.substring(2), 2]
                case c'o':
                    return [s.substring(2), 8]
                case c'x':
                    return [s.substring(2), 16]
            }
        }
        return [s, 10]
    }

    private static parseFromString(s: string): [ValueArray<int>, int] {
        if (s.isEmpty()) {
            return [[] as ValueArray<int>, 0]
        }
        const prefixed = BigInt.processRadixPrefix(s)
        s = prefixed[0]
        const radix = prefixed[1]
        const invalid = "BigInt.parseFromString(): provided string is invalid"
        if (s.isEmpty()) {
            throw new Error(invalid)
        }
        let sign = 1
        let start = 0
        // Legacy radix strings allow a sign after the prefix, not before it.
        if (s.charAt(0) == c'-' || s.charAt(0) == c'+') {
            sign = s.charAt(0) == c'-' ? -1 : 1
            start = 1
        }
        let digits = new Array<int>()
        let fraction = -1
        let i = start
        for (; i < s.length; ++i) {
            const c = s.charAt(i)
            const digit = BigInt.digitValue(c)
            if (digit >= 0 && digit < radix) {
                digits.push(digit)
            } else if (c == c'_' && i > start && i + 1 < s.length &&
                BigInt.isDigit(s.charAt(i - 1), radix) && BigInt.isDigit(s.charAt(i + 1), radix)) {
                continue
            } else if (radix == 10 && c == c'.' && fraction < 0) {
                fraction = digits.length
            } else if (radix == 10 && (c == c'e' || c == c'E')) {
                break
            } else {
                throw new Error(invalid)
            }
        }
        // Preserve the legacy zero mantissa spelling ".e+4" accepted by ArkTS.
        if (digits.length == 0 && fraction < 0) {
            throw new Error(invalid)
        }
        let exponent: long = 0
        if (i < s.length) {
            ++i
            let expSign = 1
            if (i < s.length && (s.charAt(i) == c'+' || s.charAt(i) == c'-')) {
                expSign = s.charAt(i) == c'-' ? -1 : 1
                ++i
            }
            if (i == s.length || !BigInt.isDigit(s.charAt(i), 10)) {
                throw new Error(invalid)
            }
            for (; i < s.length; ++i) {
                const c = s.charAt(i)
                if (c == c'_' && i + 1 < s.length && BigInt.isDigit(s.charAt(i - 1), 10) &&
                    BigInt.isDigit(s.charAt(i + 1), 10)) {
                    continue
                }
                if (!BigInt.isDigit(c, 10)) {
                    throw new Error(invalid)
                }
                // Saturate rather than overflow; an exponent this large cannot
                // cancel a representable nonzero fraction or fit the digit array.
                exponent = min(exponent * 10 + BigInt.digitValue(c), Int.MAX_VALUE.toLong() * 32)
            }
            exponent *= expSign
        }
        const shift = exponent - (fraction < 0 ? 0 : digits.length - fraction)
        let first = 0
        while (first < digits.length && digits[first] == 0) {
            ++first
        }
        if (first == digits.length) {
            return [[] as ValueArray<int>, 0]
        }
        const end = digits.length.toLong() + min(shift, (0 as long))
        for (let j = digits.length - 1; j >= end; --j) {
            if (digits[j] != 0) {
                throw new Error("Can't convert number " + s + " to BigInt because it's not an integer")
            }
        }
        if (end + max(shift, (0 as long)) > Int.MAX_VALUE) {
            throw new Error("BigInt: too many digits in integer")
        }
        let bytes: ValueArray<int> = []
        for (let j = first; j < end; ++j) {
            bytes = BigInt.multiplyAddDigit(bytes, radix.toLong(), digits[j].toLong())
        }
        for (let j: long = 0; j < shift; ++j) {
            bytes = BigInt.multiplyAddDigit(bytes, 10, 0)
        }
        return [bytes, sign]
    }

    private static digitValue(c: char): int {
        if (c >= c'0' && c <= c'9') {
            return c.toInt() - c'0'.toInt()
        }
        const lower = c.toLowerCase()
        if (lower >= c'a' && lower <= c'z') {
            return lower.toInt() - c'a'.toInt() + 10
        }
        return -1
    }

    private static isDigit(c: char, radix: int): boolean {
        const digit = BigInt.digitValue(c)
        return digit >= 0 && digit < radix
    }

    private static to2sComplement(input: ValueArray<int>): ValueArray<int> {
        // Perform 2's complement for negative numbers.
        let carry: long = 1
        for (let i = 0; i < input.length; i++) {
            let sum: long = (~input[i]).toLong() & BigInt.maskSys
            sum += carry
            input[i] = sum.toInt()
            carry = sum >>> BigInt.shiftSys
        }
        return input
    }

    /**
     * Returns the value of an object as a double
     *
     * @returns { double } The double value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public doubleValue(): double {
        if (this.isZero()) {
            return 0.0
        }
        const bits = (this.length() - 1).toLong() * 32 + 32 - Math.clz32(this.bytes[this.length() - 1])
        if (bits > 1024) {
            return this.sign * Double.POSITIVE_INFINITY
        }
        // Take the leading 53 bits and round once, to nearest with ties to even.
        const shift = max(bits - 53, (0 as long)).toInt()
        let mantissa: long = 0
        for (let bit = bits.toInt() - 1; bit >= shift; --bit) {
            mantissa = (mantissa << 1) | ((this.bytes[bit / 32] >>> (bit % 32)) & 1).toLong()
        }
        if (shift > 0) {
            const roundBit = shift - 1
            const word = roundBit / 32
            const bit = roundBit % 32
            if (((this.bytes[word] >>> bit) & 1) != 0) {
                let sticky = (this.bytes[word].toLong() & (((1 as long) << bit) - 1)) != 0
                for (let i = 0; i < word && !sticky; ++i) {
                    sticky = this.bytes[i] != 0
                }
                if (sticky || (mantissa & 1) != 0) {
                    ++mantissa
                }
            }
        }
        return this.sign * mantissa.toDouble() * Math.pow(2.0, shift.toDouble())
    }

    /**
     * Returns the value of an object as a long
     *
     * @returns { long } The long value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getLong(): long {
        let buff = 0 as long
        const bytes = this.bytes
        const num = min(2, bytes.length)
        for (let i = 0; i < num; ++i) {
            buff += (bytes[i].toLong() & BigInt.maskSys) << i * BigInt.shiftSys
        }
        return this.sign * buff
    }

    /**
     * Return current value clipped to unsigned long
     *
     * @returns { long } The unsigned long value.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getULong(): long {
        return this.getLong()
    }

    /**
     * Creates a new instance of BigInt from existing BigInt number
     *
     * @param { BigInt } value BigInt value
     * @returns { BigInt } A new BigInt instance from existing BigInt number
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    static $_invoke(value: BigInt): BigInt {
        return new BigInt(value)
    }

    /**
     * Creates a new instance of BigInt from existing Long number
     *
     * @param { Long } value BigInt value
     * @returns { BigInt } A new BigInt instance from existing Long number
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    static $_invoke(value: long): BigInt {
        return new BigInt(value)
    }

    /**
     * Creates a new instance of BigInt from number instance
     *
     * @param { number } value number value
     * @returns { BigInt } A new BigInt instance from number instance
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    static $_invoke(value: Double): BigInt {
        return new BigInt(value)
    }

    /**
     * Creates a new instance of BigInt from string
     *
     * @param { string } value string value
     * @returns { BigInt } A new BigInt instance from string
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    static $_invoke(value: string): BigInt {
        return new BigInt(value)
    }

    /**
     * Creates a new instance of BigInt from boolean
     *
     * @param { boolean } value boolean value
     * @returns { BigInt } A new BigInt instance from boolean
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    static $_invoke(value: boolean): BigInt {
        return new BigInt(value)
    }

    /**
     * Creates a new instance of BigInt from union of bigint/number/string/boolean
     *
     * @param { BigInt | Number | String | Boolean } value source value
     * @returns { BigInt } A new BigInt instance from union of bigint/number/string/boolean
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    static $_invoke(value: BigInt | Double | String | Boolean): BigInt {
        if (value instanceof BigInt) {
            return new BigInt(value as BigInt)
        } else if (value instanceof Double) {
            return new BigInt(value as Double)
        } else if (value instanceof String) {
            return new BigInt(value as String)
        } else if (value instanceof Boolean) {
            return new BigInt(value as Boolean)
        }
        // @SuppressWarnings("W0026")
        return new BigInt(0)
    }

    private static fromDoubleInteger(d: double): BigInt {
        // Called only for finite integral doubles outside the safe integer range.
        const bits = Double.bitCastToLong(d)
        const exponent = (((bits >>> 52) & 0x7ff) - 1023 - 52).toInt()
        const mantissa = (bits & (((1 as long) << 52) - 1)) | ((1 as long) << 52)
        const result = new BigInt(mantissa).operatorLeftShift(new BigInt(exponent))
        return bits < 0 ? result.negate() : result
    }

}
