/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
  createReferenceType,
  DebugUtils,
  hasExtAttribute,
  IDLBooleanType,
  IDLEnum,
  IDLExtendedAttributes,
  IDLF32Type,
  IDLF64Type,
  IDLI16Type,
  IDLI32Type,
  IDLI64Type,
  IDLI8Type,
  IDLInterface,
  IDLPointerType,
  IDLStringType,
  IDLType,
  IDLU16Type,
  IDLU32Type,
  IDLU64Type,
  IDLU8Type,
  isEnum,
  isInterface,
  isReferenceType,
} from '@idlizer/core/idl';
import { GeneratorLibrary } from '../library';
import { terminate } from '@idlizer/kit';
import { LWType, LWExpression, LWStatement, Ts, E, S, Hs, T } from '@idlizer/ost';
import { GO } from '../seed';
import { TYPES } from '../shared';

function nativeFieldSizeOf(type: IDLType, lib: GeneratorLibrary): number {
  type = lib.followTypedefs(type);
  if (type === IDLBooleanType || type === IDLI8Type || type === IDLU8Type) return 1;
  if (type === IDLI16Type || type === IDLU16Type) return 2;
  if (type === IDLI32Type || type === IDLU32Type || type === IDLF32Type) return 4;
  if (type === IDLI64Type || type === IDLU64Type || type === IDLF64Type || type === IDLPointerType) return 8;
  if (type === IDLStringType) {
    terminate('[DataClass] field type "string" is not supported in native-buffer mode');
  }
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) return 4;
    if (isInterface(decl)) {
      if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
        return computeNativeLayout(decl, lib).structureSize;
      }
      return 8;
    }
  }
  terminate(
    `nativeFieldSizeOf(): Cannot determine size for type "${DebugUtils.debugPrintType(type)}". This type is not supported in native DataClass layouts. Supported types: primitives, enums, and DataClass interfaces.`
  );
}

export function computeNativeLayout(
  decl: IDLInterface,
  lib: GeneratorLibrary
): { offsets: number[]; structureSize: number } {
  const offsets: number[] = [];
  let structureSize = 0;
  decl.properties.forEach((prop) => {
    offsets.push(structureSize);
    structureSize += nativeFieldSizeOf(prop.type, lib);
  });
  return { offsets, structureSize };
}

export type BufferKind = 'Int8' | 'Int32' | 'Float32' | 'Int64' | 'Float64';

export interface StructMemoryInfo {
  bufferType: LWType;
  isWriteable: boolean;
  structureSize: number;
  basedOn: BufferKind;
  basedOnStat: SelectStat;
  init(): LWExpression;
  clone(src: LWExpression, srcOffset: LWExpression, dst: LWExpression, dstOffset: LWExpression): LWStatement[];
  assignTo(idx: number, offsetVar: LWExpression, receiver: LWExpression, param: LWExpression): LWStatement[];
  readFrom(idx: number, offsetVar: LWExpression, receiver: LWExpression): [LWStatement[], LWExpression];
}

///

function bufferTypeFor(kind: BufferKind): LWType {
  switch (kind) {
    case 'Int8':
      return Ts.vector(Ts.prim.i8);
    case 'Int32':
      return Ts.vector(Ts.prim.i32);
    case 'Float32':
      return Ts.vector(Ts.prim.f32);
    case 'Int64':
      return Ts.vector(Ts.prim.i64);
    case 'Float64':
      return Ts.vector(Ts.prim.f64);
  }
}

function typeSizeOf(type: IDLType, lib: GeneratorLibrary, kind: BufferKind = 'Int32'): number {
  // 8-byte-slot buffers: every primitive fits in exactly one slot
  if (kind === 'Int64' || kind === 'Float64') {
    if (isReferenceType(type)) {
      const decl = lib.toDeclaration(type);
      if (isInterface(decl) && hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
        return makeStructureInfo(decl, lib).structureSize;
      }
    }
    return 1;
  }
  // 1-byte-slot buffer: slot count = natural byte width of the field
  if (kind === 'Int8') {
    if (type === IDLBooleanType || type === IDLI8Type || type === IDLU8Type) return 1;
    if (type === IDLI16Type || type === IDLU16Type) return 2;
    if (type === IDLI32Type || type === IDLU32Type || type === IDLF32Type) return 4;
    if (type === IDLI64Type || type === IDLU64Type || type === IDLF64Type || type === IDLPointerType) return 8;
    if (type === IDLStringType) terminate('[DataClass] string not supported in Int8 buffer');
    if (isReferenceType(type)) {
      const decl = lib.toDeclaration(type);
      if (isEnum(decl)) return 4;
      if (isInterface(decl)) {
        if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) return makeStructureInfo(decl, lib).structureSize;
        return 8; // peer
      }
    }
    terminate(
      `typeSizeOf(): Cannot determine size for unsupported type "${DebugUtils.debugPrintType(type)}" with buffer kind "${kind}". Only primitives, enums, DataClass, and peer interfaces are supported.`
    );
  }
  // 4-byte-slot buffer (Int32 / Float32): original behaviour
  if (type === IDLI32Type || type === IDLU32Type) {
    return 1;
  }
  if (type === IDLBooleanType) {
    return 1;
  }
  if (type === IDLF32Type) {
    return 1;
  }
  if (type === IDLI8Type || type === IDLU8Type) {
    return 1; // stored in one 4-byte slot; 3 bytes wasted
  }
  if (type === IDLI16Type || type === IDLU16Type) {
    return 1; // stored in one 4-byte slot; 2 bytes wasted
  }
  if (type === IDLI64Type || type === IDLU64Type) {
    return 2;
  }
  if (type === IDLF64Type) {
    return 2; // stored as 2 × 4-byte slots (bit-cast via i64)
  }
  if (type === IDLPointerType) {
    return 2;
  }
  if (type === IDLStringType) {
    terminate(
      '[DataClass] field type "string" is not supported: variable-length fields break the fixed-size buffer model. Remove [DataClass] or split the type.'
    );
  }
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) {
      return 1;
    }
    if (isInterface(decl)) {
      if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
        return makeStructureInfo(decl, lib).structureSize;
      }
      return 2;
    }
  }
  terminate(
    `typeSizeOf(): Cannot determine size for unsupported type "${DebugUtils.debugPrintType(type)}" with buffer kind "${kind}". Only primitives, enums, DataClass, and peer interfaces are supported.`
  );
}

// Field-type voting stat: counts fields by their natural byte width and type.
// Used by pickBufferKind to choose the optimal FixedArray element width.
interface SelectStat {
  n1: number; // bool / i8 / u8  (natural width = 1 byte)
  n4i: number; // i16 / u16 / i32 / u32 / enum  (natural width = 4, integer)
  n4f: number; // f32  (natural width = 4, float)
  n8i: number; // i64 / u64 / pointer  (natural width = 8, integer)
  n8f: number; // f64  (natural width = 8, float)
}

// Algorithm
//
//   Total memory = Σ ceil(naturalWidth_i / W) × W.
//   Minimum memory is achieved at the smallest W, but when multiple W values
//   produce equal total memory we prefer the LARGER W (fewer array reads).
//
//   Concretely (with W ∈ {1, 4, 8}):
//     - W=8 is optimal iff ALL fields are 8-byte (n1=n4=0): choosing a smaller
//       W for those fields doesn't save memory (all fields already fill one slot)
//       but costs more reads.
//     - W=1 is optimal iff ALL fields are 1-byte (n4=n8=0): each field uses
//       exactly 1 slot; any larger W wastes space.
//     - W=4 is the default for mixed structs.
//
//   Sub-choice for W=4: n4f > n4i → Float32, else Int32.
//   Sub-choice for W=8: n8f > n8i → Float64, else Int64.
function pickBufferKind(stat: SelectStat): BufferKind {
  const n4 = stat.n4i + stat.n4f;
  const n8 = stat.n8i + stat.n8f;
  if (stat.n1 === 0 && n4 === 0 && n8 > 0) {
    // Only 8-byte fields: a larger element width is free (no narrower fields
    // would waste padding) and reduces reads.
    return stat.n8f > stat.n8i ? 'Float64' : 'Int64';
  }
  if (stat.n1 > 0 && n4 === 0 && n8 === 0) {
    // Only 1-byte fields: byte buffer is exact (zero waste, minimum reads).
    return 'Int8';
  }
  // Mixed or 4-byte-dominant: use 4-byte slots, prefer float if f32 leads.
  return stat.n4f > stat.n4i ? 'Float32' : 'Int32';
}

function selectBaseTypeFor(type: IDLType, lib: GeneratorLibrary, seenKinds: Set<BufferKind>): SelectStat {
  if (type === IDLI32Type || type === IDLU32Type || type === IDLI16Type || type === IDLU16Type)
    return { n1: 0, n4i: 1, n4f: 0, n8i: 0, n8f: 0 };
  if (type === IDLF32Type) return { n1: 0, n4i: 0, n4f: 1, n8i: 0, n8f: 0 };
  if (type === IDLBooleanType || type === IDLI8Type || type === IDLU8Type)
    return { n1: 1, n4i: 0, n4f: 0, n8i: 0, n8f: 0 };
  if (type === IDLI64Type || type === IDLU64Type || type === IDLPointerType)
    return { n1: 0, n4i: 0, n4f: 0, n8i: 1, n8f: 0 };
  if (type === IDLF64Type) return { n1: 0, n4i: 0, n4f: 0, n8i: 0, n8f: 1 };
  if (type === IDLStringType) {
    terminate(
      '[DataClass] field type "string" is not supported: variable-length fields break the fixed-size buffer model. Remove [DataClass] or split the type.'
    );
  }
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) {
      return { n1: 0, n4i: 1, n4f: 0, n8i: 0, n8f: 0 };
    }
    if (isInterface(decl)) {
      if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
        const info = makeStructureInfo(decl, lib);
        if (seenKinds.size === 0) {
          seenKinds.add(info.basedOn);
        } else {
          if (!seenKinds.has(info.basedOn)) {
            terminate(
              `selectBaseTypeFor(): Mixed DataClass buffer kinds detected. Cannot combine "${info.basedOn}" with already-seen kind "${[...seenKinds][0]}". All nested DataClass fields must use the same buffer kind (Int8, Int32, Float32, Int64, or Float64).`
            );
          }
        }
        return info.basedOnStat;
      }
      // peer interface stored as pointer (8-byte / int)
      return { n1: 0, n4i: 0, n4f: 0, n8i: 1, n8f: 0 };
    }
  }
  terminate(
    `selectBaseTypeFor(): Cannot select buffer kind for unsupported type "${DebugUtils.debugPrintType(type)}". Supported types: primitives, enums, and DataClass interfaces.`
  );
}

///

class FieldAssigner {
  constructor(
    private library: GeneratorLibrary,
    private kind: BufferKind
  ) {}

  // ── Bit-cast helpers (emit calls to InteropUtils.UnsafeCast.*) ──────────

  private unsafeToInt32(f32Expression: LWExpression): LWExpression {
    return E.call(E.get(E.get(E.v('InteropUtils'), 'UnsafeCast'), 'float32ToInt32'), [f32Expression]);
  }

  private unsafeToFloat32(i32Expression: LWExpression): LWExpression {
    return E.call(E.get(E.get(E.v('InteropUtils'), 'UnsafeCast'), 'int32ToFloat32'), [i32Expression]);
  }

  private unsafeF64ToI64(f64Expression: LWExpression): LWExpression {
    return E.call(E.get(E.get(E.v('InteropUtils'), 'UnsafeCast'), 'float64ToInt64'), [f64Expression]);
  }

  private unsafeI64ToF64(i64Expression: LWExpression): LWExpression {
    return E.call(E.get(E.get(E.v('InteropUtils'), 'UnsafeCast'), 'int64ToFloat64'), [i64Expression]);
  }

  private boolCast(): [LWExpression, LWExpression] {
    switch (this.kind) {
      case 'Int8':
      case 'Int32':
      case 'Int64':
        return [E.c('1'), E.c('0')];
      case 'Float32':
        return [E.c('1.0f'), E.c('0.0f')];
      case 'Float64':
        return [E.c('1.0'), E.c('0.0')];
    }
  }

  private boolCmp(slotExpr: LWExpression): LWExpression {
    switch (this.kind) {
      case 'Int8':
      case 'Int32':
        return E.bin('!=', E.c('0'), slotExpr);
      case 'Float32':
        return E.bin('!=', E.c('0.0f'), slotExpr);
      case 'Int64':
        return E.bin('!=', E.c('0L'), slotExpr);
      case 'Float64':
        return E.bin('!=', E.c('0.0'), slotExpr);
    }
  }

  // ── Single-slot assign (all kinds) ──────────────────────────────────────

  private assignSlot(raw: LWExpression, offsetVal: LWExpression, receiver: LWExpression): LWStatement[] {
    return [S.e(E.bin('=', E.get(receiver, offsetVal), raw))];
  }

  // Encode an i32 value into the buffer slot at offsetVal.
  private encodeI32(v: LWExpression): LWExpression {
    switch (this.kind) {
      case 'Int8':
      case 'Int32':
        return v;
      case 'Float32':
        return this.unsafeToFloat32(v);
      case 'Int64':
        return E.call(E.get(v, 'toLong'), []);
      case 'Float64':
        return E.call(E.get(v, 'toDouble'), []);
    }
  }

  // Decode a buffer slot back to i32.
  private decodeI32(slot: LWExpression): LWExpression {
    switch (this.kind) {
      case 'Int8':
      case 'Int32':
        return slot;
      case 'Float32':
        return this.unsafeToInt32(slot);
      case 'Int64':
        return E.call(E.get(slot, 'toInt'), []);
      case 'Float64':
        return E.call(E.get(slot, 'toInt'), []);
    }
  }

  // Encode an f32 value.
  private encodeF32(v: LWExpression): LWExpression {
    switch (this.kind) {
      case 'Int8':
      case 'Int32':
        return this.unsafeToInt32(v);
      case 'Float32':
        return v;
      case 'Int64':
        return E.call(E.get(this.unsafeToInt32(v), 'toLong'), []);
      case 'Float64':
        return E.call(E.get(v, 'toDouble'), []);
    }
  }

  // Decode an f32 value.
  private decodeF32(slot: LWExpression): LWExpression {
    switch (this.kind) {
      case 'Int8':
      case 'Int32':
        return this.unsafeToFloat32(slot);
      case 'Float32':
        return slot;
      case 'Int64':
        return this.unsafeToFloat32(E.call(E.get(slot, 'toInt'), []));
      case 'Float64':
        return E.call(E.get(slot, 'toFloat'), []);
    }
  }

  // ── i64 write (may need 2 slots for narrow buffer kinds) ────────────────

  private assignI64ToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression): LWStatement[] {
    if (this.kind === 'Int64') {
      return this.assignSlot(param, offsetVal, receiver);
    }
    if (this.kind === 'Float64') {
      return this.assignSlot(this.unsafeI64ToF64(param), offsetVal, receiver);
    }
    // 4- or 1-byte buffer: split into lo/hi halves
    const loBites = E.call(E.get(E.bin('&', param, E.c('0xFFFFFFFF')), 'toInt'), []);
    const hiBites = E.call(E.get(E.bin('&', E.bin('>>', param, E.c('32')), E.c('0xFFFFFFFF')), 'toInt'), []);
    const encLo = this.encodeI32(loBites);
    const encHi = this.encodeI32(hiBites);
    return [
      S.e(E.bin('=', E.get(receiver, E.bin('+', offsetVal, E.c(0))), encLo)),
      S.e(E.bin('=', E.get(receiver, E.bin('+', offsetVal, E.c(1))), encHi)),
    ];
  }

  private readI64FromVec(offsetVal: LWExpression, receiver: LWExpression): [LWStatement[], LWExpression] {
    if (this.kind === 'Int64') {
      return [[], E.get(receiver, offsetVal)];
    }
    if (this.kind === 'Float64') {
      return [[], this.unsafeF64ToI64(E.get(receiver, offsetVal))];
    }
    // 4- or 1-byte buffer: reassemble from lo/hi
    const lo = this.decodeI32(E.get(receiver, E.bin('+', offsetVal, E.c(0))));
    const hi = this.decodeI32(E.get(receiver, E.bin('+', offsetVal, E.c(1))));
    return [
      [],
      E.bin(
        '|',
        E.bin('<<', E.call(E.get(lo, 'toLong'), []), E.c('0x00')),
        E.bin('<<', E.call(E.get(hi, 'toLong'), []), E.c('0x20'))
      ),
    ];
  }

  // ── Per-field-type assign / read ─────────────────────────────────────────

  private assignI32ToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression) {
    return this.assignSlot(this.encodeI32(param), offsetVal, receiver);
  }

  private assignF32ToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression) {
    return this.assignSlot(this.encodeF32(param), offsetVal, receiver);
  }

  private assignBooleanToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression) {
    const [trueVal, falseVal] = this.boolCast();
    return [
      S.if(param, S.block([S.e(E.bin('=', E.get(receiver, offsetVal), trueVal))])),
      S.if(E.unary('!', param), S.block([S.e(E.bin('=', E.get(receiver, offsetVal), falseVal))])),
    ];
  }

  private assignEnumToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression) {
    const enumVal = E.call(E.get(param, 'valueOf'), []);
    if (this.kind === 'Float32') {
      return this.assignSlot(E.call(E.get(enumVal, 'toFloat'), []), offsetVal, receiver);
    }
    if (this.kind === 'Float64') {
      return this.assignSlot(E.call(E.get(enumVal, 'toDouble'), []), offsetVal, receiver);
    }
    return this.assignI32ToVec(enumVal, offsetVal, receiver);
  }

  private assignDataToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression) {
    return [S.e(E.call(E.get(param, 'cloneTo'), [receiver, offsetVal]))];
  }

  private assignPeerToVec(param: LWExpression, offsetVal: LWExpression, receiver: LWExpression, optional: boolean) {
    const ptr = optional ? E.bin('??', E.get(param, 'ptr', [Hs.questionMark()]), E.c(0)) : E.get(param, 'ptr');
    return this.assignI64ToVec(ptr, offsetVal, receiver);
  }

  assignToType(type: IDLType, param: LWExpression, offsetVal: LWExpression, receiver: LWExpression, optional: boolean) {
    if (type === IDLI32Type || type === IDLU32Type) return this.assignI32ToVec(param, offsetVal, receiver);
    if (type === IDLF32Type) return this.assignF32ToVec(param, offsetVal, receiver);
    if (type === IDLI64Type || type === IDLU64Type) return this.assignI64ToVec(param, offsetVal, receiver);
    if (type === IDLF64Type) return this.assignI64ToVec(this.unsafeF64ToI64(param), offsetVal, receiver);
    if (type === IDLI8Type || type === IDLU8Type || type === IDLI16Type || type === IDLU16Type) {
      return this.assignI32ToVec(param, offsetVal, receiver);
    }
    if (type === IDLBooleanType) return this.assignBooleanToVec(param, offsetVal, receiver);
    if (isReferenceType(type)) {
      const decl = this.library.toDeclaration(type);
      if (isEnum(decl)) return this.assignEnumToVec(param, offsetVal, receiver);
      if (isInterface(decl)) {
        if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass))
          return this.assignDataToVec(param, offsetVal, receiver);
        return this.assignPeerToVec(param, offsetVal, receiver, optional);
      }
    }
    terminate(
      `assignToType/readFromType(): Cannot generate native read/write statements for type "${DebugUtils.debugPrintType(type)}". This type is not supported by the FieldAssigner. Check that the type is a primitive, enum, DataClass, or peer interface.`
    );
  }

  ///

  private readI32FromVec(offsetVal: LWExpression, receiver: LWExpression): [LWStatement[], LWExpression] {
    return [[], this.decodeI32(E.get(receiver, offsetVal))];
  }

  private readF32FromVec(offsetVal: LWExpression, receiver: LWExpression): [LWStatement[], LWExpression] {
    return [[], this.decodeF32(E.get(receiver, offsetVal))];
  }

  private readBoolFromVec(offsetVal: LWExpression, receiver: LWExpression): [LWStatement[], LWExpression] {
    return [[], this.boolCmp(E.get(receiver, offsetVal))];
  }

  private readEnumFromVec(
    decl: IDLEnum,
    offsetVal: LWExpression,
    receiver: LWExpression
  ): [LWStatement[], LWExpression] {
    let intVal: LWExpression;
    if (this.kind === 'Float32' || this.kind === 'Float64') {
      intVal = E.call(E.get(E.get(receiver, offsetVal), 'toInt'), []);
      return [[], E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'fromValue'), [intVal])];
    }
    const [stmts, decoded] = this.readI32FromVec(offsetVal, receiver);
    return [stmts, E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'fromValue'), [decoded])];
  }

  private readDataFromVec(
    decl: IDLInterface,
    offsetVal: LWExpression,
    receiver: LWExpression
  ): [LWStatement[], LWExpression] {
    return [[], E.instance2(GO.typeName(createReferenceType(decl)), [receiver, offsetVal])];
  }

  private readPeerFromVec(
    decl: IDLInterface,
    offsetVal: LWExpression,
    receiver: LWExpression,
    _optional: boolean
  ): [LWStatement[], LWExpression] {
    const [stmt, pointer] = this.readI64FromVec(offsetVal, receiver);
    return [
      stmt,
      E.call(E.get(E.v('InteropUtils'), 'maybeFromPointer'), [
        pointer,
        E.lambda(
          [{ name: 'ptr', type: T.c(TYPES.pointer) }],
          S.block([S.return(E.instance2(GO.typeName(createReferenceType(decl)), [E.v('ptr'), E.c('true')]))])
        ),
      ]),
    ];
  }

  readFromType(
    type: IDLType,
    offsetVal: LWExpression,
    receiver: LWExpression,
    optional: boolean
  ): [LWStatement[], LWExpression] {
    if (type === IDLI32Type || type === IDLU32Type) return this.readI32FromVec(offsetVal, receiver);
    if (type === IDLF32Type) return this.readF32FromVec(offsetVal, receiver);
    if (type === IDLBooleanType) return this.readBoolFromVec(offsetVal, receiver);
    if (type === IDLI64Type || type === IDLU64Type) return this.readI64FromVec(offsetVal, receiver);
    if (type === IDLF64Type) {
      const [stmts, i64Val] = this.readI64FromVec(offsetVal, receiver);
      return [stmts, this.unsafeI64ToF64(i64Val)];
    }
    if (type === IDLI8Type || type === IDLU8Type || type === IDLI16Type || type === IDLU16Type) {
      return this.readI32FromVec(offsetVal, receiver);
    }
    if (isReferenceType(type)) {
      const decl = this.library.toDeclaration(type);
      if (isEnum(decl)) return this.readEnumFromVec(decl, offsetVal, receiver);
      if (isInterface(decl)) {
        if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass))
          return this.readDataFromVec(decl, offsetVal, receiver);
        return this.readPeerFromVec(decl, offsetVal, receiver, optional);
      }
    }
    terminate(
      `assignToType/readFromType(): Cannot generate native read/write statements for type "${DebugUtils.debugPrintType(type)}". This type is not supported by the FieldAssigner. Check that the type is a primitive, enum, DataClass, or peer interface.`
    );
  }
}

export function makeStructureInfo(decl: IDLInterface, lib: GeneratorLibrary): StructMemoryInfo {
  return makeStructureInfoUnpacked(decl, lib);
}

function makeStructureInfoUnpacked(decl: IDLInterface, lib: GeneratorLibrary): StructMemoryInfo {
  // Step 1: Vote on the optimal buffer element width from the field types.
  const basedOnStat: SelectStat = { n1: 0, n4i: 0, n4f: 0, n8i: 0, n8f: 0 };
  const seenBasedOn = new Set<BufferKind>();
  decl.properties.forEach((param) => {
    const stat = selectBaseTypeFor(param.type, lib, seenBasedOn);
    basedOnStat.n1 += stat.n1;
    basedOnStat.n4i += stat.n4i;
    basedOnStat.n4f += stat.n4f;
    basedOnStat.n8i += stat.n8i;
    basedOnStat.n8f += stat.n8f;
  });
  const basedOn = pickBufferKind(basedOnStat);
  const bufferType = bufferTypeFor(basedOn);
  // Step 2: Compute per-field slot offsets using the chosen element width.
  const offsetTable: number[] = [];
  let structureSize = 0;
  decl.properties.forEach((param) => {
    offsetTable.push(structureSize);
    structureSize += typeSizeOf(param.type, lib, basedOn);
  });
  const assigner = new FieldAssigner(lib, basedOn);
  return {
    bufferType,
    isWriteable: true,
    structureSize,
    basedOn,
    basedOnStat,
    init() {
      return E.instance2(bufferType, [E.c(structureSize)]);
    },
    clone(src, srcOffset, dst, dstOffset) {
      return [
        S.declaration('srcLength', Ts.prim.i32, false, E.get(src, 'length')),
        S.declaration('ii', Ts.prim.i32, true, E.c(0)),
        S.loop(
          E.bin('<', E.v('ii'), E.v('srcLength')),
          S.block([
            S.e(E.bin('=', E.get(dst, E.bin('+', dstOffset, E.v('ii'))), E.get(src, E.bin('+', srcOffset, E.v('ii'))))),
            S.e(E.bin('+=', E.v('ii'), E.c(1))),
          ])
        ),
      ];
    },
    assignTo(idx, offsetVar, receiver, param) {
      const prop = decl.properties[idx];
      return assigner.assignToType(
        prop.type,
        param,
        E.bin('+', offsetVar, E.c(offsetTable[idx])),
        receiver,
        prop.isOptional
      );
    },
    readFrom(idx, offsetVar, receiver) {
      const prop = decl.properties[idx];
      return assigner.readFromType(prop.type, E.bin('+', offsetVar, E.c(offsetTable[idx])), receiver, prop.isOptional);
    },
  };
}
