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

import { IDLPrimitiveType } from '@idlizer/core/idl';
import { produceAlways, receiveAlways, selectEQ, SelectorBuilder } from '../../../engine/selector';
import { KNOWN_PRIMITIVE_TYPES } from './common';

const selector = SelectorBuilder.empty();

KNOWN_PRIMITIVE_TYPES.forEach(([mapped, bridgeType], type) => {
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
            bridgeType: bridgeType,
            type: mapped,
          },
        ],
        receiver: !bridgeType
          ? undefined
          : receiveAlways(([param]) => ({
              arguments: [
                {
                  expression: param,
                  type: bridgeType,
                },
              ],
            })),
      };
    },
    fromNative(_, returnValue) {
      return {
        expectedType: mapped,
        expectedBridgeType: bridgeType,
        returnExpression: returnValue,
        producer: !bridgeType
          ? undefined
          : produceAlways((callReturnVal) => ({
              returnValue: callReturnVal,
            })),
      };
    },
  });
});

export const primitiveProducers = selector;
