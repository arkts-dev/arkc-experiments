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
  DebugUtils,
  IDLBooleanType,
  IDLF32Type,
  IDLF64Type,
  IDLI16Type,
  IDLI32Type,
  IDLI64Type,
  IDLI8Type,
  IDLReferenceType,
  IDLU16Type,
  IDLU32Type,
  IDLU64Type,
  IDLU8Type,
  isReferenceType,
} from '@idlizer/core/idl';
import { SelectorBuilder, selectType } from '../../../engine/selector';
import { terminate } from '@idlizer/kit';
import { T, E, Ts } from '@idlizer/ost';
import { OUT_TYPE_NAME, ARKTSX_TYPES, TYPES } from '../../../shared';
import { force } from '../../../utils';

export const outProducer = SelectorBuilder.single<IDLReferenceType>({
  select: selectType(
    isReferenceType,
    (x) => x.typeArguments !== undefined && x.typeArguments.length === 1,
    (x) => x.name === OUT_TYPE_NAME
  ),
  makeDeclaration(type) {
    switch (force(type.typeArguments)[0]) {
      case IDLI8Type:
      case IDLU8Type:
        return { continuation: T.c(ARKTSX_TYPES.OutI8), declarations: [] };
      case IDLI16Type:
      case IDLU16Type:
        return { continuation: T.c(ARKTSX_TYPES.OutI16), declarations: [] };
      case IDLI32Type:
      case IDLU32Type:
        return { continuation: T.c(ARKTSX_TYPES.OutI32), declarations: [] };
      case IDLI64Type:
      case IDLU64Type:
        return { continuation: T.c(ARKTSX_TYPES.OutI64), declarations: [] };
      case IDLF32Type:
        return { continuation: T.c(ARKTSX_TYPES.OutF32), declarations: [] };
      case IDLF64Type:
        return { continuation: T.c(ARKTSX_TYPES.OutF64), declarations: [] };
      case IDLBooleanType:
        return { continuation: T.c(ARKTSX_TYPES.OutBoolean), declarations: [] };
    }
    terminate(
      `outProducer.makeDeclaration(): Cannot generate Out<T> wrapper for unsupported type "${DebugUtils.debugPrintType(force(type.typeArguments)[0])}". Supported Out<T> types: i8, u8, i16, u16, i32, u32, i64, u64, f32, f64, and boolean.`
    );
  },
  fromNative() {
    terminate(
      'outProducer.fromNative(): Out<T> types cannot be used as return values from native functions. Out parameters are for output-only parameters that receive values FROM native code. Use regular return types or InOut<T> instead.'
    );
  },
  toNative(ref, param) {
    const innerType = (() => {
      switch (force(ref.typeArguments)[0]) {
        case IDLI8Type:
        case IDLU8Type:
          return T.c(TYPES.i8);
        case IDLI16Type:
        case IDLU16Type:
          return T.c(TYPES.i16);
        case IDLI32Type:
        case IDLU32Type:
          return T.c(TYPES.i32);
        case IDLI64Type:
        case IDLU64Type:
          return T.c(TYPES.i64);
        case IDLF32Type:
          return T.c(TYPES.f32);
        case IDLF64Type:
          return T.c(TYPES.f64);
        case IDLBooleanType:
          return T.c(TYPES.i8);
      }
      terminate(
        `outProducer.makeDeclaration(): Cannot generate Out<T> wrapper for unsupported type "${DebugUtils.debugPrintType(force(ref.typeArguments)[0])}". Supported Out<T> types: i8, u8, i16, u16, i32, u32, i64, u64, f32, f64, and boolean.`
      );
    })();
    return {
      arguments: [
        {
          expression: E.call(E.get(param, 'toBuffer'), []),
          type: Ts.vector(innerType),
        },
      ],
    };
  },
});
