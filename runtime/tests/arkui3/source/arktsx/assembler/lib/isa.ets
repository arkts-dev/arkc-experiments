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
 * Every real pandasm opcode name, as a String constant (308 total).
 */
export class Opcode {
    static readonly nop: String = "nop"
    static readonly mov: String = "mov"
    static readonly mov64: String = "mov.64"
    static readonly movObj: String = "mov.obj"
    static readonly movi: String = "movi"
    static readonly movi64: String = "movi.64"
    static readonly fmovi64: String = "fmovi.64"
    static readonly movNull: String = "mov.null"
    static readonly lda: String = "lda"
    static readonly lda64: String = "lda.64"
    static readonly ldaObj: String = "lda.obj"
    static readonly ldai: String = "ldai"
    static readonly ldai64: String = "ldai.64"
    static readonly fldai64: String = "fldai.64"
    static readonly ldaStr: String = "lda.str"
    static readonly ldaConst: String = "lda.const"
    static readonly ldaType: String = "lda.type"
    static readonly ldaNull: String = "lda.null"
    static readonly sta: String = "sta"
    static readonly sta64: String = "sta.64"
    static readonly staObj: String = "sta.obj"
    static readonly cmp64: String = "cmp.64"
    static readonly fcmpl64: String = "fcmpl.64"
    static readonly fcmpg64: String = "fcmpg.64"
    static readonly jmp: String = "jmp"
    static readonly jeqObj: String = "jeq.obj"
    static readonly jneObj: String = "jne.obj"
    static readonly jeqzObj: String = "jeqz.obj"
    static readonly jnezObj: String = "jnez.obj"
    static readonly jeqz: String = "jeqz"
    static readonly jnez: String = "jnez"
    static readonly jltz: String = "jltz"
    static readonly jgtz: String = "jgtz"
    static readonly jlez: String = "jlez"
    static readonly jgez: String = "jgez"
    static readonly jeq: String = "jeq"
    static readonly jne: String = "jne"
    static readonly jlt: String = "jlt"
    static readonly jgt: String = "jgt"
    static readonly jle: String = "jle"
    static readonly jge: String = "jge"
    static readonly fneg64: String = "fneg.64"
    static readonly neg: String = "neg"
    static readonly neg64: String = "neg.64"
    static readonly add2: String = "add2"
    static readonly add264: String = "add2.64"
    static readonly sub2: String = "sub2"
    static readonly sub264: String = "sub2.64"
    static readonly mul2: String = "mul2"
    static readonly mul264: String = "mul2.64"
    static readonly fadd264: String = "fadd2.64"
    static readonly fsub264: String = "fsub2.64"
    static readonly fmul264: String = "fmul2.64"
    static readonly fdiv264: String = "fdiv2.64"
    static readonly fmod264: String = "fmod2.64"
    static readonly div2: String = "div2"
    static readonly div264: String = "div2.64"
    static readonly mod2: String = "mod2"
    static readonly mod264: String = "mod2.64"
    static readonly addi: String = "addi"
    static readonly subi: String = "subi"
    static readonly muli: String = "muli"
    static readonly andi: String = "andi"
    static readonly ori: String = "ori"
    static readonly shli: String = "shli"
    static readonly shri: String = "shri"
    static readonly ashri: String = "ashri"
    static readonly divi: String = "divi"
    static readonly modi: String = "modi"
    static readonly add: String = "add"
    static readonly sub: String = "sub"
    static readonly mul: String = "mul"
    static readonly div: String = "div"
    static readonly mod: String = "mod"
    static readonly inci: String = "inci"
    static readonly ldarr8: String = "ldarr.8"
    static readonly ldarru8: String = "ldarru.8"
    static readonly ldarr16: String = "ldarr.16"
    static readonly ldarru16: String = "ldarru.16"
    static readonly ldarr: String = "ldarr"
    static readonly ldarr64: String = "ldarr.64"
    static readonly fldarr32: String = "fldarr.32"
    static readonly fldarr64: String = "fldarr.64"
    static readonly ldarrObj: String = "ldarr.obj"
    static readonly starr8: String = "starr.8"
    static readonly starr16: String = "starr.16"
    static readonly starr: String = "starr"
    static readonly starr64: String = "starr.64"
    static readonly fstarr32: String = "fstarr.32"
    static readonly fstarr64: String = "fstarr.64"
    static readonly starrObj: String = "starr.obj"
    static readonly lenarr: String = "lenarr"
    static readonly newarr: String = "newarr"
    static readonly newobj: String = "newobj"
    static readonly initobjShort: String = "initobj.short"
    static readonly initobj: String = "initobj"
    static readonly initobjRange: String = "initobj.range"
    static readonly ldobj: String = "ldobj"
    static readonly ldobj64: String = "ldobj.64"
    static readonly ldobjObj: String = "ldobj.obj"
    static readonly stobj: String = "stobj"
    static readonly stobj64: String = "stobj.64"
    static readonly stobjObj: String = "stobj.obj"
    static readonly ldobjV: String = "ldobj.v"
    static readonly ldobjV64: String = "ldobj.v.64"
    static readonly ldobjVObj: String = "ldobj.v.obj"
    static readonly stobjV: String = "stobj.v"
    static readonly stobjV64: String = "stobj.v.64"
    static readonly stobjVObj: String = "stobj.v.obj"
    static readonly ldstatic: String = "ldstatic"
    static readonly ldstatic64: String = "ldstatic.64"
    static readonly ldstaticObj: String = "ldstatic.obj"
    static readonly ststatic: String = "ststatic"
    static readonly ststatic64: String = "ststatic.64"
    static readonly ststaticObj: String = "ststatic.obj"
    static readonly ret: String = "return"
    static readonly return64: String = "return.64"
    static readonly returnObj: String = "return.obj"
    static readonly returnVoid: String = "return.void"
    static readonly throw_: String = "throw"
    static readonly checkcast: String = "checkcast"
    static readonly isinstance: String = "isinstance"
    static readonly callShort: String = "call.short"
    static readonly call: String = "call"
    static readonly callRange: String = "call.range"
    static readonly callAccShort: String = "call.acc.short"
    static readonly callAcc: String = "call.acc"
    static readonly callVirtShort: String = "call.virt.short"
    static readonly callVirt: String = "call.virt"
    static readonly callVirtRange: String = "call.virt.range"
    static readonly callVirtAccShort: String = "call.virt.acc.short"
    static readonly callVirtAcc: String = "call.virt.acc"
    static readonly movDyn: String = "mov.dyn"
    static readonly ldaDyn: String = "lda.dyn"
    static readonly staDyn: String = "sta.dyn"
    static readonly ldaiDyn: String = "ldai.dyn"
    static readonly fldaiDyn: String = "fldai.dyn"
    static readonly add2v: String = "add2v"
    static readonly add2v64: String = "add2v.64"
    static readonly sub2v: String = "sub2v"
    static readonly sub2v64: String = "sub2v.64"
    static readonly checkcastNonnull: String = "checkcast.nonnull"
    static readonly mul2v: String = "mul2v"
    static readonly mul2v64: String = "mul2v.64"
    static readonly fadd2v64: String = "fadd2v.64"
    static readonly fsub2v64: String = "fsub2v.64"
    static readonly fmul2v64: String = "fmul2v.64"
    static readonly fdiv2v64: String = "fdiv2v.64"
    static readonly fmod2v64: String = "fmod2v.64"
    static readonly div2v: String = "div2v"
    static readonly div2v64: String = "div2v.64"
    static readonly mod2v: String = "mod2v"
    static readonly mod2v64: String = "mod2v.64"
    static readonly addiv: String = "addiv"
    static readonly subiv: String = "subiv"
    static readonly muliv: String = "muliv"
    static readonly andiv: String = "andiv"
    static readonly oriv: String = "oriv"
    static readonly shliv: String = "shliv"
    static readonly shriv: String = "shriv"
    static readonly ashriv: String = "ashriv"
    static readonly diviv: String = "diviv"
    static readonly modiv: String = "modiv"
    static readonly addv: String = "addv"
    static readonly subv: String = "subv"
    static readonly mulv: String = "mulv"
    static readonly divv: String = "divv"
    static readonly modv: String = "modv"
    static readonly anyLdbyname: String = "any.ldbyname"
    static readonly fmovi: String = "fmovi"
    static readonly i32tof64: String = "i32tof64"
    static readonly ucmp: String = "ucmp"
    static readonly not: String = "not"
    static readonly etsLdobjName: String = "ets.ldobj.name"
    static readonly anyLdbynameV: String = "any.ldbyname.v"
    static readonly fldai: String = "fldai"
    static readonly u32tof64: String = "u32tof64"
    static readonly ucmp64: String = "ucmp.64"
    static readonly not64: String = "not.64"
    static readonly etsLdobjName64: String = "ets.ldobj.name.64"
    static readonly anyStbyname: String = "any.stbyname"
    static readonly fcmpl: String = "fcmpl"
    static readonly i64tof64: String = "i64tof64"
    static readonly divu2: String = "divu2"
    static readonly and2: String = "and2"
    static readonly etsLdobjNameObj: String = "ets.ldobj.name.obj"
    static readonly anyStbynameV: String = "any.stbyname.v"
    static readonly fcmpg: String = "fcmpg"
    static readonly u64tof64: String = "u64tof64"
    static readonly divu264: String = "divu2.64"
    static readonly and264: String = "and2.64"
    static readonly etsStobjName: String = "ets.stobj.name"
    static readonly anyLdbyidx: String = "any.ldbyidx"
    static readonly fneg: String = "fneg"
    static readonly f64toi32: String = "f64toi32"
    static readonly modu2: String = "modu2"
    static readonly or2: String = "or2"
    static readonly etsStobjName64: String = "ets.stobj.name.64"
    static readonly anyStbyidx: String = "any.stbyidx"
    static readonly fadd2: String = "fadd2"
    static readonly f64toi64: String = "f64toi64"
    static readonly modu264: String = "modu2.64"
    static readonly or264: String = "or2.64"
    static readonly etsStobjNameObj: String = "ets.stobj.name.obj"
    static readonly anyLdbyval: String = "any.ldbyval"
    static readonly fsub2: String = "fsub2"
    static readonly f64tou32: String = "f64tou32"
    static readonly divu2v: String = "divu2v"
    static readonly xor2: String = "xor2"
    static readonly etsCallNameShort: String = "ets.call.name.short"
    static readonly anyStbyval: String = "any.stbyval"
    static readonly fmul2: String = "fmul2"
    static readonly f64tou64: String = "f64tou64"
    static readonly divu2v64: String = "divu2v.64"
    static readonly xor264: String = "xor2.64"
    static readonly etsCallName: String = "ets.call.name"
    static readonly anyCall0: String = "any.call.0"
    static readonly fdiv2: String = "fdiv2"
    static readonly i32tou1: String = "i32tou1"
    static readonly modu2v: String = "modu2v"
    static readonly shl2: String = "shl2"
    static readonly etsCallNameRange: String = "ets.call.name.range"
    static readonly anyCallRange: String = "any.call.range"
    static readonly fmod2: String = "fmod2"
    static readonly i64tou1: String = "i64tou1"
    static readonly modu2v64: String = "modu2v.64"
    static readonly shl264: String = "shl2.64"
    static readonly etsLdnullvalue: String = "ets.ldnullvalue"
    static readonly anyCallShort: String = "any.call.short"
    static readonly i32tof32: String = "i32tof32"
    static readonly u32tou1: String = "u32tou1"
    static readonly shr2: String = "shr2"
    static readonly etsMovnullvalue: String = "ets.movnullvalue"
    static readonly anyCallThis0: String = "any.call.this.0"
    static readonly u32tof32: String = "u32tof32"
    static readonly u64tou1: String = "u64tou1"
    static readonly shr264: String = "shr2.64"
    static readonly etsIsnullvalue: String = "ets.isnullvalue"
    static readonly anyCallThisRange: String = "any.call.this.range"
    static readonly i64tof32: String = "i64tof32"
    static readonly i32toi64: String = "i32toi64"
    static readonly ashr2: String = "ashr2"
    static readonly etsEquals: String = "ets.equals"
    static readonly anyCallThisShort: String = "any.call.this.short"
    static readonly u64tof32: String = "u64tof32"
    static readonly i32toi16: String = "i32toi16"
    static readonly ashr264: String = "ashr2.64"
    static readonly etsStrictequals: String = "ets.strictequals"
    static readonly anyCallNew0: String = "any.call.new.0"
    static readonly f32tof64: String = "f32tof64"
    static readonly i32tou16: String = "i32tou16"
    static readonly xori: String = "xori"
    static readonly etsTypeof: String = "ets.typeof"
    static readonly anyCallNewRange: String = "any.call.new.range"
    static readonly f32toi32: String = "f32toi32"
    static readonly i32toi8: String = "i32toi8"
    static readonly and: String = "and"
    static readonly etsIstrue: String = "ets.istrue"
    static readonly anyCallNewShort: String = "any.call.new.short"
    static readonly f32toi64: String = "f32toi64"
    static readonly i32tou8: String = "i32tou8"
    static readonly or: String = "or"
    static readonly etsNullcheck: String = "ets.nullcheck"
    static readonly anyIsinstance: String = "any.isinstance"
    static readonly f32tou32: String = "f32tou32"
    static readonly i64toi32: String = "i64toi32"
    static readonly xor: String = "xor"
    static readonly etsAsyncAwait: String = "ets.async.await"
    static readonly f32tou64: String = "f32tou64"
    static readonly u32toi64: String = "u32toi64"
    static readonly shl: String = "shl"
    static readonly etsAsyncDispatch: String = "ets.async.dispatch"
    static readonly f64tof32: String = "f64tof32"
    static readonly u32toi16: String = "u32toi16"
    static readonly shr: String = "shr"
    static readonly etsAsyncUnpack: String = "ets.async.unpack"
    static readonly fadd2v: String = "fadd2v"
    static readonly u32tou16: String = "u32tou16"
    static readonly ashr: String = "ashr"
    static readonly etsAsyncResolve: String = "ets.async.resolve"
    static readonly fsub2v: String = "fsub2v"
    static readonly u32toi8: String = "u32toi8"
    static readonly and2v: String = "and2v"
    static readonly etsAsyncReject: String = "ets.async.reject"
    static readonly fmul2v: String = "fmul2v"
    static readonly u32tou8: String = "u32tou8"
    static readonly and2v64: String = "and2v.64"
    static readonly fdiv2v: String = "fdiv2v"
    static readonly u64toi32: String = "u64toi32"
    static readonly or2v: String = "or2v"
    static readonly fmod2v: String = "fmod2v"
    static readonly u64tou32: String = "u64tou32"
    static readonly or2v64: String = "or2v.64"
    static readonly xor2v: String = "xor2v"
    static readonly xor2v64: String = "xor2v.64"
    static readonly shl2v: String = "shl2v"
    static readonly shl2v64: String = "shl2v.64"
    static readonly shr2v: String = "shr2v"
    static readonly shr2v64: String = "shr2v.64"
    static readonly ashr2v: String = "ashr2v"
    static readonly ashr2v64: String = "ashr2v.64"
    static readonly xoriv: String = "xoriv"
    static readonly andv: String = "andv"
    static readonly orv: String = "orv"
    static readonly xorv: String = "xorv"
    static readonly shlv: String = "shlv"
    static readonly shrv: String = "shrv"
    static readonly ashrv: String = "ashrv"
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
    nop(): void { this.p.addIns("nop") }
    mov(r0: Register, r1: Register): void { this.p.addIns("mov"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mov64(r0: Register, r1: Register): void { this.p.addIns("mov.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    movObj(r0: Register, r1: Register): void { this.p.addIns("mov.obj"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    movi(r0: Register, imm0: long): void { this.p.addIns("movi"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    movi64(r0: Register, imm0: long): void { this.p.addIns("movi.64"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    fmovi64(r0: Register, imm0: double): void { this.p.addIns("fmovi.64"); this.p.addReg(r0.toInt()); this.p.addImmF64(imm0) }
    movNull(r0: Register): void { this.p.addIns("mov.null"); this.p.addReg(r0.toInt()) }
    lda(r0: Register): void { this.p.addIns("lda"); this.p.addReg(r0.toInt()) }
    lda64(r0: Register): void { this.p.addIns("lda.64"); this.p.addReg(r0.toInt()) }
    ldaObj(r0: Register): void { this.p.addIns("lda.obj"); this.p.addReg(r0.toInt()) }
    ldai(imm0: long): void { this.p.addIns("ldai"); this.p.addImm(imm0) }
    ldai64(imm0: long): void { this.p.addIns("ldai.64"); this.p.addImm(imm0) }
    fldai64(imm0: double): void { this.p.addIns("fldai.64"); this.p.addImmF64(imm0) }
    ldaStr(id: String): void { this.p.addIns("lda.str"); this.p.addId(id) }
    ldaConst(r0: Register, id: String): void { this.p.addIns("lda.const"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    ldaType(id: String): void { this.p.addIns("lda.type"); this.p.addId(id) }
    ldaNull(): void { this.p.addIns("lda.null") }
    sta(r0: Register): void { this.p.addIns("sta"); this.p.addReg(r0.toInt()) }
    sta64(r0: Register): void { this.p.addIns("sta.64"); this.p.addReg(r0.toInt()) }
    staObj(r0: Register): void { this.p.addIns("sta.obj"); this.p.addReg(r0.toInt()) }
    cmp64(r0: Register): void { this.p.addIns("cmp.64"); this.p.addReg(r0.toInt()) }
    fcmpl64(r0: Register): void { this.p.addIns("fcmpl.64"); this.p.addReg(r0.toInt()) }
    fcmpg64(r0: Register): void { this.p.addIns("fcmpg.64"); this.p.addReg(r0.toInt()) }
    jmp(id: String): void { this.p.addIns("jmp"); this.p.addId(id) }
    jeqObj(r0: Register, id: String): void { this.p.addIns("jeq.obj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jneObj(r0: Register, id: String): void { this.p.addIns("jne.obj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jeqzObj(id: String): void { this.p.addIns("jeqz.obj"); this.p.addId(id) }
    jnezObj(id: String): void { this.p.addIns("jnez.obj"); this.p.addId(id) }
    jeqz(id: String): void { this.p.addIns("jeqz"); this.p.addId(id) }
    jnez(id: String): void { this.p.addIns("jnez"); this.p.addId(id) }
    jltz(id: String): void { this.p.addIns("jltz"); this.p.addId(id) }
    jgtz(id: String): void { this.p.addIns("jgtz"); this.p.addId(id) }
    jlez(id: String): void { this.p.addIns("jlez"); this.p.addId(id) }
    jgez(id: String): void { this.p.addIns("jgez"); this.p.addId(id) }
    jeq(r0: Register, id: String): void { this.p.addIns("jeq"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jne(r0: Register, id: String): void { this.p.addIns("jne"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jlt(r0: Register, id: String): void { this.p.addIns("jlt"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jgt(r0: Register, id: String): void { this.p.addIns("jgt"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jle(r0: Register, id: String): void { this.p.addIns("jle"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    jge(r0: Register, id: String): void { this.p.addIns("jge"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    fneg64(): void { this.p.addIns("fneg.64") }
    neg(): void { this.p.addIns("neg") }
    neg64(): void { this.p.addIns("neg.64") }
    add2(r0: Register): void { this.p.addIns("add2"); this.p.addReg(r0.toInt()) }
    add264(r0: Register): void { this.p.addIns("add2.64"); this.p.addReg(r0.toInt()) }
    sub2(r0: Register): void { this.p.addIns("sub2"); this.p.addReg(r0.toInt()) }
    sub264(r0: Register): void { this.p.addIns("sub2.64"); this.p.addReg(r0.toInt()) }
    mul2(r0: Register): void { this.p.addIns("mul2"); this.p.addReg(r0.toInt()) }
    mul264(r0: Register): void { this.p.addIns("mul2.64"); this.p.addReg(r0.toInt()) }
    fadd264(r0: Register): void { this.p.addIns("fadd2.64"); this.p.addReg(r0.toInt()) }
    fsub264(r0: Register): void { this.p.addIns("fsub2.64"); this.p.addReg(r0.toInt()) }
    fmul264(r0: Register): void { this.p.addIns("fmul2.64"); this.p.addReg(r0.toInt()) }
    fdiv264(r0: Register): void { this.p.addIns("fdiv2.64"); this.p.addReg(r0.toInt()) }
    fmod264(r0: Register): void { this.p.addIns("fmod2.64"); this.p.addReg(r0.toInt()) }
    div2(r0: Register): void { this.p.addIns("div2"); this.p.addReg(r0.toInt()) }
    div264(r0: Register): void { this.p.addIns("div2.64"); this.p.addReg(r0.toInt()) }
    mod2(r0: Register): void { this.p.addIns("mod2"); this.p.addReg(r0.toInt()) }
    mod264(r0: Register): void { this.p.addIns("mod2.64"); this.p.addReg(r0.toInt()) }
    addi(imm0: long): void { this.p.addIns("addi"); this.p.addImm(imm0) }
    subi(imm0: long): void { this.p.addIns("subi"); this.p.addImm(imm0) }
    muli(imm0: long): void { this.p.addIns("muli"); this.p.addImm(imm0) }
    andi(imm0: long): void { this.p.addIns("andi"); this.p.addImm(imm0) }
    ori(imm0: long): void { this.p.addIns("ori"); this.p.addImm(imm0) }
    shli(imm0: long): void { this.p.addIns("shli"); this.p.addImm(imm0) }
    shri(imm0: long): void { this.p.addIns("shri"); this.p.addImm(imm0) }
    ashri(imm0: long): void { this.p.addIns("ashri"); this.p.addImm(imm0) }
    divi(imm0: long): void { this.p.addIns("divi"); this.p.addImm(imm0) }
    modi(imm0: long): void { this.p.addIns("modi"); this.p.addImm(imm0) }
    add(r0: Register, r1: Register): void { this.p.addIns("add"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    sub(r0: Register, r1: Register): void { this.p.addIns("sub"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mul(r0: Register, r1: Register): void { this.p.addIns("mul"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    div(r0: Register, r1: Register): void { this.p.addIns("div"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mod(r0: Register, r1: Register): void { this.p.addIns("mod"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    inci(r0: Register, imm0: long): void { this.p.addIns("inci"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    ldarr8(r0: Register): void { this.p.addIns("ldarr.8"); this.p.addReg(r0.toInt()) }
    ldarru8(r0: Register): void { this.p.addIns("ldarru.8"); this.p.addReg(r0.toInt()) }
    ldarr16(r0: Register): void { this.p.addIns("ldarr.16"); this.p.addReg(r0.toInt()) }
    ldarru16(r0: Register): void { this.p.addIns("ldarru.16"); this.p.addReg(r0.toInt()) }
    ldarr(r0: Register): void { this.p.addIns("ldarr"); this.p.addReg(r0.toInt()) }
    ldarr64(r0: Register): void { this.p.addIns("ldarr.64"); this.p.addReg(r0.toInt()) }
    fldarr32(r0: Register): void { this.p.addIns("fldarr.32"); this.p.addReg(r0.toInt()) }
    fldarr64(r0: Register): void { this.p.addIns("fldarr.64"); this.p.addReg(r0.toInt()) }
    ldarrObj(r0: Register): void { this.p.addIns("ldarr.obj"); this.p.addReg(r0.toInt()) }
    starr8(r0: Register, r1: Register): void { this.p.addIns("starr.8"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    starr16(r0: Register, r1: Register): void { this.p.addIns("starr.16"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    starr(r0: Register, r1: Register): void { this.p.addIns("starr"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    starr64(r0: Register, r1: Register): void { this.p.addIns("starr.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fstarr32(r0: Register, r1: Register): void { this.p.addIns("fstarr.32"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fstarr64(r0: Register, r1: Register): void { this.p.addIns("fstarr.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    starrObj(r0: Register, r1: Register): void { this.p.addIns("starr.obj"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    lenarr(r0: Register): void { this.p.addIns("lenarr"); this.p.addReg(r0.toInt()) }
    newarr(r0: Register, r1: Register, id: String): void { this.p.addIns("newarr"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    newobj(r0: Register, id: String): void { this.p.addIns("newobj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    initobjShort(r0: Register, r1: Register, id: String): void { this.p.addIns("initobj.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    initobj(r0: Register, r1: Register, r2: Register, r3: Register, id: String): void { this.p.addIns("initobj"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addReg(r2.toInt()); this.p.addReg(r3.toInt()); this.p.addId(id) }
    initobjRange(r0: Register, id: String): void { this.p.addIns("initobj.range"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    ldobj(r0: Register, id: String): void { this.p.addIns("ldobj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    ldobj64(r0: Register, id: String): void { this.p.addIns("ldobj.64"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    ldobjObj(r0: Register, id: String): void { this.p.addIns("ldobj.obj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    stobj(r0: Register, id: String): void { this.p.addIns("stobj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    stobj64(r0: Register, id: String): void { this.p.addIns("stobj.64"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    stobjObj(r0: Register, id: String): void { this.p.addIns("stobj.obj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    ldobjV(r0: Register, r1: Register, id: String): void { this.p.addIns("ldobj.v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    ldobjV64(r0: Register, r1: Register, id: String): void { this.p.addIns("ldobj.v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    ldobjVObj(r0: Register, r1: Register, id: String): void { this.p.addIns("ldobj.v.obj"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    stobjV(r0: Register, r1: Register, id: String): void { this.p.addIns("stobj.v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    stobjV64(r0: Register, r1: Register, id: String): void { this.p.addIns("stobj.v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    stobjVObj(r0: Register, r1: Register, id: String): void { this.p.addIns("stobj.v.obj"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    ldstatic(id: String): void { this.p.addIns("ldstatic"); this.p.addId(id) }
    ldstatic64(id: String): void { this.p.addIns("ldstatic.64"); this.p.addId(id) }
    ldstaticObj(id: String): void { this.p.addIns("ldstatic.obj"); this.p.addId(id) }
    ststatic(id: String): void { this.p.addIns("ststatic"); this.p.addId(id) }
    ststatic64(id: String): void { this.p.addIns("ststatic.64"); this.p.addId(id) }
    ststaticObj(id: String): void { this.p.addIns("ststatic.obj"); this.p.addId(id) }
    ret(): void { this.p.addIns("return") }
    return64(): void { this.p.addIns("return.64") }
    returnObj(): void { this.p.addIns("return.obj") }
    returnVoid(): void { this.p.addIns("return.void") }
    throw_(r0: Register): void { this.p.addIns("throw"); this.p.addReg(r0.toInt()) }
    checkcast(id: String): void { this.p.addIns("checkcast"); this.p.addId(id) }
    isinstance(id: String): void { this.p.addIns("isinstance"); this.p.addId(id) }
    callShort(r0: Register, r1: Register, id: String): void { this.p.addIns("call.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    call(r0: Register, r1: Register, r2: Register, r3: Register, id: String): void { this.p.addIns("call"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addReg(r2.toInt()); this.p.addReg(r3.toInt()); this.p.addId(id) }
    callRange(r0: Register, id: String): void { this.p.addIns("call.range"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    callAccShort(r0: Register, imm0: long, id: String): void { this.p.addIns("call.acc.short"); this.p.addReg(r0.toInt()); this.p.addImm(imm0); this.p.addId(id) }
    callAcc(r0: Register, r1: Register, r2: Register, imm0: long, id: String): void { this.p.addIns("call.acc"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addReg(r2.toInt()); this.p.addImm(imm0); this.p.addId(id) }
    callVirtShort(r0: Register, r1: Register, id: String): void { this.p.addIns("call.virt.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    callVirt(r0: Register, r1: Register, r2: Register, r3: Register, id: String): void { this.p.addIns("call.virt"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addReg(r2.toInt()); this.p.addReg(r3.toInt()); this.p.addId(id) }
    callVirtRange(r0: Register, id: String): void { this.p.addIns("call.virt.range"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    callVirtAccShort(r0: Register, imm0: long, id: String): void { this.p.addIns("call.virt.acc.short"); this.p.addReg(r0.toInt()); this.p.addImm(imm0); this.p.addId(id) }
    callVirtAcc(r0: Register, r1: Register, r2: Register, imm0: long, id: String): void { this.p.addIns("call.virt.acc"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addReg(r2.toInt()); this.p.addImm(imm0); this.p.addId(id) }
    movDyn(r0: Register, r1: Register): void { this.p.addIns("mov.dyn"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    ldaDyn(r0: Register): void { this.p.addIns("lda.dyn"); this.p.addReg(r0.toInt()) }
    staDyn(r0: Register): void { this.p.addIns("sta.dyn"); this.p.addReg(r0.toInt()) }
    ldaiDyn(imm0: long): void { this.p.addIns("ldai.dyn"); this.p.addImm(imm0) }
    fldaiDyn(imm0: double): void { this.p.addIns("fldai.dyn"); this.p.addImmF64(imm0) }
    add2v(r0: Register, r1: Register): void { this.p.addIns("add2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    add2v64(r0: Register, r1: Register): void { this.p.addIns("add2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    sub2v(r0: Register, r1: Register): void { this.p.addIns("sub2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    sub2v64(r0: Register, r1: Register): void { this.p.addIns("sub2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    checkcastNonnull(id: String): void { this.p.addIns("checkcast.nonnull"); this.p.addId(id) }
    mul2v(r0: Register, r1: Register): void { this.p.addIns("mul2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mul2v64(r0: Register, r1: Register): void { this.p.addIns("mul2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fadd2v64(r0: Register, r1: Register): void { this.p.addIns("fadd2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fsub2v64(r0: Register, r1: Register): void { this.p.addIns("fsub2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fmul2v64(r0: Register, r1: Register): void { this.p.addIns("fmul2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fdiv2v64(r0: Register, r1: Register): void { this.p.addIns("fdiv2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fmod2v64(r0: Register, r1: Register): void { this.p.addIns("fmod2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    div2v(r0: Register, r1: Register): void { this.p.addIns("div2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    div2v64(r0: Register, r1: Register): void { this.p.addIns("div2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mod2v(r0: Register, r1: Register): void { this.p.addIns("mod2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mod2v64(r0: Register, r1: Register): void { this.p.addIns("mod2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    addiv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("addiv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    subiv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("subiv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    muliv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("muliv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    andiv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("andiv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    oriv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("oriv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    shliv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("shliv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    shriv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("shriv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    ashriv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("ashriv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    diviv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("diviv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    modiv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("modiv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    addv(r0: Register, r1: Register): void { this.p.addIns("addv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    subv(r0: Register, r1: Register): void { this.p.addIns("subv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    mulv(r0: Register, r1: Register): void { this.p.addIns("mulv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    divv(r0: Register, r1: Register): void { this.p.addIns("divv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    modv(r0: Register, r1: Register): void { this.p.addIns("modv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    anyLdbyname(r0: Register, id: String, imm0: long): void { this.p.addIns("any.ldbyname"); this.p.addReg(r0.toInt()); this.p.addId(id); this.p.addImm(imm0) }
    fmovi(r0: Register, imm0: double): void { this.p.addIns("fmovi"); this.p.addReg(r0.toInt()); this.p.addImmF64(imm0) }
    i32tof64(): void { this.p.addIns("i32tof64") }
    ucmp(r0: Register): void { this.p.addIns("ucmp"); this.p.addReg(r0.toInt()) }
    not(): void { this.p.addIns("not") }
    etsLdobjName(r0: Register, id: String): void { this.p.addIns("ets.ldobj.name"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyLdbynameV(r0: Register, r1: Register, id: String, imm0: long): void { this.p.addIns("any.ldbyname.v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id); this.p.addImm(imm0) }
    fldai(imm0: double): void { this.p.addIns("fldai"); this.p.addImmF64(imm0) }
    u32tof64(): void { this.p.addIns("u32tof64") }
    ucmp64(r0: Register): void { this.p.addIns("ucmp.64"); this.p.addReg(r0.toInt()) }
    not64(): void { this.p.addIns("not.64") }
    etsLdobjName64(r0: Register, id: String): void { this.p.addIns("ets.ldobj.name.64"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyStbyname(r0: Register, id: String, imm0: long): void { this.p.addIns("any.stbyname"); this.p.addReg(r0.toInt()); this.p.addId(id); this.p.addImm(imm0) }
    fcmpl(r0: Register): void { this.p.addIns("fcmpl"); this.p.addReg(r0.toInt()) }
    i64tof64(): void { this.p.addIns("i64tof64") }
    divu2(r0: Register): void { this.p.addIns("divu2"); this.p.addReg(r0.toInt()) }
    and2(r0: Register): void { this.p.addIns("and2"); this.p.addReg(r0.toInt()) }
    etsLdobjNameObj(r0: Register, id: String): void { this.p.addIns("ets.ldobj.name.obj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyStbynameV(r0: Register, r1: Register, id: String, imm0: long): void { this.p.addIns("any.stbyname.v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id); this.p.addImm(imm0) }
    fcmpg(r0: Register): void { this.p.addIns("fcmpg"); this.p.addReg(r0.toInt()) }
    u64tof64(): void { this.p.addIns("u64tof64") }
    divu264(r0: Register): void { this.p.addIns("divu2.64"); this.p.addReg(r0.toInt()) }
    and264(r0: Register): void { this.p.addIns("and2.64"); this.p.addReg(r0.toInt()) }
    etsStobjName(r0: Register, id: String): void { this.p.addIns("ets.stobj.name"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyLdbyidx(r0: Register, imm0: long): void { this.p.addIns("any.ldbyidx"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    fneg(): void { this.p.addIns("fneg") }
    f64toi32(): void { this.p.addIns("f64toi32") }
    modu2(r0: Register): void { this.p.addIns("modu2"); this.p.addReg(r0.toInt()) }
    or2(r0: Register): void { this.p.addIns("or2"); this.p.addReg(r0.toInt()) }
    etsStobjName64(r0: Register, id: String): void { this.p.addIns("ets.stobj.name.64"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyStbyidx(r0: Register, r1: Register, imm0: long): void { this.p.addIns("any.stbyidx"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    fadd2(r0: Register): void { this.p.addIns("fadd2"); this.p.addReg(r0.toInt()) }
    f64toi64(): void { this.p.addIns("f64toi64") }
    modu264(r0: Register): void { this.p.addIns("modu2.64"); this.p.addReg(r0.toInt()) }
    or264(r0: Register): void { this.p.addIns("or2.64"); this.p.addReg(r0.toInt()) }
    etsStobjNameObj(r0: Register, id: String): void { this.p.addIns("ets.stobj.name.obj"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyLdbyval(r0: Register, r1: Register, imm0: long): void { this.p.addIns("any.ldbyval"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    fsub2(r0: Register): void { this.p.addIns("fsub2"); this.p.addReg(r0.toInt()) }
    f64tou32(): void { this.p.addIns("f64tou32") }
    divu2v(r0: Register, r1: Register): void { this.p.addIns("divu2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    xor2(r0: Register): void { this.p.addIns("xor2"); this.p.addReg(r0.toInt()) }
    etsCallNameShort(r0: Register, r1: Register, id: String): void { this.p.addIns("ets.call.name.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addId(id) }
    anyStbyval(r0: Register, r1: Register, imm0: long): void { this.p.addIns("any.stbyval"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    fmul2(r0: Register): void { this.p.addIns("fmul2"); this.p.addReg(r0.toInt()) }
    f64tou64(): void { this.p.addIns("f64tou64") }
    divu2v64(r0: Register, r1: Register): void { this.p.addIns("divu2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    xor264(r0: Register): void { this.p.addIns("xor2.64"); this.p.addReg(r0.toInt()) }
    etsCallName(r0: Register, r1: Register, r2: Register, r3: Register, id: String): void { this.p.addIns("ets.call.name"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addReg(r2.toInt()); this.p.addReg(r3.toInt()); this.p.addId(id) }
    anyCall0(r0: Register, imm0: long): void { this.p.addIns("any.call.0"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    fdiv2(r0: Register): void { this.p.addIns("fdiv2"); this.p.addReg(r0.toInt()) }
    i32tou1(): void { this.p.addIns("i32tou1") }
    modu2v(r0: Register, r1: Register): void { this.p.addIns("modu2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shl2(r0: Register): void { this.p.addIns("shl2"); this.p.addReg(r0.toInt()) }
    etsCallNameRange(r0: Register, id: String): void { this.p.addIns("ets.call.name.range"); this.p.addReg(r0.toInt()); this.p.addId(id) }
    anyCallRange(r0: Register, r1: Register, imm0: long, imm1: long): void { this.p.addIns("any.call.range"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0); this.p.addImm(imm1) }
    fmod2(r0: Register): void { this.p.addIns("fmod2"); this.p.addReg(r0.toInt()) }
    i64tou1(): void { this.p.addIns("i64tou1") }
    modu2v64(r0: Register, r1: Register): void { this.p.addIns("modu2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shl264(r0: Register): void { this.p.addIns("shl2.64"); this.p.addReg(r0.toInt()) }
    etsLdnullvalue(): void { this.p.addIns("ets.ldnullvalue") }
    anyCallShort(r0: Register, r1: Register, imm0: long): void { this.p.addIns("any.call.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    i32tof32(): void { this.p.addIns("i32tof32") }
    u32tou1(): void { this.p.addIns("u32tou1") }
    shr2(r0: Register): void { this.p.addIns("shr2"); this.p.addReg(r0.toInt()) }
    etsMovnullvalue(r0: Register): void { this.p.addIns("ets.movnullvalue"); this.p.addReg(r0.toInt()) }
    anyCallThis0(r0: Register, imm0: long, id: String): void { this.p.addIns("any.call.this.0"); this.p.addReg(r0.toInt()); this.p.addImm(imm0); this.p.addId(id) }
    u32tof32(): void { this.p.addIns("u32tof32") }
    u64tou1(): void { this.p.addIns("u64tou1") }
    shr264(r0: Register): void { this.p.addIns("shr2.64"); this.p.addReg(r0.toInt()) }
    etsIsnullvalue(): void { this.p.addIns("ets.isnullvalue") }
    anyCallThisRange(r0: Register, r1: Register, imm0: long, imm1: long, id: String): void { this.p.addIns("any.call.this.range"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0); this.p.addImm(imm1); this.p.addId(id) }
    i64tof32(): void { this.p.addIns("i64tof32") }
    i32toi64(): void { this.p.addIns("i32toi64") }
    ashr2(r0: Register): void { this.p.addIns("ashr2"); this.p.addReg(r0.toInt()) }
    etsEquals(r0: Register, r1: Register): void { this.p.addIns("ets.equals"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    anyCallThisShort(r0: Register, r1: Register, imm0: long, id: String): void { this.p.addIns("any.call.this.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0); this.p.addId(id) }
    u64tof32(): void { this.p.addIns("u64tof32") }
    i32toi16(): void { this.p.addIns("i32toi16") }
    ashr264(r0: Register): void { this.p.addIns("ashr2.64"); this.p.addReg(r0.toInt()) }
    etsStrictequals(r0: Register, r1: Register): void { this.p.addIns("ets.strictequals"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    anyCallNew0(r0: Register, imm0: long): void { this.p.addIns("any.call.new.0"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    f32tof64(): void { this.p.addIns("f32tof64") }
    i32tou16(): void { this.p.addIns("i32tou16") }
    xori(imm0: long): void { this.p.addIns("xori"); this.p.addImm(imm0) }
    etsTypeof(r0: Register): void { this.p.addIns("ets.typeof"); this.p.addReg(r0.toInt()) }
    anyCallNewRange(r0: Register, r1: Register, imm0: long, imm1: long): void { this.p.addIns("any.call.new.range"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0); this.p.addImm(imm1) }
    f32toi32(): void { this.p.addIns("f32toi32") }
    i32toi8(): void { this.p.addIns("i32toi8") }
    and(r0: Register, r1: Register): void { this.p.addIns("and"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsIstrue(r0: Register): void { this.p.addIns("ets.istrue"); this.p.addReg(r0.toInt()) }
    anyCallNewShort(r0: Register, r1: Register, imm0: long): void { this.p.addIns("any.call.new.short"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    f32toi64(): void { this.p.addIns("f32toi64") }
    i32tou8(): void { this.p.addIns("i32tou8") }
    or(r0: Register, r1: Register): void { this.p.addIns("or"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsNullcheck(): void { this.p.addIns("ets.nullcheck") }
    anyIsinstance(r0: Register, imm0: long): void { this.p.addIns("any.isinstance"); this.p.addReg(r0.toInt()); this.p.addImm(imm0) }
    f32tou32(): void { this.p.addIns("f32tou32") }
    i64toi32(): void { this.p.addIns("i64toi32") }
    xor(r0: Register, r1: Register): void { this.p.addIns("xor"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsAsyncAwait(r0: Register): void { this.p.addIns("ets.async.await"); this.p.addReg(r0.toInt()) }
    f32tou64(): void { this.p.addIns("f32tou64") }
    u32toi64(): void { this.p.addIns("u32toi64") }
    shl(r0: Register, r1: Register): void { this.p.addIns("shl"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsAsyncDispatch(): void { this.p.addIns("ets.async.dispatch") }
    f64tof32(): void { this.p.addIns("f64tof32") }
    u32toi16(): void { this.p.addIns("u32toi16") }
    shr(r0: Register, r1: Register): void { this.p.addIns("shr"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsAsyncUnpack(r0: Register): void { this.p.addIns("ets.async.unpack"); this.p.addReg(r0.toInt()) }
    fadd2v(r0: Register, r1: Register): void { this.p.addIns("fadd2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    u32tou16(): void { this.p.addIns("u32tou16") }
    ashr(r0: Register, r1: Register): void { this.p.addIns("ashr"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsAsyncResolve(r0: Register): void { this.p.addIns("ets.async.resolve"); this.p.addReg(r0.toInt()) }
    fsub2v(r0: Register, r1: Register): void { this.p.addIns("fsub2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    u32toi8(): void { this.p.addIns("u32toi8") }
    and2v(r0: Register, r1: Register): void { this.p.addIns("and2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    etsAsyncReject(r0: Register): void { this.p.addIns("ets.async.reject"); this.p.addReg(r0.toInt()) }
    fmul2v(r0: Register, r1: Register): void { this.p.addIns("fmul2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    u32tou8(): void { this.p.addIns("u32tou8") }
    and2v64(r0: Register, r1: Register): void { this.p.addIns("and2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fdiv2v(r0: Register, r1: Register): void { this.p.addIns("fdiv2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    u64toi32(): void { this.p.addIns("u64toi32") }
    or2v(r0: Register, r1: Register): void { this.p.addIns("or2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    fmod2v(r0: Register, r1: Register): void { this.p.addIns("fmod2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    u64tou32(): void { this.p.addIns("u64tou32") }
    or2v64(r0: Register, r1: Register): void { this.p.addIns("or2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    xor2v(r0: Register, r1: Register): void { this.p.addIns("xor2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    xor2v64(r0: Register, r1: Register): void { this.p.addIns("xor2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shl2v(r0: Register, r1: Register): void { this.p.addIns("shl2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shl2v64(r0: Register, r1: Register): void { this.p.addIns("shl2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shr2v(r0: Register, r1: Register): void { this.p.addIns("shr2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shr2v64(r0: Register, r1: Register): void { this.p.addIns("shr2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    ashr2v(r0: Register, r1: Register): void { this.p.addIns("ashr2v"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    ashr2v64(r0: Register, r1: Register): void { this.p.addIns("ashr2v.64"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    xoriv(r0: Register, r1: Register, imm0: long): void { this.p.addIns("xoriv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()); this.p.addImm(imm0) }
    andv(r0: Register, r1: Register): void { this.p.addIns("andv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    orv(r0: Register, r1: Register): void { this.p.addIns("orv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    xorv(r0: Register, r1: Register): void { this.p.addIns("xorv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shlv(r0: Register, r1: Register): void { this.p.addIns("shlv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    shrv(r0: Register, r1: Register): void { this.p.addIns("shrv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
    ashrv(r0: Register, r1: Register): void { this.p.addIns("ashrv"); this.p.addReg(r0.toInt()); this.p.addReg(r1.toInt()) }
}
