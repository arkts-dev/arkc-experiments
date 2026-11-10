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
  IDLI32Type,
  IDLI64Type,
  IDLPointerType,
  IDLPrimitiveType,
  IDLStringType,
  IDLU32Type,
  IDLU64Type,
  IDLVoidType,
} from '@idlizer/core/idl';
import { produceAlways, receiveAlways, selectEQ, SelectorBuilder } from '../../../engine/selector';
import { LWType, Ts } from '@idlizer/ost';

const selector = SelectorBuilder.empty();

export const primitives = new Map<IDLPrimitiveType, LWType>([
  [IDLPointerType, Ts.prim.pointer],
  [IDLBooleanType, Ts.prim.boolean],
  [IDLI32Type, Ts.prim.i32],
  [IDLU32Type, Ts.prim.u32],
  [IDLI64Type, Ts.prim.i64],
  [IDLU64Type, Ts.prim.u64],
  [IDLF32Type, Ts.prim.f32],
  [IDLF64Type, Ts.prim.f64],
  [IDLBufferType, Ts.prim.buffer],
  [IDLStringType, Ts.prim.str],
  [IDLVoidType, Ts.prim.void],
]);

primitives.forEach((mapped, type) => {
  selector.register<IDLPrimitiveType>({
    select: selectEQ(type),
    makeDeclaration() {
      return {
        continuation: mapped,
        declarations: [],
      };
    },
    toNative(_, param) {
      return {
        arguments: [
          {
            expression: param,
            type: mapped,
          },
        ],
        receiver: receiveAlways(([param]) => ({
          arguments: [
            {
              expression: param,
              type: mapped,
            },
          ],
        })),
      };
    },
    fromNative(_, returnValue) {
      return {
        expectedType: mapped,
        returnExpression: returnValue,
        producer: produceAlways((callReturnVal) => ({
          returnValue: callReturnVal,
        })),
      };
    },
  });
});

export const primitiveProducers = selector;
