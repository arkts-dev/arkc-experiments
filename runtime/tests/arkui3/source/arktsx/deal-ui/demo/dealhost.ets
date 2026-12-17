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

// dealhost — compile a `.deal` file and load it, immediately.
//
//   CLI_ARGS="<file.deal> [--cases <file.json>] [--call <fn> [args…]] [--dump] [--out <file.abc>] [--module <name>] [--interpret]"
//
//   npm run dealhost -- examples/deal/cart.deal --cases examples/deal/cart.cases.json
//   npm run dealhost -- examples/deal/cart.deal --call total 2000 10
//
// There is no build step between the source and a running function: the file is
// parsed, lowered, assembled and linked in this process, and its functions are
// callable the moment this command returns. `--cases` holds them to stated
// behaviour; `--call` invokes one directly; `--dump` prints the program that was
// assembled; `--out` writes the `.abc` for whoever wants the artifact. None of
// those are needed to *run* the code, which is the point.
//
// This is the shape a device needs: an app cannot compile ArkTS, so something
// that can answers on its behalf. Today it answers on the command line — the same
// core is what a host daemon would serve over a socket.

import { Process, readFileSync, writeBinarySync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { Extension, ExtensionGenerator, ModuleAst } from "arktsx.capability"
import { parseDealModule } from "../lib/deal"
import { DealComment, DealCommentKind, DealFile, parseDealFile } from "../lib/deal-ast"
import { dealHost } from "../lib/compile"
import { parseDealCases, runDealCases } from "../lib/dealcheck"
import { Value, ValueKind } from "../lib/runtime"
import { DealInterpreter, DealModuleHost, DealRuntimeError, DealThrown } from "../lib/deal-interp"
import { corpusReader, stripClassificationHeaders } from "./corpus"

const USAGE = "dealhost: compile a .deal file and load it immediately\n"
    + "  CLI_ARGS=\"<file.deal> [--cases <file.json>] [--call <fn> [args…]] [--dump] [--out <file.abc>] [--module <name>] [--interpret]\"\n"
    + "  --comments prints the tree's comments and exits; --interpret runs the file\n"
    + "  with the interpreter instead of compiling it:\n"
    + "  the same syntax tree, no bytecode, and no assembler in the way.\n"
    + "  npm run dealhost -- examples/deal/cart.deal --cases examples/deal/cart.cases.json"

/** A command-line word as the value a `.deal` function takes. */
function coerce(word: string): long | double | boolean | string {
    if (word === "true") return true
    if (word === "false") return false
    let looksNumeric = word.length > 0
    let isFloat = false
    for (let i = 0; i < word.length; i++) {
        const c = word.substring(i, i + 1)
        if (c === "-" && i === 0) continue
        if (c === ".") {
            isFloat = true
            continue
        }
        if (c < "0" || c > "9") {
            looksNumeric = false
            break
        }
    }
    if (looksNumeric) {
        // One conversion for both: a whole word rounds to a 64-bit int.
        const value = Double.parseFloat(word)
        return isFloat ? value : value.toLong()
    }
    return word
}

/**
 * The file's comments, as the tree carries them: every one, with its position and
 * the text it was written with. Nothing in the language reads a comment, and this
 * is the point — a tool can, and it does not have to look at the source to do it.
 */
function showComments(source: string, sourcePath: string): void {
    let file: DealFile
    try {
        file = parseDealFile(source, "comments", sourcePath.endsWith(".d.deal"))
    } catch (error) {
        console.log(`dealhost: refused — ${error}`)
        Libc.exit(1)
        return
    }
    console.log(`dealhost: ${file.comments.length} comment(s), ${file.directives.length} directive(s)`)
    for (const comment of file.comments) {
        const kind = comment.kind === DealCommentKind.Line ? "line " : "block"
        const doc = comment.isDoc() ? " doc" : ""
        console.log(`  ${comment.line}:${comment.column}  ${kind}${doc}  ${comment.written()}`)
    }
    for (const fn of file.functions) {
        const leading = file.leadingComments(fn.line)
        if (leading.length > 0) {
            console.log(`  '${fn.name}' is documented by ${leading.length} comment(s) above line ${fn.line}`)
        }
    }
}

/**
 * Run the file the other way: the same tree, executed. No compiler, no assembler,
 * no linker — which is the point of having both, and the demonstration that the
 * phases really are phases. A fault here is a DEAL runtime error with the
 * language's own code, printed as a host would print it.
 */
function interpret(source: string, sourcePath: string, moduleName: string, argv: string[]): void {
    let interpreter: DealInterpreter
    try {
        // Constructing resolves the imports, so a module the host cannot supply
        // fails here rather than at whichever line first used the alias. Imports
        // are read from the filesystem relative to this file; the reader blanks
        // the corpus's classification headers, because this tool is used to run
        // the language's own cases.
        interpreter = new DealModuleHost(corpusReader()).interpreter(source, sourcePath, moduleName)
    } catch (error) {
        reportDealError(error, sourcePath)
        return
    }
    const functions = interpreter.names()
    if (functions.length === 0) {
        console.log("dealhost: the file declares no functions — nothing to run")
        Libc.exit(1)
        return
    }
    console.log(`dealhost: interpreting ${moduleName} — ${functions.length} function(s): ${functions.join(", ")}`)
    const entry = argumentOf(argv, "--call") ?? (interpreter.has("main") ? "main" : functions[0])
    const callIndex = argv.indexOf("--call")
    const words: string[] = []
    if (callIndex >= 0) {
        for (let i = callIndex + 2; i < argv.length; i++) {
            if (argv[i].substring(0, 2) === "--") break
            words.push(argv[i])
        }
    }
    const args: Value[] = []
    for (const word of words) args.push(argumentValue(word))
    try {
        const result = interpreter.call(entry, args)
        console.log(`dealhost: ${entry}(${words.join(", ")}) = ${show(result)}`)
    } catch (error) {
        reportDealError(error, sourcePath)
    }
}

/**
 * A fault, as a host reports it: the language's code on its own line, because that
 * is what a caller (or a test harness) matches on, then the message.
 */
function reportDealError(error: Throwable, sourcePath: string): void {
    if (error instanceof DealRuntimeError) {
        const runtime = error
        // The two lines the language's conformance harness reads, so an
        // interpreted run is comparable with the expectations beside a case.
        console.log(`DEAL_ERROR_CODE: ${runtime.errorCode}`)
        console.log(`DEAL_ERROR_SNAPSHOT: ${snapshotOf(runtime.errorCode, runtime.text, sourcePath, runtime.line, runtime.column)}`)
        console.log(`dealhost: ${error}`)
    } else if (error instanceof DealThrown) {
        const thrown = error
        console.log(`DEAL_ERROR_CODE: ${thrown.thrownCode()}`)
        console.log(`DEAL_ERROR_SNAPSHOT: ${snapshotOf(thrown.thrownCode(), thrown.thrownMessage(), sourcePath, 0, 0)}`)
        console.log(`dealhost: uncaught throw: ${thrown.thrownMessage()}`)
    } else {
        console.log(`dealhost: ${error}`)
    }
    Libc.exit(1)
}

/** The same words a compiled call takes, as the interpreter's values. */
function argumentValue(word: string): Value {
    if (word === "true") return Value.ofBool(true)
    if (word === "false") return Value.ofBool(false)
    let looksNumeric = word.length > 0
    let isFloat = false
    for (let i = 0; i < word.length; i++) {
        const c = word.substring(i, i + 1)
        if (c === "-" && i === 0) continue
        if (c === ".") {
            isFloat = true
            continue
        }
        if (c < "0" || c > "9") {
            looksNumeric = false
            break
        }
    }
    if (!looksNumeric) return Value.ofString(word)
    const numeric = Double.parseFloat(word)
    return isFloat ? Value.ofDouble(numeric) : Value.ofInt(numeric.toLong())
}

/** The one-line error record the conformance harness matches on. */
function snapshotOf(code: string, message: string, sourcePath: string, line: int, column: int): string {
    return `{\"code\":\"${code}\",\"message\":\"${message}\",\"sourceFile\":\"${sourcePath}\",\"line\":${line},\"column\":${column}}`
}

/** How a value reads on the way out. */
function show(value: Value): string {
    const kind = value.kind
    if (kind === ValueKind.Null) return "null"
    if (kind === ValueKind.Bool) return value.boolValue ? "true" : "false"
    if (kind === ValueKind.IntValue) return `${value.longValue}`
    if (kind === ValueKind.DoubleValue) return `${value.doubleValue}`
    if (kind === ValueKind.StringValue) return `"${value.stringValue}"`
    if (kind === ValueKind.ArrayValue) return `an array of ${value.elements.length}`
    if (value.className.length > 0) return `a ${value.className}`
    return "a table"
}

/** The arguments, from `CLI_ARGS`: the repo's convention for a program's words. */
function commandLine(): string[] {
    const raw = Process.current().getEnv("CLI_ARGS")
    const words: string[] = []
    for (const word of raw.split(" ")) {
        if (word.length > 0) words.push(word)
    }
    return words
}

function argumentOf(argv: string[], flag: string): string | undefined {
    const at = argv.indexOf(flag)
    return at >= 0 && at + 1 < argv.length ? argv[at + 1] : undefined
}

export function main(): void {
    const argv = commandLine()
    if (argv.length === 0) {
        console.log(USAGE)
        return
    }
    const sourcePath = argv[0]
    const moduleName = argumentOf(argv, "--module") ?? "deal"
    // Read the way the language's own harness reads: the classification headers
    // (`// @spec:`, `// @expected:`) are metadata for a test runner, and the front
    // end is right to refuse them as unrecognized directives — so they are blanked
    // here, at the one place this tool takes a file in. Blanked, not deleted, so
    // every position the file reports is still its own line.
    const source = stripClassificationHeaders(readFileSync(sourcePath))
    console.log(`dealhost: ${sourcePath} (${source.length} characters)`)

    // Parse, lower, assemble, link — all of it here, before the next line runs.
    // Everything the source can be wrong about — the language, the types, the
    // assembler — comes back as one refusal. A tool that crashes on a bad file is
    // a tool nobody points at a file.
    if (argv.indexOf("--comments") >= 0) {
        showComments(source, sourcePath)
        return
    }

    if (argv.indexOf("--interpret") >= 0) {
        interpret(source, sourcePath, moduleName, argv)
        return
    }

    let moduleAst: ModuleAst
    let extension: Extension
    const generator = new ExtensionGenerator(dealHost())
    try {
        // A `.d.deal` declares rather than defines: the bodies are elsewhere, and
        // the front end only needs to know so the file reads as a declaration.
        moduleAst = parseDealModule(source, moduleName, sourcePath.endsWith(".d.deal"))
        extension = generator.buildModule(moduleAst, source)
    } catch (error) {
        console.log(`dealhost: refused — ${error}`)
        Libc.exit(1)
        return
    }
    console.log(`dealhost: loaded ${moduleAst.name} — ${extension.functionNames.length} function(s): ${extension.functionNames.join(", ")}`)

    const callIndex = argv.indexOf("--call")
    const casesPath = argumentOf(argv, "--cases")
    const outPath = argumentOf(argv, "--out")

    if (argv.indexOf("--dump") >= 0) {
        console.log("--- generated program ---")
        console.log(generator.generateModule(moduleAst, source).programText)
    }

    if (outPath !== undefined) {
        const artifact = generator.compileModule(moduleAst, source)
        writeBinarySync(outPath, artifact.bytes)
        console.log(`dealhost: wrote ${outPath} (${artifact.bytes.length()} bytes)`)
        artifact.close()
    }

    if (callIndex >= 0) {
        const fn = argv[callIndex + 1]
        const words: string[] = []
        for (let i = callIndex + 2; i < argv.length; i++) {
            if (argv[i].substring(0, 2) === "--") break
            words.push(argv[i])
        }
        // The VM marshals arguments as a boxed `Any` list; this is the compiled
        // path's one place for it. `--interpret` above needs no such thing.
        const args = new FixedArray<Any>(words.length)
        for (let i = 0; i < words.length; i++) args[i] = coerce(words[i])
        console.log(`dealhost: ${fn}(${words.join(", ")}) = ${extension.invoke(fn, args)}`)
    }

    if (casesPath !== undefined) {
        const report = runDealCases(source, parseDealCases(readFileSync(casesPath)), moduleName)
        console.log("--- cases ---")
        console.log(report.summary())
        if (!report.ok()) {
            Libc.exit(1)
        }
        return
    }

    // @SuppressWarnings("constant-condition")
    if (callIndex < 0 && casesPath === undefined) {
        console.log("dealhost: loaded and ready — pass --call or --cases to run something")
    }
}
