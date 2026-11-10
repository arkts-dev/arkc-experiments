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

// The language's diagnostic codes, and the diagnostic a refusal carries.
//
// The spec's "Compile-time diagnostic format" requires every diagnostic to carry
// a **stable code**, a severity, a message, a file, a line, a column and a span
// length — and its "Required diagnostic classes" table fixes the ranges: E1xxx
// lexical/parse, E2xxx name and module resolution, E3xxx type checking, E4xxx
// class shape, E5xxx signatures and calls, E6xxx backend lowering, E7xxx
// declaration files, E8xxx runtime.
//
// That is what a *reader* needs, and the reader here is usually a model: a code
// is what makes a failure greppable, diffable against a corpus that names its own
// expectation, and citable back to the spec. A prose message alone is none of
// those. So a refusal is a `DealDiagnostic`, and the code is not decoration.
//
// **The code names the class; the message names the fault.** The spec's own
// examples read that way (`E3001: cannot assign number to int` — the code is the
// class, the sentence is the fault), and this front end's grammar is finer than
// the table: it has one helper for "expected <token> after <something>" where the
// reference has a code per production. So a missing `}` in a class body, an
// unterminated one, and a stray one all carry E1006, and their messages say which
// is which. Where the table has a closer code, the closer code is used — and the
// mapping below is the record of that judgement, so it can be argued with.
//
// The codes are exactly the reference implementation's (`deal.diagnostics.
// DiagnosticCode`); none is invented here.

import { ExtensionError } from "arktsx.capability"

/**
 * The closed set of codes this front end can raise. A code outside it is not a
 * failure this implementation knows how to name — which is the point of the set
 * being closed, and closed *here* rather than at each throw site.
 */
export enum DealCode {
    /** Unrecognized character. */
    E1001,
    /** Unterminated string literal. */
    E1003,
    /** Unterminated multi-line comment. */
    E1004,
    /** Expected '{'. */
    E1005,
    /** Expected '}'. */
    E1006,
    /** Expected identifier. */
    E1007,
    /** Expected ':'. */
    E1008,
    /** Expected '(' after function name. */
    E1009,
    /** Expected ')' after function parameters. */
    E1010,
    /** Expected ':' return type annotation. */
    E1011,
    /** Expected '{' for function body. */
    E1012,
    /** Expected '=' initializer. */
    E1013,
    /** Expected '(' after control-flow keyword. */
    E1014,
    /** Expected ')' after expression. */
    E1015,
    /** Invalid for-loop header. */
    E1017,
    /** Expected ';' after for-loop clause. */
    E1018,
    /** Expected '*' after 'import'. */
    E1019,
    /** Expected string literal module path. */
    E1023,
    /** 'export' must be followed by 'function' or 'class'. */
    E1024,
    /** Expected 'catch' after try block. */
    E1026,
    /** Expected catch variable name. */
    E1028,
    /** Expected ']' in array type. */
    E1031,
    /** Expected type name. */
    E1032,
    /** Invalid assignment target. */
    E1033,
    /** Expected field name in member access. */
    E1034,
    /** Expected ']' to close bracket. */
    E1035,
    /** Numeric literal out of range. */
    E1036,
    /** Expected expression. */
    E1037,
    /** Expected property name or '}' in object literal. */
    E1038,
    /** Expected '(' after 'has'. */
    E1039,
    /** Expected member access in has() expression. */
    E1040,
    /** Invalid template literal. */
    E1042,
    /** Unrecognized compiler directive. */
    E1044,
    /** Invalid compiler directive argument. */
    E1045,
    /** Invalid compiler directive placement or version. */
    E1046,
    /** Import declarations must precede all other top-level declarations. */
    E1048,
    /** Only imports, functions, classes and exports are allowed at module top level. */
    E1049,
    /** Undeclared identifier. */
    E2001,
    /** Redeclaration in same scope. */
    E2002,
    /** User-declared identifiers must not contain '$'. */
    E2008,
    /** Unknown type — the language has no such type. */
    E3004,
    /** Invalid nullable type. */
    E3005,
    /** 'await' on non-async call. */
    E3013,
    /** Class shape validation — the class as declared is not valid. */
    E4001,
    /**
     * Unsupported statement type — this back end cannot lower the construct. The
     * range is the spec's own ("E6xxx backend lowering and ABI errors"); what it
     * means here is narrower than "the language has no such thing": the *program*
     * is well formed and this compiler cannot yet build it, which is a phase
     * boundary and is worded as one.
     */
    E6000,
    /** Common semantic lowering failed — the general back-end refusal. */
    E6005,
    /** The foreign-function surface is not supported by this back end. */
    E6006,
}

/** The code as it is written and spoken: `E1005`. */
export function dealCodeText(code: DealCode): string {
    switch (code) {
        case DealCode.E1001: return "E1001"
        case DealCode.E1003: return "E1003"
        case DealCode.E1004: return "E1004"
        case DealCode.E1005: return "E1005"
        case DealCode.E1006: return "E1006"
        case DealCode.E1007: return "E1007"
        case DealCode.E1008: return "E1008"
        case DealCode.E1009: return "E1009"
        case DealCode.E1010: return "E1010"
        case DealCode.E1011: return "E1011"
        case DealCode.E1012: return "E1012"
        case DealCode.E1013: return "E1013"
        case DealCode.E1014: return "E1014"
        case DealCode.E1015: return "E1015"
        case DealCode.E1017: return "E1017"
        case DealCode.E1018: return "E1018"
        case DealCode.E1019: return "E1019"
        case DealCode.E1023: return "E1023"
        case DealCode.E1024: return "E1024"
        case DealCode.E1026: return "E1026"
        case DealCode.E1028: return "E1028"
        case DealCode.E1031: return "E1031"
        case DealCode.E1032: return "E1032"
        case DealCode.E1033: return "E1033"
        case DealCode.E1034: return "E1034"
        case DealCode.E1035: return "E1035"
        case DealCode.E1036: return "E1036"
        case DealCode.E1037: return "E1037"
        case DealCode.E1038: return "E1038"
        case DealCode.E1039: return "E1039"
        case DealCode.E1040: return "E1040"
        case DealCode.E1042: return "E1042"
        case DealCode.E1044: return "E1044"
        case DealCode.E1045: return "E1045"
        case DealCode.E1046: return "E1046"
        case DealCode.E1048: return "E1048"
        case DealCode.E1049: return "E1049"
        case DealCode.E2001: return "E2001"
        case DealCode.E2002: return "E2002"
        case DealCode.E2008: return "E2008"
        case DealCode.E3004: return "E3004"
        case DealCode.E3005: return "E3005"
        case DealCode.E3013: return "E3013"
        case DealCode.E4001: return "E4001"
        case DealCode.E6000: return "E6000"
        case DealCode.E6005: return "E6005"
        case DealCode.E6006: return "E6006"
    }
    throw new Error(`no text for diagnostic code ${code}`)
}

/**
 * The code's canonical text, as the spec's table words it. A message from a
 * front end is more specific than this — the canonical text is what the code
 * *means*, for a reader who met the code somewhere else.
 */
export function dealCodeMessage(code: DealCode): string {
    switch (code) {
        case DealCode.E1001: return "Unrecognized character"
        case DealCode.E1003: return "Unterminated string literal"
        case DealCode.E1004: return "Unterminated multi-line comment"
        case DealCode.E1005: return "Expected '{'"
        case DealCode.E1006: return "Expected '}'"
        case DealCode.E1007: return "Expected identifier"
        case DealCode.E1008: return "Expected ':'"
        case DealCode.E1009: return "Expected '(' after function name"
        case DealCode.E1010: return "Expected ')' after function parameters"
        case DealCode.E1011: return "Expected ':' return type annotation"
        case DealCode.E1012: return "Expected '{' for function body"
        case DealCode.E1013: return "Expected '=' initializer"
        case DealCode.E1014: return "Expected '(' after control-flow keyword"
        case DealCode.E1015: return "Expected ')' after expression"
        case DealCode.E1017: return "Invalid for-loop header"
        case DealCode.E1018: return "Expected ';' after for-loop clause"
        case DealCode.E1019: return "Expected '*' after 'import'"
        case DealCode.E1023: return "Expected string literal module path"
        case DealCode.E1024: return "'export' must be followed by 'function' or 'class'"
        case DealCode.E1026: return "Expected 'catch' after try block"
        case DealCode.E1028: return "Expected catch variable name"
        case DealCode.E1031: return "Expected ']' in array type"
        case DealCode.E1032: return "Expected type name"
        case DealCode.E1033: return "Invalid assignment target"
        case DealCode.E1034: return "Expected field name in member access"
        case DealCode.E1035: return "Expected ']' to close bracket"
        case DealCode.E1036: return "Numeric literal out of range"
        case DealCode.E1037: return "Expected expression"
        case DealCode.E1038: return "Expected property name or '}' in object literal"
        case DealCode.E1039: return "Expected '(' after 'has'"
        case DealCode.E1040: return "Expected member access (obj.field) in has() expression"
        case DealCode.E1042: return "Invalid template literal"
        case DealCode.E1044: return "Unrecognized compiler directive"
        case DealCode.E1045: return "Invalid compiler directive argument"
        case DealCode.E1046: return "Invalid compiler directive placement or version"
        case DealCode.E1048: return "Import declarations must precede all other top-level declarations"
        case DealCode.E1049: return "Only imports, functions, classes, and exports are allowed at module top level"
        case DealCode.E2001: return "Undeclared identifier"
        case DealCode.E2002: return "Redeclaration in same scope"
        case DealCode.E2008: return "User-declared identifiers must not contain '$'"
        case DealCode.E3004: return "Unknown type"
        case DealCode.E3005: return "Invalid nullable type"
        case DealCode.E3013: return "'await' on non-async call"
        case DealCode.E4001: return "Class field without default is not valid"
        case DealCode.E6000: return "Unsupported statement type"
        case DealCode.E6005: return "Common semantic lowering failed"
        case DealCode.E6006: return "C FFI (@extern-c) is not supported by this backend"
    }
    throw new Error(`no canonical message for diagnostic code ${code}`)
}

/**
 * A refusal, in the shape the spec requires of every compiler diagnostic: the
 * code, the severity, the message, and where it is — including the span, which is
 * what a reader needs to highlight the fault rather than merely find its line.
 *
 * It *is* an `ExtensionError`, because that is what a caller of this front end
 * already catches; the extra fields are the ones the spec asks for and the phase
 * alone cannot carry.
 */
export class DealDiagnostic extends ExtensionError {
    /**
     * The stable code, `E1005`. Not `code`: `Error` already has that — the same
     * reason the interpreter's runtime error spells it `errorCode`.
     */
    readonly errorCode: string
    /** The message without the code or the position — the fault, in words. */
    readonly detail: string
    /** `error` — this front end raises no warnings yet. */
    readonly severity: string
    /** The unit the diagnostic is about: the module as the parser was given it. */
    readonly file: string
    readonly spanLength: int
    /** What the code means, in the spec's own words. */
    readonly meaning: string
    /** The code as a value, so the diagnostic can be rebuilt for another file. */
    private readonly codeValue: DealCode

    constructor(code: DealCode, detail: string, file: string,
        line: int, column: int, spanLength: int = 1) {
        super("deal", `${dealCodeText(code)}: ${detail} (line ${line}, column ${column})`, line, column)
        this.codeValue = code
        this.errorCode = dealCodeText(code)
        this.detail = detail
        this.severity = "error"
        this.file = file
        this.spanLength = spanLength
        this.meaning = dealCodeMessage(code)
    }

    /**
     * The same diagnostic, attributed to the file it was actually about. The
     * lexer reads a *source* and does not know which module it belongs to, so it
     * raises with an empty file and whoever does know fills it in.
     */
    inFile(file: string): DealDiagnostic {
        return new DealDiagnostic(this.codeValue, this.detail, file, this.line, this.column, this.spanLength)
    }

    /**
     * The spec's compile-time diagnostic, one field per line, which is also the
     * shape a model reads best: what, where, and what the code means when the
     * message alone is not enough to act on.
     */
    toText(): string {
        return `code: ${this.errorCode}\n`
            + `severity: ${this.severity}\n`
            + `message: ${this.detail}\n`
            + `file: ${this.file}\n`
            + `line: ${this.line}\n`
            + `column: ${this.column}\n`
            + `span length: ${this.spanLength}\n`
            + `meaning: ${this.meaning}`
    }
}

/** The span a token occupies, for a diagnostic's span length. */
export function tokenSpan(text: string): int {
    return text.length > 0 ? text.length : 1
}
