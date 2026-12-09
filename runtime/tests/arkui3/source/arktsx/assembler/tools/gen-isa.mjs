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

// Regenerate lib/isa.ets (the typed full-ISA surface) from the pinned pandasm
// ISA table. Reads the generated isa.h from the prebuilt assembler; emits
// Opcode name constants + a typed Builder with one method per real opcode.
// Run: node tools/gen-isa.mjs
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const here = path.dirname(fileURLToPath(import.meta.url))
const ISA_H = process.argv[2] ?? path.join(
    here, '..', '..', '..', 'third-party', 'assembler', 'prebuilt',
    'a034e743', 'Release-linux-x64', 'include', 'assembler-gen', 'isa.h')
const OUT = path.join(here, '..', 'lib', 'isa.ets')

const source = fs.readFileSync(ISA_H, 'utf8')
const macro = source.match(/#define PANDA_INSTRUCTION_LIST\(_\)\s*([\s\S]*?)\n\n/)[1]

// One entry per real (non-pseudo) opcode: _(CODE, "name", OPTYPE, width, flags, ...)
const entryPattern = /_\(([A-Z0-9_]+),\s*"([^"]+)",\s*([A-Z_0-9]+),\s*\d+,\s*\(([^)]*)\)/g
const opcodes = []
let match
while ((match = entryPattern.exec(macro)) !== null) {
    const [, , name, optype, flags] = match
    if (/\bPSEUDO\b/.test(flags)) continue // pseudo-ops (MOVX, LDAX, ...) are not bytecode
    // The pinned prebuilt may still expose instructions retired by the runtime.
    if (/^(any\.|ets\.(ldobj|stobj|call)\.name)/.test(name)) continue
    opcodes.push({ name, optype })
}

// Reserved ArkTS identifiers (exact match only).
const RESERVED = { return: 'ret', throw: 'throw_' }

function methodName(name) {
    // "call.virt.short" -> callVirtShort ; "mov.64" -> mov64 ; "lda.str" -> ldaStr
    const parts = name.split('.')
    let result = parts[0]
    for (let index = 1; index < parts.length; index++) {
        const part = parts[index]
        result += part.charAt(0).toUpperCase() + part.slice(1)
    }
    return RESERVED[result] ?? result
}

// operand tokens: V = register, IMM = immediate (int unless f-prefixed), ID / TYPE = id
function operands({ name, optype }) {
    const tokens = optype.replace(/^PREF_/, '').split('_')
    const isFloat = name.startsWith('f') && tokens.includes('IMM')
    const operandList = []
    let regIndex = 0
    let immIndex = 0
    for (const token of tokens) {
        if (token === 'V') {
            operandList.push({ kind: 'reg', arg: `r${regIndex++}` })
        } else if (token === 'IMM') {
            operandList.push({ kind: isFloat ? 'f64' : 'i64', arg: `imm${immIndex++}` })
        } else if (token === 'ID' || token === 'TYPE') {
            operandList.push({ kind: 'id', arg: 'id' })
        } else if (token === 'NONE') {
            /* no operand */
        } else {
            throw new Error(`unknown optype token "${token}" in ${optype}`)
        }
    }
    return operandList
}

const typeName = { reg: 'Register', i64: 'long', f64: 'double', id: 'String' }
const emitCall = { reg: 'addReg', i64: 'addImm', f64: 'addImmF64', id: 'addId' }

// A register operand is a typed Register; the underlying ProgramBuilder.addReg
// takes a raw i32, so unwrap it at the boundary.
function operandArg(operand) {
    return operand.kind === 'reg' ? `${operand.arg}.toInt()` : operand.arg
}

function typedMethod(opcode) {
    const operandList = operands(opcode)
    const params = operandList.map((operand) => `${operand.arg}: ${typeName[operand.kind]}`).join(', ')
    let body = `this.p.addIns("${opcode.name}")`
    for (const operand of operandList) body += `; this.p.${emitCall[operand.kind]}(${operandArg(operand)})`
    return `    ${methodName(opcode.name)}(${params}): void { ${body} }`
}

const constants = opcodes
    .map((opcode) => `    static readonly ${methodName(opcode.name)}: String = "${opcode.name}"`)
    .join('\n')
const methods = opcodes.map(typedMethod).join('\n')

const out = `/*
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

/**
 * AUTO-GENERATED from the pandasm ISA table (isa.h). DO NOT EDIT.
 * Regenerate with: node tools/gen-isa.mjs
 *
 * The full ArkTS instruction set for @arktsx/assembler. Opcode lists every
 * real (non-pseudo) pandasm opcode name; Builder is the typed counterpart of
 * the flat ProgramBuilder peer, with one method per opcode that appends the
 * correct operand sequence (registers / immediates / ids).
 */

import { ProgramBuilder } from "./generated"
import { Register } from "./register"
import { pointer } from "@koalaui/interop"

/**
 * Every real pandasm opcode name, as a String constant (${opcodes.length} total).
 */
export class Opcode {
${constants}
}

/**
 * Typed IR -> .abc builder. Wraps the flat ProgramBuilder peer and adds a
 * typed method per opcode; the generic addIns/addReg/addImm/addImmF64/addId
 * fallback stays for anything unusual. Use Builder.create().
 */
export class Builder {
    private p: ProgramBuilder

    private constructor(p: ProgramBuilder) {
        this.p = p
    }

    static create(): Builder {
        return new Builder(ProgramBuilder.create())
    }

    // --- records ---
    addRecord(name: String): void { this.p.addRecord(name) }
    addField(name: String, type: String, isStatic: boolean): void { this.p.addField(name, type, isStatic) }
    setBase(baseName: String): void { this.p.setBase(baseName) }
    addInterface(ifaceName: String): void { this.p.addInterface(ifaceName) }
    setFinal(): void { this.p.setFinal() }
    setExternal(): void { this.p.setExternal() }

    // --- functions ---
    beginFunction(returnType: String, name: String, isStatic: boolean): void { this.p.beginFunction(returnType, name, isStatic) }
    addParam(type: String): void { this.p.addParam(type) }
    setCtor(): void { this.p.setCtor() }
    setCctor(): void { this.p.setCctor() }
    setNative(): void { this.p.setNative() }
    setAbstract(): void { this.p.setAbstract() }
    setVarargs(): void { this.p.setVarargs() }

    // --- literal arrays ---
    addLiteralArray(name: String): void { this.p.addLiteralArray(name) }
    addLiteralInt(value: long): void { this.p.addLiteralInt(value) }
    addLiteralF64(value: double): void { this.p.addLiteralF64(value) }
    addLiteralString(value: String): void { this.p.addLiteralString(value) }

    // --- try/catch ---
    addCatch(exceptionRecord: String, tryBegin: String, tryEnd: String, catchBegin: String, catchEnd: String): void {
        this.p.addCatch(exceptionRecord, tryBegin, tryEnd, catchBegin, catchEnd)
    }

    // --- generic instruction fallback ---
    addIns(opcode: String): void { this.p.addIns(opcode) }
    addReg(reg: Register): void { this.p.addReg(reg.toInt()) }
    addImm(imm: long): void { this.p.addImm(imm) }
    addImmF64(imm: double): void { this.p.addImmF64(imm) }
    addId(id: String): void { this.p.addId(id) }
    setLabel(name: String): void { this.p.setLabel(name) }

    // --- emit ---
    emit(): int { return this.p.emit() }
    getOutput(output: pointer, capacity: int): int { return this.p.getOutput(output, capacity) }
    lastError(): String { return this.p.lastError() }

    // --- typed opcodes ---
${methods}
}
`

fs.writeFileSync(OUT, out)
console.log(`wrote ${OUT}: ${opcodes.length} opcodes, ${methods.split('\n').length} typed methods`)
