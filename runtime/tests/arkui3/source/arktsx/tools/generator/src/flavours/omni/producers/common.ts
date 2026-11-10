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
  IDLBooleanType,
  IDLBufferType,
  IDLF32Type,
  IDLF64Type,
  IDLI8Type,
  IDLI16Type,
  IDLI32Type,
  IDLI64Type,
  IDLObjectType,
  IDLPointerType,
  IDLPrimitiveType,
  IDLStringType,
  IDLThisType,
  IDLU8Type,
  IDLU16Type,
  IDLU32Type,
  IDLU64Type,
  IDLVoidType,
} from '@idlizer/core/idl';
import { E, LWExpression, LWType, T, Ts } from '@idlizer/ost';
import { NATIVE_TYPES, TYPES } from '../../../shared';
import { GeneratorLibrary } from '../../../library';

export const KNOWN_PRIMITIVE_TYPES = new Map<IDLPrimitiveType, [LWType, LWType | undefined]>([
  [IDLPointerType, [T.c(TYPES.pointer), T.c(NATIVE_TYPES.nativePointer)]],
  [IDLBooleanType, [Ts.prim.boolean, T.c(NATIVE_TYPES.boolean)]],
  [IDLI8Type, [T.c(TYPES.i8), T.c(NATIVE_TYPES.i8)]],
  [IDLU8Type, [T.c(TYPES.u8), T.c(NATIVE_TYPES.u8)]],
  [IDLI16Type, [T.c(TYPES.i16), T.c(NATIVE_TYPES.i16)]],
  [IDLU16Type, [T.c(TYPES.u16), T.c(NATIVE_TYPES.u16)]],
  [IDLI32Type, [T.c(TYPES.i32), T.c(NATIVE_TYPES.i32)]],
  [IDLU32Type, [T.c(TYPES.u32), T.c(NATIVE_TYPES.u32)]],
  [IDLI64Type, [T.c(TYPES.i64), T.c(NATIVE_TYPES.i64)]],
  [IDLU64Type, [T.c(TYPES.u64), T.c(NATIVE_TYPES.u64)]],
  [IDLF32Type, [T.c(TYPES.f32), T.c(NATIVE_TYPES.f32)]],
  [IDLF64Type, [T.c(TYPES.f64), T.c(NATIVE_TYPES.f64)]],
  [IDLBufferType, [Ts.prim.buffer, undefined]],
  [IDLStringType, [Ts.prim.str, undefined]],
  [IDLVoidType, [Ts.prim.void, T.c(NATIVE_TYPES.void)]],
  [IDLThisType, [Ts.prim.self, T.c('NOTHING')]],
  [IDLObjectType, [Ts.prim.object, T.c(NATIVE_TYPES.object)]],
]);

export const DATA_CLASS_INTEROP_METHOD = 'toBuffer';
export const DATA_CLASS_INTEROP_ALIAS_METHOD = 'toInterop';

export const UNSAFE_MEMORY = E.v('unsafeMemory');
export const UNSAFE_WRITE_INT8 = E.get(UNSAFE_MEMORY, 'writeInt8');
export const UNSAFE_WRITE_INT16 = E.get(UNSAFE_MEMORY, 'writeInt16');
export const UNSAFE_WRITE_INT32 = E.get(UNSAFE_MEMORY, 'writeInt32');
export const UNSAFE_WRITE_INT64 = E.get(UNSAFE_MEMORY, 'writeInt64');
export const UNSAFE_WRITE_FLOAT32 = E.get(UNSAFE_MEMORY, 'writeFloat32');
export const UNSAFE_WRITE_FLOAT64 = E.get(UNSAFE_MEMORY, 'writeFloat64');
export const UNSAFE_READ_INT8 = E.get(UNSAFE_MEMORY, 'readInt8');
export const UNSAFE_READ_INT16 = E.get(UNSAFE_MEMORY, 'readInt16');
export const UNSAFE_READ_INT32 = E.get(UNSAFE_MEMORY, 'readInt32');
export const UNSAFE_READ_INT64 = E.get(UNSAFE_MEMORY, 'readInt64');
export const UNSAFE_READ_FLOAT32 = E.get(UNSAFE_MEMORY, 'readFloat32');
export const UNSAFE_READ_FLOAT64 = E.get(UNSAFE_MEMORY, 'readFloat64');

export function useNativeDataClassBackend(lib: GeneratorLibrary): boolean {
  return lib.config.generated.dataClassBackend !== 'fixed-array';
}

export function nativeAddress(ptrExpr: LWExpression, offsetExpr: LWExpression): LWExpression {
  return E.bin('+', ptrExpr, offsetExpr);
}
