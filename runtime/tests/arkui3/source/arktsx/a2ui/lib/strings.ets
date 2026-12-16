/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import {
    DynamicType,
    DynamicValue,
    DynamicTypeChecker,
    DynamicValueResolver,
    DynamicPrimitiveValue,
    DataBinding,
    FunctionCall,
} from "./types"

const WHITESPACE_REGEX = new RegExp('\\s')

export function dynamicValueToString(resolver: DynamicValueResolver, value: DynamicValue): string {
    let resolved = resolver.resolveDynamicValueNonMemo(value, DynamicType.AnyType)
    if (resolved == undefined) return ""

    return dynamicPrimitiveToString(resolved)
}

export function dynamicPrimitiveToString(value: DynamicPrimitiveValue): string {
    if (DynamicTypeChecker.isString(value)) {
        return value as string
    } else if (DynamicTypeChecker.isBoolean(value)) {
        // @SuppressWarnings("implicit-truthiness")
        return value ? "true" : "false"
    } else if (DynamicTypeChecker.isNumber(value)) {
        return (value as number).toString()
    } else {
        const list = DynamicTypeChecker.asStringArray(value)
        return list === undefined ? "" : JSON.stringify(list)
    }
}

export function interpolateString(resolver: DynamicValueResolver, template: string): string {
    let parsed = StringTemplate.parse(template)
    if (!parsed) return template

    if (parsed.textChunks.length == 1) {
        return parsed.textChunks[0]
    }

    let sb = new StringBuilder(parsed.textChunks[0])
    for (let i = 0; i < parsed.interpolatedValues.length; i++) {
        let value = parsed.interpolatedValues[i]
        sb.append(dynamicValueToString(resolver, value))
        sb.append(parsed.textChunks[i + 1])
    }
    return sb.toString()
}

class StringTemplate {
    textChunks: string[];
    interpolatedValues: DynamicValue[];
    // constraint: textChunks.length == interpolatedValues.length + 1
    // constraint: textChunks.length >= 1
    // note: if string does not contain interpolated values, textChunks = [string] and interpolatedValues = []

    constructor(textChunks: string[], interpolatedValues: DynamicValue[]) {
        if (textChunks.length < 1) {
            throw new Error("StringTemplate: textChunks must have at least one element")
        }
        if (textChunks.length !== interpolatedValues.length + 1) {
            throw new Error(`StringTemplate: textChunks.length (${textChunks.length}) must equal interpolatedValues.length + 1 (${interpolatedValues.length + 1})`)
        }
        this.textChunks = textChunks
        this.interpolatedValues = interpolatedValues
    }

    static parse(str: string): StringTemplate | undefined {
        const textChunks: string[] = []
        const interpolatedValues: DynamicValue[] = []
        let currentText = new StringBuilder()
        let i = 0

        while (i < str.length) {
            // Check for escaped \${ sequence
            if (str.charCodeAt(i) === 0x5C && i + 1 < str.length && str.charCodeAt(i + 1) === 0x24 &&
                i + 2 < str.length && str.charCodeAt(i + 2) === 0x7B) {
                // Add literal ${ without the backslash
                currentText.append('${')
                i += 3
                continue
            }

            // Check for interpolation start ${
            if (str.charCodeAt(i) === 0x24 && i + 1 < str.length && str.charCodeAt(i + 1) === 0x7B) {
                // Save current text chunk
                textChunks.push(currentText.toString())
                currentText = new StringBuilder()

                // Find matching } with proper nesting
                const startPos = i + 2 // Skip ${
                let braceCount = 1
                let j = startPos

                while (j < str.length && braceCount > 0) {
                    const chCode = str.charCodeAt(j)
                    if (chCode === 0x5C && j + 1 < str.length && str.charCodeAt(j + 1) === 0x7B) {
                        // Skip escaped { in expression
                        j += 2
                    } else if (chCode === 0x7B) {
                        braceCount++
                        j++
                    } else if (chCode === 0x7D) {
                        braceCount--
                        if (braceCount === 0) {
                            break
                        }
                        j++
                    } else {
                        j++
                    }
                }

                if (braceCount !== 0) {
                    // Unmatched braces - parse failure
                    return undefined
                }

                // Extract expression content (between ${ and })
                const expression = str.substring(startPos, j)

                // Parse the expression
                const dynamicValue = StringTemplate.parseExpression(expression)
                if (dynamicValue === undefined) {
                    return undefined
                }

                interpolatedValues.push(dynamicValue)

                // Move past the closing }
                i = j + 1
                continue
            }

            // Regular character
            currentText.append(str.charAt(i))
            i++
        }

        // Add final text chunk
        textChunks.push(currentText.toString())

        // Validate constraint: textChunks.length == interpolatedValues.length + 1
        if (textChunks.length !== interpolatedValues.length + 1) {
            // This should never happen with correct parsing logic
            return undefined
        }

        // Create and return StringTemplate
        return new StringTemplate(textChunks, interpolatedValues)
    }

    // Parse a single-quoted string literal with escape sequences
    private static parseQuotedString(state: ParserState): string | undefined {
        if (!state.consume("'")) {
            return undefined
        }
        let result = new StringBuilder()
        while (state.hasMore()) {
            const ch = state.advance()
            if (ch.toString() == '\\') {
                // Escape sequence
                if (!state.hasMore()) {
                    return undefined
                }
                const next = state.advance()
                if (next === "'" || next == '\\') {
                    result.append(next)
                } else {
                    // Invalid escape sequence
                    return undefined
                }
            } else if (ch === "'") {
                // Closing quote
                return result.toString()
            } else {
                result.append(ch)
            }
        }
        // Unclosed string
        return undefined
    }

    // Parse a JSON-like literal (number, boolean, null)
    private static parseLiteral(state: ParserState): DynamicValue | undefined {
        state.skipWhitespace()
        if (!state.hasMore()) {
            return undefined
        }

        const startPos = state.position

        // Check for true, false, null
        if (state.isAt("true")) {
            state.position += 4
            return true
        }
        if (state.isAt("false")) {
            state.position += 5
            return false
        }

        // Parse number
        const firstChar = state.peek()
        if (firstChar === '-' || (firstChar >= '0' && firstChar <= '9')) {
            let hasDecimal = false
            let hasExponent = false
            let hasDigit = false

            // Consume optional minus sign
            if (firstChar === '-') {
                state.advance()
            }

            // Parse integer part
            while (state.hasMore() && state.peek() >= '0' && state.peek() <= '9') {
                state.advance()
                hasDigit = true
            }

            // Parse decimal part
            if (state.hasMore() && state.peek() === ".") {
                state.advance()
                hasDecimal = true
                while (state.hasMore() && state.peek() >= '0' && state.peek() <= '9') {
                    state.advance()
                    hasDigit = true
                }
                if (!hasDigit) {
                    // No digits after decimal point
                    state.position = startPos
                    return undefined
                }
            }

            // Parse exponent
            if (state.hasMore() && (state.peek() === "e" || state.peek() === "E")) {
                state.advance()
                hasExponent = true
                if (state.hasMore() && (state.peek() === '+' || state.peek() === '-')) {
                    state.advance()
                }
                let exponentDigits = false
                while (state.hasMore() && state.peek() >= '0' && state.peek() <= '9') {
                    state.advance()
                    exponentDigits = true
                }
                if (!exponentDigits) {
                    // No digits after exponent
                    state.position = startPos
                    return undefined
                }
            }

            if (!hasDigit) {
                state.position = startPos
                return undefined
            }

            // Extract number substring and parse
            const numStr = state.input.substring(startPos, state.position)
            const num = parseFloat(numStr)
            if (isNaN(num)) {
                state.position = startPos
                return undefined
            }
            return num
        }

        // Not a literal
        return undefined
    }

    // Parse a nested expression starting with ${ (used inside function arguments)
    private static parseNestedExpression(state: ParserState): DynamicValue | undefined {
        state.skipWhitespace()
        if (!state.consume("$")) {
            return undefined
        }
        if (!state.consume("{")) {
            return undefined
        }
        // Find matching } with brace counting
        let braceCount = 1
        const startPos = state.position
        while (state.hasMore() && braceCount > 0) {
            const ch = state.advance()
            if (ch.toString() == '\\' && state.peek() == '{') {
                // Skip escaped { in expression
                state.advance()
            } else if (ch.toString() == '{') {
                braceCount++
            } else if (ch.toString() == '}') {
                braceCount--
                if (braceCount === 0) {
                    // Found matching }
                    const content = state.input.substring(startPos, state.position - 1) // exclude the }
                    return StringTemplate.parseExpression(content)
                }
            }
        }
        // Unmatched braces
        return undefined
    }

    // Parse argument value (literal, nested expression, or data binding)
    private static parseArgumentValue(state: ParserState): DynamicValue | undefined {
        state.skipWhitespace()
        if (!state.hasMore()) {
            return undefined
        }

        const nextChar = state.peek()
        if (nextChar === "'") {
            // Quoted string literal
            const str = StringTemplate.parseQuotedString(state)
            return str
        } else if (nextChar == '$') {
            // Nested expression ${...}
            return StringTemplate.parseNestedExpression(state)
        } else {
            // Try parsing as literal (number, boolean, null)
            return StringTemplate.parseLiteral(state)
        }
    }

    // Parse named arguments for function calls
    private static parseFunctionArguments(state: ParserState): Map<string, DynamicValue> | undefined {
        const args = new Map<string, DynamicValue>()
        state.skipWhitespace()

        // Empty arguments
        if (!state.hasMore()) {
            return args
        }

        while (state.hasMore()) {
            // Parse argument name (identifier)
            let argName = new StringBuilder()
            while (state.hasMore()) {
                const ch = state.peek()
                if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch === '_') {
                    argName.append(state.advance())
                } else {
                    break
                }
            }
            if (argName.toString().length === 0) {
                // No valid argument name
                return undefined
            }

            // Expect colon
            state.skipWhitespace()
            if (!state.consume(":")) {
                return undefined
            }

            // Parse argument value
            const value = StringTemplate.parseArgumentValue(state)
            if (value === undefined) {
                return undefined
            }

            args.set(argName.toString(), value)

            // Check for comma separator or end
            state.skipWhitespace()
            if (state.hasMore() && state.peek() === ",") {
                state.advance() // consume comma
                state.skipWhitespace()
                // Continue to next argument
            } else {
                // No more arguments
                break
            }
        }

        return args
    }

    // Parse a function call expression
    private static parseFunctionCall(content: string): FunctionCall | undefined {
        // Find opening parenthesis
        const parenIndex = content.indexOf('(')
        if (parenIndex === -1) {
            return undefined
        }

        // Function name is before '('
        const callName = content.substring(0, parenIndex).trim()
        if (callName.length === 0) {
            return undefined
        }

        // Find closing parenthesis (must be at end)
        if (content.charCodeAt(content.length - 1) !== 0x29) {
            return undefined
        }

        // Extract arguments substring between '(' and ')'
        const argsContent = content.substring(parenIndex + 1, content.length - 1)

        // Parse arguments using ParserState
        const argsState = new ParserState(argsContent)
        const args = StringTemplate.parseFunctionArguments(argsState)
        if (args === undefined) {
            return undefined
        }

        // Ensure we consumed all of argsContent (optional trailing whitespace allowed)
        argsState.skipWhitespace()
        if (argsState.hasMore()) {
            return undefined
        }

        const functionCall = new FunctionCall(callName)
        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        args.forEach((value: DynamicValue, key: string): void => {
            functionCall.args.set(key, value)
        })
        return functionCall
    }

    // Parse a data binding expression (JSON Pointer path)
    private static parseDataBinding(content: string): DataBinding | undefined {
        const trimmed = content.trim()
        if (trimmed.length === 0) {
            return undefined
        }
        // For now, require absolute path (starts with '/')
        // TODO: handle relative paths later
        if (!trimmed.startsWith('/')) {
            return undefined
        }
        // Basic validation: path should be a valid JSON Pointer
        // For now, just accept any non-empty string starting with '/'
        return new DataBinding(trimmed)
    }

    // Parse expression content (data binding or function call)
    private static parseExpression(content: string): DynamicValue | undefined {
        const trimmed = content.trim()
        if (trimmed.length === 0) {
            // Empty expression - treat as empty string literal? Spec unclear, return undefined
            return undefined
        }

        // Check if it's a function call (contains parentheses)
        if (trimmed.includes('(')) {
            const functionCall = StringTemplate.parseFunctionCall(trimmed)
            if (functionCall !== undefined) {
                return functionCall
            }
            // If parseFunctionCall fails, fall through to data binding?
            // Could be malformed function call, return undefined
            return undefined
        }

        // Otherwise treat as data binding path
        return StringTemplate.parseDataBinding(trimmed)
    }
}

// Helper class for tracking parsing position within input string
class ParserState {
    input: string
    position: Int
    length: Int

    constructor(input: string) {
        this.input = input
        this.position = 0
        this.length = input.length
    }

    hasMore(): boolean {
        return this.position < this.length
    }

    peek(): string {
        return this.hasMore() ? this.input.charAt(this.position).toString() : ''
    }

    peekAhead(offset: Int): string {
        const pos = this.position + offset
        return pos < this.length ? this.input.charAt(pos).toString() : ''
    }

    advance(): string {
        if (!this.hasMore()) return ''
        const pos = this.position
        this.position++
        return this.input.charAt(pos).toString()
    }

    skipWhitespace(): void {
        while (this.hasMore() && WHITESPACE_REGEX.test(this.peek())) {
            this.advance()
        }
    }

    isAt(str: string): boolean {
        return this.input.substring(this.position, this.position + str.length) === str
    }

    consume(str: string): boolean {
        if (this.isAt(str)) {
            this.position += str.length
            return true
        }
        return false
    }
}
