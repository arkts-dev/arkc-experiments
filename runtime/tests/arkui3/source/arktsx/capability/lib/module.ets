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

import { AbcLinker, InMemoryAbcLinker, Type } from "arkruntime";

import { assemble } from "arktsx.assembler"
import {
    DirectBuffer, ensureDirSync, existsSync, readFileBinarySync, readFileSync, writeBinarySync, writeFileSync,
} from "arktsx.io"
import { ExtensionError } from "./errors"
import { ModuleAst, Param } from "./ast"
import { parseExtension } from "./parser"
import { moduleAstFromJson, looksLikeAstJson } from "./astjson"
import { ExtensionHost } from "./host"
import { ProgramCompiler, GeneratedProgram } from "./codegen"
import { ValueType } from "./types"

/**
 * The pipeline, in one place:
 *
 *   source --parse--> AST --check+codegen--> pandasm text --assemble--> .abc
 *          --link--> Extension (reflectively invokable)
 *
 * Two properties are load-bearing and easy to lose:
 *  - the record name is a pure function of the *source text* (module name +
 *    content hash), so a persisted artifact can be reloaded with no compiler and
 *    no generator in the loop — the `.cap` file alone says what to load;
 *  - every generation gets a fresh record name, so a retired artifact can never
 *    shadow a live one (they are different classes, in different linkers).
 */
/** Which front end produced (or will produce) an extension's AST. */
export enum ExtensionInput {
    Source,
    AstJson,
}

export function detectInput(text: string): ExtensionInput {
    return looksLikeAstJson(text) ? ExtensionInput.AstJson : ExtensionInput.Source
}

/** The one place that turns stored or supplied text into an AST. */
export function readExtensionModule(text: string, input: ExtensionInput): ModuleAst {
    if (input === ExtensionInput.AstJson) return moduleAstFromJson(text)
    return parseExtension(text)
}

/**
 * What a piece of extension text says about itself. No compiler, no host: the
 * store needs this on the reload path, where there is nothing but the file.
 */
export class ExtensionIdentity {
    readonly moduleName: string
    readonly recordName: string

    constructor(moduleName: string, recordName: string) {
        this.moduleName = moduleName
        this.recordName = recordName
    }
}

export function identifyExtensionText(text: string): ExtensionIdentity {
    const ast = readExtensionModule(text, detectInput(text))
    return new ExtensionIdentity(ast.name, recordNameFor(ast.name, text))
}

export class ExtensionSource {
    readonly moduleName: string
    readonly recordName: string
    readonly programText: string
    readonly functionNames: string[]

    constructor(moduleName: string, recordName: string, programText: string, functionNames: string[]) {
        this.moduleName = moduleName
        this.recordName = recordName
        this.programText = programText
        this.functionNames = functionNames
    }
}

/**
 * A compiled extension: the text it came from (language source or AST JSON),
 * its bytecode, and the name that ties them together. The text is kept verbatim
 * because it — not the bytecode — is the durable artifact: the record name is a
 * pure function of it, so the file alone is enough to reload.
 */
export class ExtensionArtifact {
    readonly source: string
    readonly moduleName: string
    readonly recordName: string
    readonly programText: string
    readonly functionNames: string[]
    readonly moduleAst: ModuleAst
    readonly bytes: DirectBuffer

    constructor(source: string, moduleName: string, generated: GeneratedProgram, bytes: DirectBuffer, moduleAst: ModuleAst) {
        this.source = source
        this.moduleName = moduleName
        this.recordName = generated.recordName
        this.programText = generated.text
        this.functionNames = generated.functionNames
        this.moduleAst = moduleAst
        this.bytes = bytes
    }

    /** The bytes are the caller's; nothing else releases them. */
    close(): void {
        this.bytes.close()
    }
}

/** A loaded extension: reflectively invokable static functions. */
export class Extension {
    readonly moduleName: string
    readonly recordName: string
    readonly functionNames: string[]
    /**
     * The AST the bytecode was generated from, when the loader had it. Kept so
     * that a caller who needs a function's *declared* shape — its parameter
     * types, which the VM's reflection does not expose — does not have to read
     * and re-parse the source a second time.
     */
    readonly moduleAst: ModuleAst | undefined
    private cls: Type

    constructor(moduleName: string, recordName: string, functionNames: string[], cls: Type, moduleAst?: ModuleAst) {
        this.moduleName = moduleName
        this.recordName = recordName
        this.functionNames = functionNames
        this.cls = cls
        this.moduleAst = moduleAst
    }

    has(functionName: string): boolean {
        return this.cls.getStaticMethod(functionName) !== undefined
    }

    /**
     * A function's declared parameters, in order — or `undefined` when the AST
     * is not known, which is not the same answer as "takes no arguments".
     */
    paramsOf(functionName: string): Param[] | undefined {
        const moduleAst = this.moduleAst
        if (moduleAst === undefined) {
            return undefined
        }
        for (const declared of moduleAst.functions) {
            if (declared.name === functionName) {
                return declared.params
            }
        }
        return undefined
    }

    invoke(functionName: string, args?: FixedArray<Any>): Any {
        const method = this.cls.getStaticMethod(functionName)
        if (method === undefined) {
            throw new ExtensionError("invoke", `'${functionName}' is not a function of extension '${this.moduleName}'`)
        }
        return method.invoke(args)
    }

    invokeInt(functionName: string, args?: FixedArray<Any>): int {
        return this.invoke(functionName, args) as int
    }

    invokeDouble(functionName: string, args?: FixedArray<Any>): double {
        return this.invoke(functionName, args) as double
    }

    invokeLong(functionName: string, args?: FixedArray<Any>): long {
        return this.invoke(functionName, args) as long
    }

    /**
     * `bool` is an i32 at the ABI level (as it is for compiled ArkTS), so a
     * boolean result arrives as an Int — 0 or 1 — not as a boxed Boolean.
     */
    invokeBool(functionName: string, args?: FixedArray<Any>): boolean {
        return (this.invoke(functionName, args) as int) !== 0
    }

    invokeString(functionName: string, args?: FixedArray<Any>): string {
        return this.invoke(functionName, args) as string
    }
}

export class ExtensionGenerator {
    readonly host: ExtensionHost

    constructor(host: ExtensionHost) {
        this.host = host
    }

    /** Parse, check and lower to pandasm — everything except the assembler. */
    generate(source: string): ExtensionSource {
        return this.generateInput(source, ExtensionInput.Source)
    }

    /**
     * The same, from an AST built in memory — what a front end written in ArkTS
     * produces. `text` is the source the AST came from: it is what the record
     * name hashes and what the store persists, so a compiled artifact stays tied
     * to the text a person can read.
     */
    generateModule(ast: ModuleAst, text: string): ExtensionSource {
        const generated = new ProgramCompiler(ast, this.host, recordNameFor(ast.name, text)).compile()
        return new ExtensionSource(ast.name, generated.recordName, generated.text, generated.functionNames)
    }

    compileModule(ast: ModuleAst, text: string): ExtensionArtifact {
        return this.finish(text, ast)
    }

    buildModule(ast: ModuleAst, text: string): Extension {
        const artifact = this.compileModule(ast, text)
        const extension = this.load(artifact)
        artifact.close()
        return extension
    }

    /**
     * The same, from an AST document instead of source text. The AST *is* the
     * compiler's input; a front end only decides how it is spelled.
     */
    generateAst(astJson: string): ExtensionSource {
        return this.generateInput(astJson, ExtensionInput.AstJson)
    }

    private generateInput(text: string, input: ExtensionInput): ExtensionSource {
        const ast = readExtensionModule(text, input)
        const recordName = recordNameFor(ast.name, text)
        const generated = new ProgramCompiler(ast, this.host, recordName).compile()
        return new ExtensionSource(ast.name, recordName, generated.text, generated.functionNames)
    }

    /** Generate and assemble. The caller owns `artifact.bytes`. */
    compile(source: string): ExtensionArtifact {
        return this.compileInput(source, ExtensionInput.Source)
    }

    compileAst(astJson: string): ExtensionArtifact {
        return this.compileInput(astJson, ExtensionInput.AstJson)
    }

    private compileInput(text: string, input: ExtensionInput): ExtensionArtifact {
        return this.finish(text, readExtensionModule(text, input))
    }

    private finish(text: string, ast: ModuleAst): ExtensionArtifact {
        const generated = new ProgramCompiler(ast, this.host, recordNameFor(ast.name, text)).compile()
        let bytes: DirectBuffer
        try {
            bytes = assemble(generated.text)
        } catch (error) {
            // The assembled text goes into the message: it is the repair signal
            // when the assembler is the one that said no.
            throw new ExtensionError("assemble", `${error}\n--- generated program ---\n${generated.text}`)
        }
        if (bytes.length() <= 0) {
            bytes.close()
            throw new ExtensionError("assemble", "the assembler produced no output")
        }
        return new ExtensionArtifact(text, ast.name, generated, bytes, ast)
    }

    /** Link an artifact's bytes in memory. The linker outlives this call. */
    load(artifact: ExtensionArtifact): Extension {
        const linker = new InMemoryAbcLinker(undefined, [artifact.bytes.toByteArray()])
        const cls = linker.loadClass(artifact.recordName, true)
        return new Extension(artifact.moduleName, artifact.recordName, artifact.functionNames, cls, artifact.moduleAst)
    }

    /** compile + load, releasing the intermediate bytes. */
    build(source: string): Extension {
        return this.buildInput(source, ExtensionInput.Source)
    }

    buildAst(astJson: string): Extension {
        return this.buildInput(astJson, ExtensionInput.AstJson)
    }

    private buildInput(text: string, input: ExtensionInput): Extension {
        const artifact = this.compileInput(text, input)
        const extension = this.load(artifact)
        artifact.close()
        return extension
    }
}

/**
 * The durable half: `<name>.cap` is the spec (source text) and `<name>.abc` is
 * a cache of it. `load` needs no generator, no host and no assembler — only the
 * two files — which is how a capability comes back on the next launch.
 */
export class ExtensionStore {
    readonly directory: string

    constructor(directory: string) {
        this.directory = directory
    }

    sourcePath(moduleName: string): string {
        return `${this.directory}/${checkedModuleName(moduleName)}.cap`
    }

    bytecodePath(moduleName: string): string {
        return `${this.directory}/${checkedModuleName(moduleName)}.abc`
    }

    /**
     * The digest of the bytecode written beside the source.
     *
     * The `.abc` is linked into the running app and — unlike the source — never
     * passes through the compiler's gates, so the store's claim that it is "a
     * cache of the source" should be checkable rather than asserted. This makes
     * it checkable against *corruption*: a truncated write, a partial copy, a
     * `.abc` swapped in without its source.
     *
     * It is **not** a defence against an attacker who can write this directory.
     * Both files live side by side and are written by the same call, so whoever
     * can replace one can replace the other; nothing here is a signature. What
     * would actually narrow that is not trusting the directory at all —
     * recompiling from source on load, or storing the artifact where the
     * capability cannot reach it.
     */
    digestPath(moduleName: string): string {
        return `${this.directory}/${checkedModuleName(moduleName)}.abc.sum`
    }

    has(moduleName: string): boolean {
        return existsSync(this.sourcePath(moduleName)) && existsSync(this.bytecodePath(moduleName))
    }

    save(artifact: ExtensionArtifact): void {
        ensureDirSync(this.directory)
        const bytes = artifact.bytes.toByteArray()
        writeFileSync(this.sourcePath(artifact.moduleName), artifact.source)
        writeBinarySync(this.bytecodePath(artifact.moduleName), artifact.bytes)
        writeFileSync(this.digestPath(artifact.moduleName), fnv1aHex8OfBytes(bytes))
        this.catalogAdd(artifact.moduleName)
    }

    /**
     * Reload without compiling: the source text is read (and hashed) only to
     * recover the record name the bytecode was generated under.
     */
    load(moduleName: string): Extension {
        const text = readFileSync(this.sourcePath(moduleName))
        const identity = identifyExtensionText(text)
        const ast = readExtensionModule(text, detectInput(text))
        this.verifyBytecode(moduleName)
        const linker = new AbcLinker(undefined, [this.bytecodePath(moduleName)])
        const cls = linker.loadClass(identity.recordName, true)
        const functionNames: string[] = []
        for (const fn of ast.functions) functionNames.push(fn.name)
        return new Extension(ast.name, identity.recordName, functionNames, cls, ast)
    }

    /**
     * Refuse bytecode that is not the bytecode this store wrote. A `.abc` whose
     * digest does not match the one recorded beside its source is a different
     * program than the source describes — and it is linked rather than
     * compiled, so nothing else in the pipeline would have noticed.
     *
     * Fails closed: bytecode with no recorded digest is refused rather than
     * trusted, since the only writer of either file is `save` above. See
     * `digestPath` for what this does and does not defend against.
     */
    private verifyBytecode(moduleName: string): void {
        if (!existsSync(this.digestPath(moduleName))) {
            throw new ExtensionError("load", `'${moduleName}' has no recorded bytecode digest beside its source`)
        }
        const recorded = readFileSync(this.digestPath(moduleName)).trim()
        const bytes = readFileBinarySync(this.bytecodePath(moduleName))
        let actual = ""
        try {
            actual = fnv1aHex8OfBytes(bytes.toByteArray())
        } finally {
            bytes.close()
        }
        if (recorded !== actual) {
            throw new ExtensionError("load", `'${moduleName}'s bytecode does not match the digest recorded for its source`)
        }
    }

    /** The catalog is the store's index: what has been learned, in one file. */
    catalogPath(): string {
        return `${this.directory}/catalog.txt`
    }

    list(): string[] {
        if (!existsSync(this.catalogPath())) return []
        const names: string[] = []
        for (const line of readFileSync(this.catalogPath()).split("\n")) {
            const trimmed = line.trim()
            if (trimmed.length > 0) names.push(trimmed)
        }
        return names
    }

    private catalogAdd(moduleName: string): void {
        const names = this.list()
        for (const existing of names) {
            if (existing === moduleName) return
        }
        names.push(moduleName)
        let text = ""
        for (const name of names) text += name + "\n"
        writeFileSync(this.catalogPath(), text)
    }
}

// --- self-test: the accumulated proof that a generation still behaves ------

export class ExtensionTestCase {
    readonly functionName: string
    readonly args: FixedArray<Any>
    readonly expected: string
    readonly expectedType: ValueType

    constructor(functionName: string, args: FixedArray<Any>, expected: string, expectedType: ValueType = ValueType.I32) {
        this.functionName = functionName
        this.args = args
        this.expected = expected
        this.expectedType = expectedType
    }
}

export class TestOutcome {
    readonly functionName: string
    readonly passed: boolean
    readonly detail: string

    constructor(functionName: string, passed: boolean, detail: string) {
        this.functionName = functionName
        this.passed = passed
        this.detail = detail
    }
}

export class SelfTestReport {
    readonly outcomes: TestOutcome[]

    constructor(outcomes: TestOutcome[]) {
        this.outcomes = outcomes
    }

    passed(): int {
        let count = 0
        for (const outcome of this.outcomes) if (outcome.passed) count = count + 1
        return count
    }

    failed(): int {
        return this.outcomes.length - this.passed()
    }

    ok(): boolean {
        return this.failed() === 0
    }

    /**
     * Text, not a boolean, on purpose: this string is what goes back to whoever
     * wrote the source, so a failure has to read like a counterexample.
     */
    summary(): string {
        let text = `${this.passed()}/${this.outcomes.length} extension tests passed`
        for (const outcome of this.outcomes) {
            if (!outcome.passed) {
                text += `\n  FAIL ${outcome.functionName}: ${outcome.detail}`
            }
        }
        return text
    }
}

export function runExtensionTests(extension: Extension, cases: ExtensionTestCase[]): SelfTestReport {
    const outcomes: TestOutcome[] = []
    for (const testCase of cases) {
        try {
            const actual = extension.invoke(testCase.functionName, testCase.args)
            const mismatch = compareOutcome(actual, testCase)
            outcomes.push(new TestOutcome(testCase.functionName, mismatch === "", mismatch))
        } catch (error) {
            outcomes.push(new TestOutcome(testCase.functionName, false, `threw ${error}`))
        }
    }
    return new SelfTestReport(outcomes)
}

function compareOutcome(actual: Any, testCase: ExtensionTestCase): string {
    const asText = `${actual}`
    if (testCase.expectedType === ValueType.F64) {
        const expectedValue = Double.parseFloat(testCase.expected)
        const actualValue = Double.parseFloat(asText)
        const difference = expectedValue > actualValue ? expectedValue - actualValue : actualValue - expectedValue
        if (difference < 1.0e-9) return ""
        return `expected ${testCase.expected}, got ${asText}`
    }
    if (asText !== testCase.expected) {
        return `expected ${testCase.expected}, got ${asText}`
    }
    return ""
}

// --- naming ---------------------------------------------------------------

/** `<Module>_<hash8>`: unique per generation, stable for identical source. */
export function recordNameFor(moduleName: string, source: string): string {
    return `Cap_${capitalize(moduleName)}_${fnv1aHex8(source)}`
}

function capitalize(name: string): string {
    if (name.length === 0) return name
    return name.charAt(0).toUpperCase() + name.substring(1)
}

/**
 * 32-bit FNV-1a, kept inside `long` with an explicit mask: `int` arithmetic is
 * not guaranteed to wrap, and a hash that throws on long sources is worse than
 * no hash at all.
 */
export function fnv1aHex8(text: string): string {
    let hash: long = 2166136261
    for (let i = 0; i < text.length; i++) {
        const code: long = text.charCodeAt(i).toInt().toLong()
        hash = ((hash ^ code) * 16777619) & 0xFFFFFFFF
    }
    return hex8Of(hash)
}

/**
 * The same hash over raw bytes — what the store records beside an `.abc` so a
 * bytecode file can be checked against the one it wrote.
 */
export function fnv1aHex8OfBytes(bytes: ValueArray<byte>): string {
    let hash: long = 2166136261
    for (let i = 0; i < bytes.length; i++) {
        const code: long = (bytes[i].toInt() & 0xFF).toLong()
        hash = ((hash ^ code) * 16777619) & 0xFFFFFFFF
    }
    return hex8Of(hash)
}

function hex8Of(hash: long): string {
    const digits = "0123456789abcdef"
    let result = ""
    for (let nibble = 7; nibble >= 0; nibble--) {
        result += digits.charAt(((hash >> (nibble * 4)) & 0xF).toInt())
    }
    return result
}

/**
 * A module name becomes a file name, so it is checked at the boundary rather
 * than trusted: the names in a catalog and the names a caller passes are both
 * strings from outside this class, and a `../` in one of them would read — and
 * link — a file from anywhere on the filesystem.
 */
function checkedModuleName(moduleName: string): string {
    if (!isModuleName(moduleName)) {
        throw new ExtensionError("store", `'${moduleName}' is not a usable module name`)
    }
    return moduleName
}

/** Identifiers only — the shape the lexer and the assembler already agree on. */
function isModuleName(name: string): boolean {
    if (name.length === 0) return false
    for (let i = 0; i < name.length; i++) {
        const code = name.charCodeAt(i).toInt()
        const isLetter = (code >= 65 && code <= 90) || (code >= 97 && code <= 122)
        const isDigit = code >= 48 && code <= 57
        if (!isLetter && !isDigit && code !== 95) return false
        if (i === 0 && isDigit) return false
    }
    return true
}
